// File: amplify/functions/clinical-ops/dynamo_pharmacy.ts
// Purpose: Server-enforced Pharmacy StockBatch, Medicine, Dispense Queue, and Atomic Dispense operations.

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

import { maskPatientForRole, requireRole, requireSameClinic } from './authz.ts';
import {
  aggregateAndValidateDispense,
  computeBatchAlerts,
  type DispenseLineRequest,
  validateMedicineInput,
  validateStockAdjustmentInput,
  validateStockBatchInput,
} from './pharmacy_validation.ts';
import {
  type AllergyRecord,
  type CallerContext,
  ForbiddenError,
  type PatientRecord,
  type PrescriptionItem,
  type PrescriptionRecord,
  type StockBatchRecord,
  ValidationError,
} from './types.ts';
import { formatIstDate } from './validation.ts';

/** Minimal DynamoDB document command interface (enables live AWS + simulated unit concurrency tests). */
export interface PharmacyDocClient {
  send(command: unknown): Promise<{ Item?: Record<string, unknown>; Items?: Array<Record<string, unknown>> }>;
}

const defaultDoc: PharmacyDocClient = DynamoDBDocumentClient.from(new DynamoDBClient({}));

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function parseJsonObject(raw: unknown): Record<string, unknown> {
  if (typeof raw === 'string') return JSON.parse(raw) as Record<string, unknown>;
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) {
    return raw as Record<string, unknown>;
  }
  return {};
}

function parseJsonArray<T>(raw: unknown): T[] {
  if (typeof raw === 'string') return JSON.parse(raw) as T[];
  if (Array.isArray(raw)) return raw as T[];
  return [];
}

/** Handles all Pharmacy stock, medicine, queue, and atomic dispense operations. */
export async function handlePharmacyOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  docClient: PharmacyDocClient = defaultDoc,
): Promise<unknown> {
  switch (field) {
    case 'listClinicStockBatches':
      return listClinicStockBatches(docClient, caller, args.medicineId);
    case 'createStockBatchRecord':
      return createStockBatchRecord(docClient, caller, parseJsonObject(args.payloadJson));
    case 'adjustStockBatch':
      return adjustStockBatch(docClient, caller, parseJsonObject(args.payloadJson));
    case 'createClinicMedicine':
      return createClinicMedicine(docClient, caller, parseJsonObject(args.payloadJson));
    case 'listDispenseQueuePrescriptions':
      return listDispenseQueuePrescriptions(docClient, caller);
    case 'listClinicDispenses':
      return listClinicDispenses(docClient, caller, args.prescriptionId);
    case 'dispensePrescription':
      return dispensePrescription(
        docClient,
        caller,
        String(args.prescriptionId ?? '').trim(),
        parseJsonArray<DispenseLineRequest>(args.itemsJson),
      );
    default:
      throw new ForbiddenError(`Unsupported pharmacy operation: ${String(field)}`);
  }
}

async function listClinicStockBatches(
  doc: PharmacyDocClient,
  caller: CallerContext,
  rawMedicineId: unknown,
): Promise<Array<Record<string, unknown>>> {
  // Why: Pharmacist manages stock and Doctor may check clinic stock; Admin, Nurse, Receptionist blocked.
  requireRole(caller, ['Pharmacist', 'Doctor'], 'list stock batches');
  const medicineId = typeof rawMedicineId === 'string' ? rawMedicineId.trim() : '';
  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_STOCK_BATCH'),
      FilterExpression: medicineId ? 'clinicId = :c AND medicineId = :m' : 'clinicId = :c',
      ExpressionAttributeValues: medicineId
        ? { ':c': caller.clinicId, ':m': medicineId }
        : { ':c': caller.clinicId },
    }),
  );

  const todayIst = formatIstDate();
  return ((res.Items ?? []) as unknown as StockBatchRecord[])
    .sort((a, b) => a.expiryDate.localeCompare(b.expiryDate))
    .map((batch) => ({
      ...batch,
      ...computeBatchAlerts(batch, todayIst),
    }));
}

async function createStockBatchRecord(
  doc: PharmacyDocClient,
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Pharmacist'], 'create stock batch');
  const input = validateStockBatchInput(payload);
  const now = new Date().toISOString();
  const batch: StockBatchRecord = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    ...input,
    createdAt: now,
    updatedAt: now,
  };
  await doc.send(new PutCommand({ TableName: tbl('TABLE_STOCK_BATCH'), Item: batch as unknown as Record<string, unknown> }));
  return { ...batch, ...computeBatchAlerts(batch, formatIstDate()) };
}

async function adjustStockBatch(
  doc: PharmacyDocClient,
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Pharmacist'], 'adjust stock batch');
  const { stockBatchId, delta } = validateStockAdjustmentInput(payload);
  const existingRes = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_STOCK_BATCH'), Key: { id: stockBatchId } }),
  );
  const batch = existingRes.Item as StockBatchRecord | undefined;
  if (!batch) throw new ValidationError('Stock batch not found.');
  requireSameClinic(caller, batch.clinicId);

  const now = new Date().toISOString();
  const absDec = delta < 0 ? Math.abs(delta) : 0;
  try {
    await doc.send(
      new UpdateCommand({
        TableName: tbl('TABLE_STOCK_BATCH'),
        Key: { id: stockBatchId },
        UpdateExpression: 'SET quantityOnHand = quantityOnHand + :delta, updatedAt = :now',
        ConditionExpression:
          delta < 0
            ? 'clinicId = :c AND quantityOnHand >= :absDec'
            : 'attribute_exists(id) AND clinicId = :c',
        ExpressionAttributeValues:
          delta < 0
            ? { ':delta': delta, ':now': now, ':c': caller.clinicId, ':absDec': absDec }
            : { ':delta': delta, ':now': now, ':c': caller.clinicId },
      }),
    );
  } catch (err) {
    if ((err as { name?: string })?.name === 'ConditionalCheckFailedException') {
      throw new ValidationError(`Insufficient stock in batch ${batch.batchNumber}; quantity cannot drop below zero.`);
    }
    throw err;
  }

  const updated: StockBatchRecord = {
    ...batch,
    quantityOnHand: batch.quantityOnHand + delta,
    updatedAt: now,
  };
  return { ...updated, ...computeBatchAlerts(updated, formatIstDate()) };
}

async function createClinicMedicine(
  doc: PharmacyDocClient,
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Pharmacist', 'Doctor'], 'create clinic medicine');
  const input = validateMedicineInput(payload);
  const now = new Date().toISOString();
  const med = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    ...input,
    isActive: true,
    createdAt: now,
    updatedAt: now,
  };
  await doc.send(new PutCommand({ TableName: tbl('TABLE_MEDICINE'), Item: med }));
  return med;
}

async function listDispenseQueuePrescriptions(
  doc: PharmacyDocClient,
  caller: CallerContext,
): Promise<Array<Record<string, unknown>>> {
  // Why: Pharmacist sees Signed (non-Superseded) prescriptions + allergies + DPDP-masked patient info.
  requireRole(caller, ['Pharmacist'], 'view pharmacy dispense queue');
  const [rxRes, patRes, algRes] = await Promise.all([
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_PRESCRIPTION'),
        FilterExpression: 'clinicId = :c AND #s = :signed',
        ExpressionAttributeNames: { '#s': 'status' },
        ExpressionAttributeValues: { ':c': caller.clinicId, ':signed': 'Signed' },
      }),
    ),
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_PATIENT'),
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      }),
    ),
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_ALLERGY'),
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      }),
    ),
  ]);

  const patientsById = new Map<string, PatientRecord>();
  for (const p of (patRes.Items ?? []) as unknown as PatientRecord[]) {
    patientsById.set(p.id, maskPatientForRole(p, caller.role));
  }
  const allergiesByPatient = new Map<string, string[]>();
  for (const a of (algRes.Items ?? []) as unknown as AllergyRecord[]) {
    const arr = allergiesByPatient.get(a.patientId) ?? [];
    arr.push(a.allergen);
    allergiesByPatient.set(a.patientId, arr);
  }

  return ((rxRes.Items ?? []) as Array<Record<string, unknown>>)
    .sort((a, b) => String(b.signedAt ?? b.createdAt ?? '').localeCompare(String(a.signedAt ?? a.createdAt ?? '')))
    .map((raw) => {
      const pid = String(raw.patientId ?? '');
      const items = parseJsonArray<PrescriptionItem>(raw.itemsJson);
      return {
        id: raw.id,
        clinicId: raw.clinicId,
        visitId: raw.visitId,
        patientId: pid,
        doctorId: raw.doctorId,
        status: raw.status,
        dispenseStatus: raw.dispenseStatus ?? 'Pending',
        signedAt: raw.signedAt ?? null,
        allergyOverrideReason: raw.allergyOverrideReason ?? null,
        items,
        patient: patientsById.get(pid) ?? null,
        allergies: allergiesByPatient.get(pid) ?? [],
      };
    });
}

async function listClinicDispenses(
  doc: PharmacyDocClient,
  caller: CallerContext,
  rawPrescriptionId: unknown,
): Promise<Array<Record<string, unknown>>> {
  requireRole(caller, ['Pharmacist', 'Doctor'], 'list pharmacy dispenses');
  const prescriptionId = typeof rawPrescriptionId === 'string' ? rawPrescriptionId.trim() : '';
  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_DISPENSE'),
      FilterExpression: prescriptionId
        ? 'clinicId = :c AND prescriptionId = :p'
        : 'clinicId = :c',
      ExpressionAttributeValues: prescriptionId
        ? { ':c': caller.clinicId, ':p': prescriptionId }
        : { ':c': caller.clinicId },
    }),
  );

  return ((res.Items ?? []) as Array<Record<string, unknown>>)
    .sort((a, b) => String(b.dispensedAt ?? '').localeCompare(String(a.dispensedAt ?? '')))
    .map((d) => ({
      ...d,
      items: parseJsonArray<Record<string, unknown>>(d.itemsJson),
    }));
}

async function dispensePrescription(
  doc: PharmacyDocClient,
  caller: CallerContext,
  prescriptionId: string,
  requests: DispenseLineRequest[],
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Pharmacist'], 'dispense medicine');
  if (!prescriptionId) throw new ValidationError('prescriptionId is required.');

  const rxRes = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_PRESCRIPTION'), Key: { id: prescriptionId } }),
  );
  const raw = rxRes.Item;
  if (!raw) throw new ValidationError('Prescription not found.');
  requireSameClinic(caller, String(raw.clinicId));

  const items = parseJsonArray<PrescriptionItem>(raw.itemsJson);
  const rx: PrescriptionRecord = { ...(raw as unknown as PrescriptionRecord), items };
  const todayIst = formatIstDate();

  const uniqueBatchIds = [...new Set(requests.map((r) => String(r.stockBatchId ?? '').trim()))];
  const batchesById = new Map<string, StockBatchRecord>();
  for (const batchId of uniqueBatchIds) {
    if (!batchId) throw new ValidationError('stockBatchId is required.');
    const bRes = await doc.send(
      new GetCommand({ TableName: tbl('TABLE_STOCK_BATCH'), Key: { id: batchId } }),
    );
    const batch = bRes.Item as StockBatchRecord | undefined;
    if (!batch) throw new ValidationError('Stock batch not found.');
    requireSameClinic(caller, batch.clinicId);
    batchesById.set(batch.id, batch);
  }

  const { perBatchQty, perMedicineQty } = aggregateAndValidateDispense({
    prescription: rx,
    requests,
    batchesById,
    todayIst,
  });

  const now = new Date().toISOString();
  const transactItems: NonNullable<ConstructorParameters<typeof TransactWriteCommand>[0]['TransactItems']> = [];

  for (const [batchId, qty] of perBatchQty.entries()) {
    transactItems.push({
      Update: {
        TableName: tbl('TABLE_STOCK_BATCH'),
        Key: { id: batchId },
        UpdateExpression: 'SET quantityOnHand = quantityOnHand - :qty, updatedAt = :now',
        // Why: Enforce stock >= qty, non-expired date, and same clinic atomically at commit time.
        ConditionExpression: 'clinicId = :c AND expiryDate >= :today AND quantityOnHand >= :qty',
        ExpressionAttributeValues: {
          ':qty': qty,
          ':now': now,
          ':c': caller.clinicId,
          ':today': todayIst,
        },
      },
    });
  }

  const updatedItems = items.map((item) => {
    const added = perMedicineQty.get(item.medicineId) ?? 0;
    return added > 0
      ? { ...item, dispensedQuantity: item.dispensedQuantity + added }
      : item;
  });
  const allDispensed = updatedItems.every((i) => i.dispensedQuantity >= i.quantity);
  const newItemsSerialized =
    typeof raw.itemsJson === 'string' ? JSON.stringify(updatedItems) : updatedItems;

  const dispensedLines = requests.map((req) => {
    const batch = batchesById.get(req.stockBatchId)!;
    return {
      medicineId: req.medicineId,
      stockBatchId: batch.id,
      batchNumber: batch.batchNumber,
      quantityDispensed: req.quantityDispensed,
      unitPricePaise: batch.mrpPaise,
    };
  });

  const dispense = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    prescriptionId,
    patientId: rx.patientId,
    pharmacistId: caller.userId,
    dispensedAt: now,
    isPartial: !allDispensed,
    itemsJson: JSON.stringify(dispensedLines),
    createdAt: now,
    updatedAt: now,
  };

  transactItems.push({
    Update: {
      TableName: tbl('TABLE_PRESCRIPTION'),
      Key: { id: prescriptionId },
      UpdateExpression: 'SET itemsJson = :items, dispenseStatus = :ds, updatedAt = :now',
      // Why: Optimistic lock prevents two concurrent pharmacists or Visit correction from corrupting Rx totals.
      ConditionExpression: 'clinicId = :c AND #s = :signed AND itemsJson = :expectedItems',
      ExpressionAttributeNames: { '#s': 'status' },
      ExpressionAttributeValues: {
        ':items': newItemsSerialized,
        ':ds': allDispensed ? 'Dispensed' : 'Partial',
        ':now': now,
        ':c': caller.clinicId,
        ':signed': 'Signed',
        ':expectedItems': raw.itemsJson,
      },
    },
  });
  transactItems.push({ Put: { TableName: tbl('TABLE_DISPENSE'), Item: dispense } });

  try {
    await doc.send(new TransactWriteCommand({ TransactItems: transactItems }));
  } catch (err) {
    if ((err as { name?: string })?.name === 'TransactionCanceledException') {
      throw new ValidationError(
        'Dispense conflicted with concurrent stock/prescription update or batch is expired/depleted. Refresh and retry.',
      );
    }
    throw err;
  }
  return { ...dispense, items: dispensedLines };
}
