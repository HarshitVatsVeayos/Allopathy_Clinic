// File: amplify/functions/clinical-ops/dynamo_lab.ts
// Purpose: Server-enforced DynamoDB and S3 pre-signed URL operations for lab orders, reports, and results.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  GetObjectCommand,
  PutObjectCommand,
  S3Client,
} from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  TransactWriteCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { requireRole, requireSameClinic } from './authz.ts';
import {
  VALID_LAB_ORDER_STATUSES,
  validateLabOrderInput,
  validateLabReportS3Key,
  validateLabResultInput,
  validateLabUploadRequest,
} from './lab_validation.ts';
import {
  type CallerContext,
  ForbiddenError,
  type LabOrderRecord,
  type LabResultRecord,
  type PatientRecord,
  ValidationError,
  type VisitRecord,
} from './types.ts';

const doc = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const s3 = new S3Client({});

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function labBucket(): string {
  const name = process.env.BUCKET_LAB_REPORTS;
  if (!name) throw new Error('Missing S3 bucket env var: BUCKET_LAB_REPORTS');
  return name;
}

function parseJson(raw: unknown): Record<string, unknown> {
  if (typeof raw === 'string') return JSON.parse(raw) as Record<string, unknown>;
  if (raw && typeof raw === 'object') return raw as Record<string, unknown>;
  return {};
}

async function getClinicLabOrder(
  caller: CallerContext,
  labOrderId: string,
): Promise<LabOrderRecord> {
  const res = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_LAB_ORDER'), Key: { id: labOrderId } }),
  );
  const order = res.Item as LabOrderRecord | undefined;
  if (!order) throw new ValidationError('Lab order not found.');
  requireSameClinic(caller, order.clinicId);
  return order;
}

/** Handles all LabOrder and LabResult AppSync operations with role and clinicId enforcement. */
export async function handleLabOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  switch (field) {
    case 'createLabOrderRecord':
      return createLabOrderRecord(caller, parseJson(args.payloadJson));
    case 'listClinicLabOrders':
      return listClinicLabOrders(caller, args.patientId);
    case 'updateLabOrderStatus':
      return updateLabOrderStatus(caller, String(args.labOrderId ?? ''), String(args.status ?? ''));
    case 'getLabReportUploadUrl':
      return getLabReportUploadUrl(caller, parseJson(args.payloadJson));
    case 'recordLabResult':
      return recordLabResult(caller, parseJson(args.payloadJson));
    case 'listPatientLabResults':
      return listPatientLabResults(caller, args.patientId);
    case 'getLabReportViewUrl':
      return getLabReportViewUrl(caller, String(args.labResultId ?? ''));
    default:
      throw new ForbiddenError(`Unsupported lab operation: ${String(field)}`);
  }
}

async function createLabOrderRecord(
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<LabOrderRecord> {
  // Why: Only Doctors may order lab tests.
  requireRole(caller, ['Doctor'], 'order lab test');
  const input = validateLabOrderInput(payload);

  const patRes = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: input.patientId } }),
  );
  const patient = patRes.Item as PatientRecord | undefined;
  if (!patient) throw new ValidationError('Patient not found.');
  requireSameClinic(caller, patient.clinicId);

  if (input.visitId !== 'standalone') {
    const vRes = await doc.send(
      new GetCommand({ TableName: tbl('TABLE_VISIT'), Key: { id: input.visitId } }),
    );
    const visit = vRes.Item as VisitRecord | undefined;
    if (!visit) throw new ValidationError('Visit not found.');
    requireSameClinic(caller, visit.clinicId);
  }

  const now = new Date().toISOString();
  const order: LabOrderRecord = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    visitId: input.visitId,
    patientId: input.patientId,
    orderedById: caller.userId,
    testName: input.testName,
    category: input.category,
    priority: input.priority,
    ...(input.notes ? { notes: input.notes } : {}),
    status: 'Ordered',
    createdAt: now,
    updatedAt: now,
  };
  await doc.send(new PutCommand({ TableName: tbl('TABLE_LAB_ORDER'), Item: order }));
  return order;
}

async function listClinicLabOrders(
  caller: CallerContext,
  rawPatientId: unknown,
): Promise<LabOrderRecord[]> {
  // Why: Pharmacist and Admin cannot read lab orders; Receptionist reads operational status only.
  requireRole(caller, ['Doctor', 'Nurse', 'Receptionist'], 'list lab orders');
  const patientId = typeof rawPatientId === 'string' ? rawPatientId.trim() : '';
  if (patientId) {
    const patRes = await doc.send(
      new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }),
    );
    const patient = patRes.Item as PatientRecord | undefined;
    if (!patient) throw new ValidationError('Patient not found.');
    requireSameClinic(caller, patient.clinicId);
  }

  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_LAB_ORDER'),
      FilterExpression: patientId ? 'clinicId = :c AND patientId = :p' : 'clinicId = :c',
      ExpressionAttributeValues: patientId
        ? { ':c': caller.clinicId, ':p': patientId }
        : { ':c': caller.clinicId },
    }),
  );

  const items = ((res.Items ?? []) as LabOrderRecord[]).sort((a, b) =>
    String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? '')),
  );
  if (caller.role === 'Receptionist') {
    return items.map((o) => ({ ...o, notes: undefined }));
  }
  return items;
}

async function updateLabOrderStatus(
  caller: CallerContext,
  labOrderId: string,
  status: string,
): Promise<LabOrderRecord> {
  requireRole(caller, ['Doctor', 'Nurse'], 'update lab order status');
  const normalized = status.trim();
  if (!VALID_LAB_ORDER_STATUSES.has(normalized)) {
    throw new ValidationError('Invalid lab order status.');
  }
  const existing = await getClinicLabOrder(caller, labOrderId.trim());
  const now = new Date().toISOString();
  await doc.send(
    new UpdateCommand({
      TableName: tbl('TABLE_LAB_ORDER'),
      Key: { id: existing.id },
      UpdateExpression: 'SET #s = :s, updatedAt = :u',
      ExpressionAttributeNames: { '#s': 'status' },
      ExpressionAttributeValues: { ':s': normalized, ':u': now },
    }),
  );
  return {
    ...existing,
    status: normalized as LabOrderRecord['status'],
    updatedAt: now,
  };
}

async function getLabReportUploadUrl(
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<{ uploadUrl: string; s3Key: string; contentType: string; expiresInSeconds: number }> {
  // Why: Only Doctors and Nurses may upload lab reports to private clinic storage.
  requireRole(caller, ['Doctor', 'Nurse'], 'request lab report upload URL');
  const labOrderId = String(payload.labOrderId ?? '').trim();
  if (!labOrderId) throw new ValidationError('labOrderId is required.');

  const order = await getClinicLabOrder(caller, labOrderId);
  const { s3Key, contentType } = validateLabUploadRequest({
    clinicId: caller.clinicId,
    patientId: order.patientId,
    labOrderId: order.id,
    fileName: String(payload.fileName ?? ''),
    contentType: String(payload.contentType ?? ''),
    byteSize: payload.byteSize,
  });

  const expiresInSeconds = 300;
  const uploadUrl = await getSignedUrl(
    s3,
    new PutObjectCommand({
      Bucket: labBucket(),
      Key: s3Key,
      ContentType: contentType,
    }),
    { expiresIn: expiresInSeconds },
  );

  return { uploadUrl, s3Key, contentType, expiresInSeconds };
}

async function recordLabResult(
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<LabResultRecord> {
  // Why: Only Doctors and Nurses may enter clinical lab values and attach reports.
  requireRole(caller, ['Doctor', 'Nurse'], 'record lab result');
  const input = validateLabResultInput(caller.clinicId, payload);
  const order = await getClinicLabOrder(caller, input.labOrderId);
  if (order.status === 'Cancelled') {
    throw new ValidationError('Cannot record results for a cancelled lab order.');
  }

  const now = new Date().toISOString();
  const result: LabResultRecord = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    labOrderId: order.id,
    patientId: order.patientId,
    testName: order.testName,
    valueText: input.valueText,
    ...(input.valueNumeric !== undefined ? { valueNumeric: input.valueNumeric } : {}),
    ...(input.unit ? { unit: input.unit } : {}),
    ...(input.referenceRange ? { referenceRange: input.referenceRange } : {}),
    ...(input.referenceLow !== undefined ? { referenceLow: input.referenceLow } : {}),
    ...(input.referenceHigh !== undefined ? { referenceHigh: input.referenceHigh } : {}),
    abnormalFlag: input.abnormalFlag,
    ...(input.reportS3Key ? { reportS3Key: input.reportS3Key } : {}),
    resultDate: input.resultDate,
    uploadedById: caller.userId,
    createdAt: now,
    updatedAt: now,
  };

  await doc.send(
    new TransactWriteCommand({
      TransactItems: [
        { Put: { TableName: tbl('TABLE_LAB_RESULT'), Item: result } },
        {
          Update: {
            TableName: tbl('TABLE_LAB_ORDER'),
            Key: { id: order.id },
            UpdateExpression: 'SET #s = :completed, updatedAt = :now',
            ConditionExpression: 'clinicId = :c',
            ExpressionAttributeNames: { '#s': 'status' },
            ExpressionAttributeValues: {
              ':completed': 'Completed',
              ':now': now,
              ':c': caller.clinicId,
            },
          },
        },
      ],
    }),
  );

  return result;
}

async function listPatientLabResults(
  caller: CallerContext,
  rawPatientId: unknown,
): Promise<LabResultRecord[]> {
  // Why: Clinical lab values, flags, and S3 keys are restricted to Doctor and Nurse only.
  requireRole(caller, ['Doctor', 'Nurse'], 'read lab results');
  const patientId = typeof rawPatientId === 'string' ? rawPatientId.trim() : '';
  if (patientId) {
    const patRes = await doc.send(
      new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }),
    );
    const patient = patRes.Item as PatientRecord | undefined;
    if (!patient) throw new ValidationError('Patient not found.');
    requireSameClinic(caller, patient.clinicId);
  }
  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_LAB_RESULT'),
      FilterExpression: patientId ? 'clinicId = :c AND patientId = :p' : 'clinicId = :c',
      ExpressionAttributeValues: patientId
        ? { ':c': caller.clinicId, ':p': patientId }
        : { ':c': caller.clinicId },
    }),
  );

  return ((res.Items ?? []) as LabResultRecord[]).sort((a, b) =>
    String(a.resultDate ?? '').localeCompare(String(b.resultDate ?? '')),
  );
}

async function getLabReportViewUrl(
  caller: CallerContext,
  labResultId: string,
): Promise<{ viewUrl: string; s3Key: string; expiresInSeconds: number }> {
  // Why: Private report downloads require Doctor/Nurse membership in the matching clinic.
  requireRole(caller, ['Doctor', 'Nurse'], 'view lab report');
  const res = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_LAB_RESULT'), Key: { id: labResultId.trim() } }),
  );
  const result = res.Item as LabResultRecord | undefined;
  if (!result) throw new ValidationError('Lab result not found.');
  requireSameClinic(caller, result.clinicId);
  const s3Key = validateLabReportS3Key(caller.clinicId, result.reportS3Key);
  if (!s3Key) throw new ValidationError('This lab result has no uploaded report file.');

  const expiresInSeconds = 300;
  const viewUrl = await getSignedUrl(
    s3,
    new GetObjectCommand({ Bucket: labBucket(), Key: s3Key }),
    { expiresIn: expiresInSeconds },
  );
  return { viewUrl, s3Key, expiresInSeconds };
}
