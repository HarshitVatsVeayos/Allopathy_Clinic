// File: amplify/functions/clinical-ops/dynamo_handler.ts
// Purpose: DynamoDB-backed handlers for custom Amplify Gen 2 mutations with atomic stock & audit.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  TransactWriteCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { buildAuditEntry } from './audit.ts';
import { requireRole, requireSameClinic } from './authz.ts';
import { handleRecordOperation } from './dynamo_records.ts';
import {
  type AllergyRecord,
  type BillLineItem,
  type CallerContext,
  ForbiddenError,
  type PatientRecord,
  type PrescriptionItem,
  type PrescriptionRecord,
  type StockBatchRecord,
  ValidationError,
  type VisitRecord,
} from './types.ts';
import {
  calculateBillTotalPaise,
  formatIstDate,
  validateDispenseRequest,
  validatePrescriptionSigning,
} from './validation.ts';

const doc = DynamoDBDocumentClient.from(new DynamoDBClient({}));

function table(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

async function writeAudit(
  caller: CallerContext,
  action: string,
  resourceType: string,
  resourceId: string,
  outcome: 'Allowed' | 'Denied',
  summary: string,
): Promise<void> {
  const entry = buildAuditEntry({
    id: randomUUID(),
    caller,
    action,
    resourceType,
    resourceId,
    outcome,
    summary,
    timestamp: new Date().toISOString(),
  });
  await doc.send(new PutCommand({ TableName: table('TABLE_AUDIT_LOG'), Item: entry }));
}

/**
 * Executes a server-enforced custom mutation against DynamoDB and writes an AuditLog.
 * Why: Ensures clinicId comes from Cognito claims and stock/bill math run server-side.
 */
export async function handleDynamoMutation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  try {
    const res = await executeField(caller, field, args);
    await writeAudit(caller, String(field), 'Mutation', String(args.patientId ?? args.prescriptionId ?? args.visitId ?? 'none'), 'Allowed', `Executed ${String(field)}`);
    return res;
  } catch (err) {
    if (err instanceof ForbiddenError) {
      await writeAudit(caller, String(field), 'Mutation', 'forbidden', 'Denied', err.message);
    }
    throw err;
  }
}

async function executeField(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  switch (field) {
    case 'createQueueToken':
      return createQueueToken(caller, String(args.patientId ?? ''), String(args.doctorId ?? ''), args.appointmentId ? String(args.appointmentId) : undefined);
    case 'signPrescription':
      return signPrescription(caller, String(args.prescriptionId ?? ''), typeof args.allergyOverrideReason === 'string' ? args.allergyOverrideReason : undefined);
    case 'createVisitCorrection':
      return createVisitCorrection(caller, String(args.visitId ?? ''), (args.changesJson as Record<string, string>) ?? {});
    case 'dispensePrescription':
      return dispensePrescription(caller, String(args.prescriptionId ?? ''), (args.itemsJson as Array<{ medicineId: string; stockBatchId: string; quantityDispensed: number }>) ?? []);
    case 'createOrPayBill':
      return createBill(caller, (args.payloadJson as { patientId?: string; items?: BillLineItem[] }) ?? {});
    default:
      return handleRecordOperation(caller, field, args);
  }
}

async function createQueueToken(
  caller: CallerContext,
  patientId: string,
  doctorId: string,
  appointmentId?: string,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Receptionist', 'Doctor'], 'create queue token');
  const patRes = await doc.send(new GetCommand({ TableName: table('TABLE_PATIENT'), Key: { id: patientId } }));
  const patient = patRes.Item as PatientRecord | undefined;
  if (!patient) throw new ValidationError('Patient not found.');
  requireSameClinic(caller, patient.clinicId);

  const queueDate = formatIstDate();
  const existing = await doc.send(
    new ScanCommand({
      TableName: table('TABLE_QUEUE_ENTRY'),
      FilterExpression: 'clinicId = :c AND queueDate = :d',
      ExpressionAttributeValues: { ':c': caller.clinicId, ':d': queueDate },
    }),
  );
  const items = existing.Items ?? [];
  const dup = items.find((q) => q.patientId === patientId && (q.status === 'Waiting' || q.status === 'InConsult'));
  if (dup) throw new ValidationError('Patient already has an active queue entry today (IST).');

  const now = new Date().toISOString();
  const entry = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    patientId,
    doctorId,
    appointmentId,
    tokenNumber: `T-${String(items.length + 1).padStart(3, '0')}`,
    queueDate,
    status: 'Waiting',
    checkedInAt: now,
    createdAt: now,
    updatedAt: now,
  };
  await doc.send(new PutCommand({ TableName: table('TABLE_QUEUE_ENTRY'), Item: entry }));
  return entry;
}

async function signPrescription(
  caller: CallerContext,
  prescriptionId: string,
  overrideReason?: string,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Doctor'], 'sign prescription');
  const rxRes = await doc.send(new GetCommand({ TableName: table('TABLE_PRESCRIPTION'), Key: { id: prescriptionId } }));
  const raw = rxRes.Item;
  if (!raw) throw new ValidationError('Prescription not found.');
  requireSameClinic(caller, String(raw.clinicId));

  const rx: PrescriptionRecord = {
    ...(raw as PrescriptionRecord),
    items: (typeof raw.itemsJson === 'string' ? JSON.parse(raw.itemsJson) : raw.itemsJson ?? []) as PrescriptionItem[],
  };
  const algRes = await doc.send(
    new ScanCommand({
      TableName: table('TABLE_ALLERGY'),
      FilterExpression: 'clinicId = :c AND patientId = :p',
      ExpressionAttributeValues: { ':c': caller.clinicId, ':p': rx.patientId },
    }),
  );
  validatePrescriptionSigning(rx, (algRes.Items ?? []) as AllergyRecord[], overrideReason);

  const now = new Date().toISOString();
  await doc.send(
    new UpdateCommand({
      TableName: table('TABLE_PRESCRIPTION'),
      Key: { id: prescriptionId },
      UpdateExpression: 'SET #s = :signed, signedAt = :at, allergyOverrideReason = :r, updatedAt = :at',
      ExpressionAttributeNames: { '#s': 'status' },
      ExpressionAttributeValues: { ':signed': 'Signed', ':at': now, ':r': overrideReason ?? null },
    }),
  );
  return { ...raw, status: 'Signed', signedAt: now };
}

async function createVisitCorrection(
  caller: CallerContext,
  visitId: string,
  changes: Record<string, string>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Doctor'], 'correct visit');
  const vRes = await doc.send(new GetCommand({ TableName: table('TABLE_VISIT'), Key: { id: visitId } }));
  const oldVisit = vRes.Item as VisitRecord | undefined;
  if (!oldVisit) throw new ValidationError('Visit not found.');
  requireSameClinic(caller, oldVisit.clinicId);
  if (oldVisit.status !== 'Signed') throw new ValidationError('Only Signed visits can be corrected.');

  const now = new Date().toISOString();
  const newVisitId = randomUUID();
  const newVisit = {
    ...oldVisit,
    ...changes,
    id: newVisitId,
    version: oldVisit.version + 1,
    parentVisitId: oldVisit.id,
    status: 'Draft',
    signedAt: null,
    createdAt: now,
    updatedAt: now,
  };
  await doc.send(
    new UpdateCommand({
      TableName: table('TABLE_VISIT'),
      Key: { id: visitId },
      UpdateExpression: 'SET #s = :sup, updatedAt = :now',
      ExpressionAttributeNames: { '#s': 'status' },
      ExpressionAttributeValues: { ':sup': 'Superseded', ':now': now },
    }),
  );
  await doc.send(new PutCommand({ TableName: table('TABLE_VISIT'), Item: newVisit }));

  const rxScan = await doc.send(
    new ScanCommand({
      TableName: table('TABLE_PRESCRIPTION'),
      FilterExpression: 'clinicId = :c AND visitId = :v',
      ExpressionAttributeValues: { ':c': caller.clinicId, ':v': visitId },
    }),
  );
  for (const rx of rxScan.Items ?? []) {
    await doc.send(
      new UpdateCommand({
        TableName: table('TABLE_PRESCRIPTION'),
        Key: { id: rx.id },
        UpdateExpression: 'SET #s = :sup, updatedAt = :now',
        ExpressionAttributeNames: { '#s': 'status' },
        ExpressionAttributeValues: { ':sup': 'Superseded', ':now': now },
      }),
    );
  }
  return newVisit;
}

async function dispensePrescription(
  caller: CallerContext,
  prescriptionId: string,
  requests: Array<{ medicineId: string; stockBatchId: string; quantityDispensed: number }>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Pharmacist'], 'dispense medicine');
  const rxRes = await doc.send(new GetCommand({ TableName: table('TABLE_PRESCRIPTION'), Key: { id: prescriptionId } }));
  const raw = rxRes.Item;
  if (!raw) throw new ValidationError('Prescription not found.');
  requireSameClinic(caller, String(raw.clinicId));

  const items = (typeof raw.itemsJson === 'string' ? JSON.parse(raw.itemsJson) : raw.itemsJson ?? []) as PrescriptionItem[];
  const rx: PrescriptionRecord = { ...(raw as PrescriptionRecord), items };
  const todayIst = formatIstDate();

  const transactItems: NonNullable<ConstructorParameters<typeof TransactWriteCommand>[0]['TransactItems']> = [];
  for (const req of requests) {
    const bRes = await doc.send(new GetCommand({ TableName: table('TABLE_STOCK_BATCH'), Key: { id: req.stockBatchId } }));
    const batch = bRes.Item as StockBatchRecord | undefined;
    if (!batch) throw new ValidationError('Stock batch not found.');
    requireSameClinic(caller, batch.clinicId);
    validateDispenseRequest({ prescription: rx, medicineId: req.medicineId, batch, quantityToDispense: req.quantityDispensed, todayIst });

    transactItems.push({
      Update: {
        TableName: table('TABLE_STOCK_BATCH'),
        Key: { id: req.stockBatchId },
        UpdateExpression: 'SET quantityOnHand = quantityOnHand - :qty',
        ConditionExpression: 'quantityOnHand >= :qty',
        ExpressionAttributeValues: { ':qty': req.quantityDispensed },
      },
    });
  }

  const updatedItems = items.map((item) => {
    const req = requests.find((r) => r.medicineId === item.medicineId);
    return req ? { ...item, dispensedQuantity: item.dispensedQuantity + req.quantityDispensed } : item;
  });
  const allDispensed = updatedItems.every((i) => i.dispensedQuantity >= i.quantity);
  const now = new Date().toISOString();
  const dispense = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    prescriptionId,
    patientId: rx.patientId,
    pharmacistId: caller.userId,
    dispensedAt: now,
    isPartial: !allDispensed,
    itemsJson: JSON.stringify(requests),
    createdAt: now,
    updatedAt: now,
  };

  transactItems.push({
    Update: {
      TableName: table('TABLE_PRESCRIPTION'),
      Key: { id: prescriptionId },
      UpdateExpression: 'SET itemsJson = :items, dispenseStatus = :ds, updatedAt = :now',
      ExpressionAttributeValues: { ':items': JSON.stringify(updatedItems), ':ds': allDispensed ? 'Dispensed' : 'Partial', ':now': now },
    },
  });
  transactItems.push({ Put: { TableName: table('TABLE_DISPENSE'), Item: dispense } });

  await doc.send(new TransactWriteCommand({ TransactItems: transactItems }));
  return dispense;
}

async function createBill(
  caller: CallerContext,
  payload: { patientId?: string; items?: BillLineItem[] },
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Admin', 'Receptionist', 'Pharmacist'], 'create bill');
  const patientId = String(payload.patientId ?? '');
  const patRes = await doc.send(new GetCommand({ TableName: table('TABLE_PATIENT'), Key: { id: patientId } }));
  const patient = patRes.Item as PatientRecord | undefined;
  if (!patient) throw new ValidationError('Patient not found.');
  requireSameClinic(caller, patient.clinicId);

  const items = payload.items ?? [];
  const totalPaise = calculateBillTotalPaise(items);
  const now = new Date().toISOString();
  const bill = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    patientId,
    billNumber: `INV-${Date.now()}`,
    itemsJson: JSON.stringify(items),
    totalPaise,
    paidPaise: 0,
    refundedPaise: 0,
    duePaise: totalPaise,
    status: totalPaise === 0 ? 'Paid' : 'Unpaid',
    createdAt: now,
    updatedAt: now,
  };
  await doc.send(new PutCommand({ TableName: table('TABLE_BILL'), Item: bill }));
  return bill;
}
