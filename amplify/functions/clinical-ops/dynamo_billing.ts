// File: amplify/functions/clinical-ops/dynamo_billing.ts
// Purpose: Branch-scoped Billing, clinic GST calculation, part payments (Cash/UPI), receipts, and refunds.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  TransactWriteCommand,
} from '@aws-sdk/lib-dynamodb';

import {
  effectiveBranchId,
  requireAllowedBranch,
  requireRole,
  requireSameClinic,
  resolveReadBranchIds,
  resolveWriteBranchId,
} from './authz.ts';
import {
  type BillLineItem,
  type CallerContext,
  ForbiddenError,
  type PatientRecord,
  ValidationError,
} from './types.ts';
import { calculateBillBreakdownPaise } from './validation.ts';

const doc = DynamoDBDocumentClient.from(new DynamoDBClient({}));

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function parseJson(raw: unknown): Record<string, unknown> {
  if (typeof raw === 'string') return JSON.parse(raw) as Record<string, unknown>;
  if (raw && typeof raw === 'object') return raw as Record<string, unknown>;
  return {};
}

/** Handles branch-scoped Billing, Payment, Receipt, and Refund operations (PlatformAdmin blocked). */
export async function handleBillingOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  switch (field) {
    case 'createOrPayBill':
      return createBill(caller, parseJson(args.payloadJson));
    case 'listClinicBills':
      return listClinicBills(caller, args.branchId);
    case 'recordBillPayment':
      return recordBillPayment(caller, parseJson(args.payloadJson));
    case 'recordBillRefund':
      return recordBillRefund(caller, parseJson(args.payloadJson));
    default:
      throw new ForbiddenError(`Unsupported billing operation: ${String(field)}`);
  }
}

async function createBill(
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  // Why: Only clinic Admin, Receptionist, or Pharmacist can create bills; PlatformAdmin blocked.
  requireRole(caller, ['Admin', 'Receptionist', 'Pharmacist'], 'create bill');
  let branchId = resolveWriteBranchId(caller, payload.branchId);
  const patientId = String(payload.patientId ?? '');
  const patRes = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }),
  );
  const patient = patRes.Item as PatientRecord | undefined;
  if (!patient) throw new ValidationError('Patient not found.');
  requireSameClinic(caller, patient.clinicId);

  if (typeof payload.visitId === 'string' && payload.visitId) {
    const vRes = await doc.send(
      new GetCommand({ TableName: tbl('TABLE_VISIT'), Key: { id: payload.visitId } }),
    );
    if (!vRes.Item) throw new ValidationError('Visit not found.');
    requireSameClinic(caller, String(vRes.Item.clinicId));
    branchId = requireAllowedBranch(caller, vRes.Item.branchId);
  }
  if (typeof payload.dispenseId === 'string' && payload.dispenseId) {
    const dRes = await doc.send(
      new GetCommand({ TableName: tbl('TABLE_DISPENSE'), Key: { id: payload.dispenseId } }),
    );
    if (!dRes.Item) throw new ValidationError('Dispense record not found.');
    requireSameClinic(caller, String(dRes.Item.clinicId));
    branchId = requireAllowedBranch(caller, dRes.Item.branchId);
  }

  const rawItems = Array.isArray(payload.items) ? (payload.items as BillLineItem[]) : [];
  if (rawItems.length === 0) throw new ValidationError('At least one bill line item is required.');

  // Why: Read GSTIN and GST rate from server-side Clinic settings so client cannot alter tax rates.
  const clinicRes = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_CLINIC'),
      FilterExpression: 'clinicId = :c',
      ExpressionAttributeValues: { ':c': caller.clinicId },
    }),
  );
  const clinic = (clinicRes.Items ?? [])[0] as { gstin?: string; gstRatePct?: number } | undefined;
  const gstRatePct = Number(clinic?.gstRatePct ?? 0);
  const clinicGstin = clinic?.gstin ? String(clinic.gstin) : null;

  const { subtotalPaise, gstPaise, totalPaise } = calculateBillBreakdownPaise(rawItems, gstRatePct);
  const stampedItems = rawItems.map((item) => ({ ...item, gstPct: gstRatePct }));
  const now = new Date().toISOString();
  const bill = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    branchId,
    patientId,
    visitId: typeof payload.visitId === 'string' ? payload.visitId : null,
    dispenseId: typeof payload.dispenseId === 'string' ? payload.dispenseId : null,
    billNumber: `INV-${Date.now().toString().slice(-8)}`,
    clinicGstin,
    gstRatePct,
    subtotalPaise,
    gstPaise,
    itemsJson: JSON.stringify(stampedItems),
    totalPaise,
    paidPaise: 0,
    refundedPaise: 0,
    duePaise: totalPaise,
    status: totalPaise === 0 ? 'Paid' : 'Unpaid',
    createdAt: now,
    updatedAt: now,
  };
  await doc.send(new PutCommand({ TableName: tbl('TABLE_BILL'), Item: bill }));
  return { ...bill, payments: [] };
}

async function listClinicBills(
  caller: CallerContext,
  rawBranchId: unknown,
): Promise<unknown[]> {
  requireRole(caller, ['Admin', 'Receptionist', 'Pharmacist', 'Doctor'], 'list bills');
  const branchIds = new Set(resolveReadBranchIds(caller, rawBranchId));
  const [billsRes, paymentsRes] = await Promise.all([
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_BILL'),
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      }),
    ),
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_PAYMENT'),
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      }),
    ),
  ]);

  const byBill = new Map<string, Array<Record<string, unknown>>>();
  for (const p of paymentsRes.Items ?? []) {
    if (!branchIds.has(effectiveBranchId(p.branchId, caller.clinicId))) continue;
    const bId = String(p.billId ?? '');
    const list = byBill.get(bId) ?? [];
    list.push(p);
    byBill.set(bId, list);
  }

  return (billsRes.Items ?? [])
    .filter((b) => branchIds.has(effectiveBranchId(b.branchId, caller.clinicId)))
    .map((b) => ({
      ...b,
      payments: (byBill.get(String(b.id)) ?? []).sort((x, y) =>
        String(x.recordedAt ?? '').localeCompare(String(y.recordedAt ?? '')),
      ),
    }))
    .sort((a, b) =>
      String((b as Record<string, unknown>).createdAt ?? '').localeCompare(
        String((a as Record<string, unknown>).createdAt ?? ''),
      ),
    );
}

async function recordBillPayment(
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Admin', 'Receptionist', 'Pharmacist'], 'record payment');
  const billId = String(payload.billId ?? '');
  const mode = String(payload.mode ?? 'Cash');
  const amountPaise = Number(payload.amountPaise ?? 0);
  const referenceNumber =
    typeof payload.referenceNumber === 'string' ? payload.referenceNumber.trim() : '';

  if (mode !== 'Cash' && mode !== 'UPI') throw new ValidationError('Payment mode must be Cash or UPI.');
  if (!Number.isInteger(amountPaise) || amountPaise <= 0) {
    throw new ValidationError('Payment amountPaise must be a positive integer.');
  }
  if (mode === 'UPI' && !referenceNumber) {
    throw new ValidationError('UPI reference / UTR number is required for manual UPI payments.');
  }

  const bRes = await doc.send(new GetCommand({ TableName: tbl('TABLE_BILL'), Key: { id: billId } }));
  const bill = bRes.Item as Record<string, unknown> | undefined;
  if (!bill) throw new ValidationError('Bill not found.');
  requireSameClinic(caller, String(bill.clinicId));
  const branchId = requireAllowedBranch(caller, bill.branchId);

  const currentDue = Number(bill.duePaise ?? 0);
  const currentPaid = Number(bill.paidPaise ?? 0);
  if (amountPaise > currentDue) {
    throw new ValidationError(
      `Payment (${amountPaise} paise) cannot exceed remaining due (${currentDue} paise).`,
    );
  }

  const nextPaid = currentPaid + amountPaise;
  const nextDue = currentDue - amountPaise;
  const nextStatus = nextDue === 0 ? 'Paid' : 'Partial';
  const now = new Date().toISOString();

  const payment = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    branchId,
    billId,
    patientId: String(bill.patientId),
    type: 'Payment',
    mode,
    amountPaise,
    receiptNumber: `RCPT-${Date.now().toString().slice(-8)}`,
    referenceNumber: referenceNumber || null,
    reason: null,
    recordedById: caller.userId,
    recordedAt: now,
    createdAt: now,
    updatedAt: now,
  };

  await doc.send(
    new TransactWriteCommand({
      TransactItems: [
        {
          Update: {
            TableName: tbl('TABLE_BILL'),
            Key: { id: billId },
            UpdateExpression: 'SET paidPaise = :paid, duePaise = :due, #s = :st, updatedAt = :now',
            ConditionExpression: 'duePaise >= :amt',
            ExpressionAttributeNames: { '#s': 'status' },
            ExpressionAttributeValues: {
              ':paid': nextPaid,
              ':due': nextDue,
              ':st': nextStatus,
              ':amt': amountPaise,
              ':now': now,
            },
          },
        },
        { Put: { TableName: tbl('TABLE_PAYMENT'), Item: payment } },
      ],
    }),
  );

  return {
    bill: { ...bill, paidPaise: nextPaid, duePaise: nextDue, status: nextStatus, updatedAt: now },
    payment,
  };
}

async function recordBillRefund(
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Admin', 'Receptionist', 'Pharmacist'], 'issue refund');
  const billId = String(payload.billId ?? '');
  const mode = String(payload.mode ?? 'Cash');
  const amountPaise = Number(payload.amountPaise ?? 0);
  const reason = typeof payload.reason === 'string' ? payload.reason.trim() : '';
  const referenceNumber =
    typeof payload.referenceNumber === 'string' ? payload.referenceNumber.trim() : '';

  if (mode !== 'Cash' && mode !== 'UPI') throw new ValidationError('Refund mode must be Cash or UPI.');
  if (!Number.isInteger(amountPaise) || amountPaise <= 0) {
    throw new ValidationError('Refund amountPaise must be a positive integer.');
  }
  if (!reason) throw new ValidationError('Refund reason is required.');

  const bRes = await doc.send(new GetCommand({ TableName: tbl('TABLE_BILL'), Key: { id: billId } }));
  const bill = bRes.Item as Record<string, unknown> | undefined;
  if (!bill) throw new ValidationError('Bill not found.');
  requireSameClinic(caller, String(bill.clinicId));
  const branchId = requireAllowedBranch(caller, bill.branchId);

  const currentPaid = Number(bill.paidPaise ?? 0);
  const currentRefunded = Number(bill.refundedPaise ?? 0);
  const netCollected = currentPaid - currentRefunded;
  if (amountPaise > netCollected) {
    throw new ValidationError(
      `Refund (${amountPaise} paise) cannot exceed net paid amount (${netCollected} paise).`,
    );
  }

  const nextRefunded = currentRefunded + amountPaise;
  const nextStatus = nextRefunded >= currentPaid ? 'Refunded' : String(bill.status);
  const now = new Date().toISOString();

  const refund = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    branchId,
    billId,
    patientId: String(bill.patientId),
    type: 'Refund',
    mode,
    amountPaise,
    receiptNumber: `RFND-${Date.now().toString().slice(-8)}`,
    referenceNumber: referenceNumber || null,
    reason,
    recordedById: caller.userId,
    recordedAt: now,
    createdAt: now,
    updatedAt: now,
  };

  await doc.send(
    new TransactWriteCommand({
      TransactItems: [
        {
          Update: {
            TableName: tbl('TABLE_BILL'),
            Key: { id: billId },
            UpdateExpression: 'SET refundedPaise = :ref, #s = :st, updatedAt = :now',
            ConditionExpression:
              'paidPaise >= :ref AND (attribute_not_exists(refundedPaise) OR refundedPaise = :curRef)',
            ExpressionAttributeNames: { '#s': 'status' },
            ExpressionAttributeValues: {
              ':ref': nextRefunded,
              ':curRef': currentRefunded,
              ':st': nextStatus,
              ':now': now,
            },
          },
        },
        { Put: { TableName: tbl('TABLE_PAYMENT'), Item: refund } },
      ],
    }),
  );

  return {
    bill: { ...bill, refundedPaise: nextRefunded, status: nextStatus, updatedAt: now },
    payment: refund,
  };
}
