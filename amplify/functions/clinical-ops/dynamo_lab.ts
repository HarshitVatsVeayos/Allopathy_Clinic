// File: amplify/functions/clinical-ops/dynamo_lab.ts
// Purpose: Server-enforced branch-level LabOrder/LabResult ops with Doctor cross-branch read audit.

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

import { recordCrossBranchDoctorReadAudit } from './audit.ts';
import {
  callerAssignedBranches,
  effectiveBranchId,
  requireAllowedBranch,
  requireRole,
  requireSameClinic,
  resolveReadBranchIds,
  resolveWriteBranchId,
} from './authz.ts';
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

async function getClinicBranchLabOrder(
  caller: CallerContext,
  labOrderId: string,
): Promise<LabOrderRecord> {
  const res = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_LAB_ORDER'), Key: { id: labOrderId } }),
  );
  const order = res.Item as LabOrderRecord | undefined;
  if (!order) throw new ValidationError('Lab order not found.');
  requireSameClinic(caller, order.clinicId);
  requireAllowedBranch(caller, order.branchId);
  return order;
}

/** Handles all LabOrder and LabResult AppSync operations with clinic, branch, and audit checks. */
export async function handleLabOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  switch (field) {
    case 'createLabOrderRecord':
      return createLabOrderRecord(caller, parseJson(args.payloadJson));
    case 'listClinicLabOrders':
      return listClinicLabOrders(caller, args.patientId, args.branchId);
    case 'updateLabOrderStatus':
      return updateLabOrderStatus(caller, String(args.labOrderId ?? ''), String(args.status ?? ''));
    case 'getLabReportUploadUrl':
      return getLabReportUploadUrl(caller, parseJson(args.payloadJson));
    case 'recordLabResult':
      return recordLabResult(caller, parseJson(args.payloadJson));
    case 'listPatientLabResults':
      return listPatientLabResults(caller, args.patientId, args.branchId);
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
  requireRole(caller, ['Doctor'], 'order lab test');
  let branchId = resolveWriteBranchId(caller, payload.branchId);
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
    branchId = requireAllowedBranch(caller, visit.branchId);
  }

  const now = new Date().toISOString();
  const order: LabOrderRecord = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    branchId,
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
  rawBranchId: unknown,
): Promise<LabOrderRecord[]> {
  requireRole(caller, ['Doctor', 'Nurse', 'Receptionist'], 'list lab orders');
  const patientId = typeof rawPatientId === 'string' ? rawPatientId.trim() : '';
  const requestedBranch = typeof rawBranchId === 'string' ? rawBranchId.trim() : '';
  const assignedSet = new Set(callerAssignedBranches(caller));
  if (assignedSet.size === 0) {
    throw new ForbiddenError('No active branch assigned to this staff account.');
  }

  if (patientId) {
    const patRes = await doc.send(
      new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }),
    );
    const patient = patRes.Item as PatientRecord | undefined;
    if (!patient) throw new ValidationError('Patient not found.');
    requireSameClinic(caller, patient.clinicId);
  }

  // Why: When viewing a specific patient across clinic branches as Doctor (no foreign branchId filter),
  // allow reading past clinic lab orders with an AuditLog entry; otherwise restrict to assigned branches.
  const doctorCrossBranchPatientView =
    caller.role === 'Doctor' && patientId.length > 0 && requestedBranch.length === 0;
  const branchIds = doctorCrossBranchPatientView
    ? null
    : new Set(resolveReadBranchIds(caller, rawBranchId));

  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_LAB_ORDER'),
      FilterExpression: patientId ? 'clinicId = :c AND patientId = :p' : 'clinicId = :c',
      ExpressionAttributeValues: patientId
        ? { ':c': caller.clinicId, ':p': patientId }
        : { ':c': caller.clinicId },
    }),
  );

  const rawItems = (res.Items ?? []) as LabOrderRecord[];
  const items = (
    branchIds
      ? rawItems.filter((o) =>
          branchIds.has(effectiveBranchId(o.branchId, caller.clinicId)),
        )
      : rawItems
  ).sort((a, b) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? '')));

  if (doctorCrossBranchPatientView) {
    const cross = items
      .map((o) => effectiveBranchId(o.branchId, caller.clinicId))
      .filter((b) => !assignedSet.has(b));
    if (cross.length > 0) {
      await recordCrossBranchDoctorReadAudit(doc, caller, 'LabOrder', patientId, cross);
    }
  }
  return caller.role === 'Receptionist'
    ? items.map((o) => ({ ...o, notes: undefined }))
    : items;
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
  const existing = await getClinicBranchLabOrder(caller, labOrderId.trim());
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
  return { ...existing, status: normalized as LabOrderRecord['status'], updatedAt: now };
}

async function getLabReportUploadUrl(
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<{ uploadUrl: string; s3Key: string; contentType: string; expiresInSeconds: number }> {
  requireRole(caller, ['Doctor', 'Nurse'], 'request lab report upload URL');
  const labOrderId = String(payload.labOrderId ?? '').trim();
  if (!labOrderId) throw new ValidationError('labOrderId is required.');

  const order = await getClinicBranchLabOrder(caller, labOrderId);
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
    new PutObjectCommand({ Bucket: labBucket(), Key: s3Key, ContentType: contentType }),
    { expiresIn: expiresInSeconds },
  );
  return { uploadUrl, s3Key, contentType, expiresInSeconds };
}

async function recordLabResult(
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<LabResultRecord> {
  requireRole(caller, ['Doctor', 'Nurse'], 'record lab result');
  const input = validateLabResultInput(caller.clinicId, payload);
  const order = await getClinicBranchLabOrder(caller, input.labOrderId);
  if (order.status === 'Cancelled') {
    throw new ValidationError('Cannot record results for a cancelled lab order.');
  }

  const branchId = effectiveBranchId(order.branchId, caller.clinicId);
  const now = new Date().toISOString();
  const result: LabResultRecord = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    branchId,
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
            ExpressionAttributeValues: { ':completed': 'Completed', ':now': now, ':c': caller.clinicId },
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
  rawBranchId: unknown,
): Promise<LabResultRecord[]> {
  requireRole(caller, ['Doctor', 'Nurse'], 'read lab results');
  const patientId = typeof rawPatientId === 'string' ? rawPatientId.trim() : '';
  const requestedBranch = typeof rawBranchId === 'string' ? rawBranchId.trim() : '';
  const assignedSet = new Set(callerAssignedBranches(caller));
  if (assignedSet.size === 0) {
    throw new ForbiddenError('No active branch assigned to this staff account.');
  }

  if (patientId) {
    const patRes = await doc.send(
      new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }),
    );
    const patient = patRes.Item as PatientRecord | undefined;
    if (!patient) throw new ValidationError('Patient not found.');
    requireSameClinic(caller, patient.clinicId);
  }

  const doctorCrossBranchView =
    caller.role === 'Doctor' && patientId.length > 0 && requestedBranch.length === 0;
  const branchIds = doctorCrossBranchView
    ? null
    : new Set(resolveReadBranchIds(caller, rawBranchId));

  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_LAB_RESULT'),
      FilterExpression: patientId ? 'clinicId = :c AND patientId = :p' : 'clinicId = :c',
      ExpressionAttributeValues: patientId
        ? { ':c': caller.clinicId, ':p': patientId }
        : { ':c': caller.clinicId },
    }),
  );

  const rawItems = (res.Items ?? []) as LabResultRecord[];
  const items = (
    branchIds
      ? rawItems.filter((r) =>
          branchIds.has(effectiveBranchId(r.branchId, caller.clinicId)),
        )
      : rawItems
  ).sort((a, b) => String(a.resultDate ?? '').localeCompare(String(b.resultDate ?? '')));

  if (doctorCrossBranchView) {
    const cross = items
      .map((r) => effectiveBranchId(r.branchId, caller.clinicId))
      .filter((b) => !assignedSet.has(b));
    if (cross.length > 0) {
      await recordCrossBranchDoctorReadAudit(doc, caller, 'LabResult', patientId, cross);
    }
  }
  return items;
}

async function getLabReportViewUrl(
  caller: CallerContext,
  labResultId: string,
): Promise<{ viewUrl: string; s3Key: string; expiresInSeconds: number }> {
  requireRole(caller, ['Doctor', 'Nurse'], 'view lab report');
  const res = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_LAB_RESULT'), Key: { id: labResultId.trim() } }),
  );
  const result = res.Item as LabResultRecord | undefined;
  if (!result) throw new ValidationError('Lab result not found.');
  requireSameClinic(caller, result.clinicId);
  const resultBranch = effectiveBranchId(result.branchId, caller.clinicId);
  if (!callerAssignedBranches(caller).includes(resultBranch)) {
    // Why: Doctors can view past lab PDFs across clinic branches with audit logging; Nurses cannot.
    if (caller.role !== 'Doctor') {
      throw new ForbiddenError('Cross-branch access is forbidden.');
    }
    await recordCrossBranchDoctorReadAudit(doc, caller, 'LabReport', result.id, [resultBranch]);
  }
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
