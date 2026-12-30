// File: amplify/functions/clinical-ops/dynamo_purchases.ts
// Purpose: Clinic-shared Supplier catalog and branch-scoped PurchaseEntry with atomic stock + AuditLog.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  TransactWriteCommand,
} from '@aws-sdk/lib-dynamodb';

import { buildAuditEntry } from './audit.ts';
import {
  callerAssignedBranches,
  effectiveBranchId,
  requireRole,
  requireSameClinic,
  resolveReadBranchIds,
  resolveWriteBranchId,
} from './authz.ts';
import {
  listClinicPurchaseReturnsOp,
  recordPurchaseReturnOp,
} from './dynamo_purchase_returns.ts';
import {
  validatePurchaseEntryInput,
  validateSupplierInput,
} from './purchase_validation.ts';
import {
  type CallerContext,
  ForbiddenError,
  type StockBatchRecord,
  ValidationError,
} from './types.ts';
import { formatIstDate } from './validation.ts';

/** Minimal DynamoDB document client interface supporting both AWS SDK and concurrent test mocks. */
export interface PurchaseDocClient {
  send(command: unknown): Promise<{
    Item?: Record<string, unknown>;
    Items?: Array<Record<string, unknown>>;
  }>;
}

const defaultDoc: PurchaseDocClient = DynamoDBDocumentClient.from(new DynamoDBClient({}));

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function parseJsonObject(raw: unknown): Record<string, unknown> {
  if (typeof raw === 'string') return JSON.parse(raw) as Record<string, unknown>;
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) return raw as Record<string, unknown>;
  return {};
}

function parseItems(raw: unknown): Array<Record<string, unknown>> {
  if (typeof raw === 'string') return JSON.parse(raw) as Array<Record<string, unknown>>;
  if (Array.isArray(raw)) return raw as Array<Record<string, unknown>>;
  return [];
}

/** Handles clinic-shared Suppliers and branch-scoped PurchaseEntry / PurchaseReturn operations. */
export async function handlePurchaseOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  docClient: PurchaseDocClient = defaultDoc,
): Promise<unknown> {
  switch (field) {
    case 'listClinicSuppliers':
      return listClinicSuppliers(docClient, caller);
    case 'createOrUpdateSupplier':
      return createOrUpdateSupplier(docClient, caller, parseJsonObject(args.payloadJson));
    case 'recordPurchaseEntry':
      return recordPurchaseEntry(docClient, caller, parseJsonObject(args.payloadJson));
    case 'listClinicPurchases':
      return listClinicPurchases(docClient, caller, args.supplierId, args.branchId);
    case 'recordPurchaseReturn':
      return recordPurchaseReturnOp(docClient, caller, parseJsonObject(args.payloadJson));
    case 'listClinicPurchaseReturns':
      return listClinicPurchaseReturnsOp(docClient, caller, args.supplierId, args.branchId);
    default:
      throw new ForbiddenError(`Unsupported purchase operation: ${String(field)}`);
  }
}

async function listClinicSuppliers(
  doc: PurchaseDocClient,
  caller: CallerContext,
): Promise<Array<Record<string, unknown>>> {
  requireRole(caller, ['Pharmacist', 'Doctor'], 'list suppliers');
  if (callerAssignedBranches(caller).length === 0) {
    throw new ForbiddenError('No active branch assigned to this staff account.');
  }
  // Why: Suppliers are clinic-level shared across branches.
  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_SUPPLIER'),
      FilterExpression: 'clinicId = :c',
      ExpressionAttributeValues: { ':c': caller.clinicId },
    }),
  );
  return (res.Items ?? []).sort((a, b) => String(a.name ?? '').localeCompare(String(b.name ?? '')));
}

async function createOrUpdateSupplier(
  doc: PurchaseDocClient,
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Pharmacist'], 'manage suppliers');
  if (callerAssignedBranches(caller).length === 0) {
    throw new ForbiddenError('No active branch assigned to this staff account.');
  }
  const input = validateSupplierInput(payload);
  const now = new Date().toISOString();

  let existing: Record<string, unknown> | undefined;
  if (input.supplierId) {
    const getRes = await doc.send(
      new GetCommand({ TableName: tbl('TABLE_SUPPLIER'), Key: { id: input.supplierId } }),
    );
    existing = getRes.Item;
    if (!existing) throw new ValidationError('Supplier not found.');
    requireSameClinic(caller, String(existing.clinicId));
  }

  const allRes = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_SUPPLIER'),
      FilterExpression: 'clinicId = :c',
      ExpressionAttributeValues: { ':c': caller.clinicId },
    }),
  );
  const dup = (allRes.Items ?? []).find(
    (s) =>
      s.id !== input.supplierId &&
      String(s.name ?? '').trim().toLowerCase() === input.name.toLowerCase(),
  );
  if (dup) throw new ValidationError(`Supplier "${input.name}" already exists in this clinic.`);

  const id = input.supplierId ?? randomUUID();
  const item: Record<string, unknown> = {
    id,
    clinicId: caller.clinicId,
    name: input.name,
    contactPerson: input.contactPerson ?? null,
    phone: input.phone ?? null,
    email: input.email ?? null,
    gstin: input.gstin ?? null,
    drugLicenseNo: input.drugLicenseNo ?? null,
    address: input.address ?? null,
    isActive: input.isActive,
    createdAt: existing?.createdAt ?? now,
    updatedAt: now,
  };
  await doc.send(new PutCommand({ TableName: tbl('TABLE_SUPPLIER'), Item: item }));
  return item;
}

async function recordPurchaseEntry(
  doc: PurchaseDocClient,
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Pharmacist'], 'record purchase entry');
  const branchId = resolveWriteBranchId(caller, payload.branchId);
  const todayIst = formatIstDate();
  const input = validatePurchaseEntryInput(payload, todayIst);
  const now = new Date().toISOString();

  const supRes = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_SUPPLIER'), Key: { id: input.supplierId } }),
  );
  const supplier = supRes.Item;
  if (!supplier) throw new ValidationError('Supplier not found.');
  requireSameClinic(caller, String(supplier.clinicId));
  if (supplier.isActive === false) {
    throw new ValidationError('Cannot record purchase entry for an inactive supplier.');
  }
  const supplierName = String(supplier.name ?? '');

  const [invRes, batchesRes] = await Promise.all([
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_PURCHASE_ENTRY'),
        FilterExpression: 'clinicId = :c AND supplierId = :s',
        ExpressionAttributeValues: { ':c': caller.clinicId, ':s': input.supplierId },
      }),
    ),
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_STOCK_BATCH'),
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      }),
    ),
  ]);

  const dupInvoice = (invRes.Items ?? []).some(
    (p) =>
      effectiveBranchId(p.branchId, caller.clinicId) === branchId &&
      String(p.invoiceNumber ?? '').trim().toUpperCase() === input.invoiceNumber.toUpperCase(),
  );
  if (dupInvoice) {
    throw new ValidationError(`Invoice ${input.invoiceNumber} already recorded for ${supplierName}.`);
  }

  // Why: Stock batches are strictly per-branch; matching only batches inside [branchId].
  const batchByKey = new Map<string, StockBatchRecord>();
  for (const b of (batchesRes.Items ?? []) as unknown as StockBatchRecord[]) {
    if (effectiveBranchId(b.branchId, caller.clinicId) !== branchId) continue;
    batchByKey.set(`${b.medicineId}::${String(b.batchNumber).trim().toUpperCase()}`, b);
  }

  const txItems: Array<Record<string, unknown>> = [];
  const resolvedBatch = new Map<string, { id: string; action: 'Created' | 'Added' }>();
  for (const grp of input.batchGroups) {
    const existing = batchByKey.get(grp.key);
    if (existing) {
      if (existing.expiryDate !== grp.expiryDate) {
        throw new ValidationError(
          `Existing batch ${existing.batchNumber} has expiry ${existing.expiryDate}; use a new batch number for expiry ${grp.expiryDate}.`,
        );
      }
      resolvedBatch.set(grp.key, { id: existing.id, action: 'Added' });
      txItems.push({
        Update: {
          TableName: tbl('TABLE_STOCK_BATCH'),
          Key: { id: existing.id },
          UpdateExpression:
            'SET quantityOnHand = quantityOnHand + :added, purchasePricePaise = :cost, mrpPaise = :mrp, lowStockThreshold = :thresh, supplierId = :sid, supplierName = :sname, updatedAt = :now',
          ConditionExpression: 'clinicId = :c AND quantityOnHand = :expectedQty',
          ExpressionAttributeValues: {
            ':added': grp.totalUnitsAdded,
            ':cost': grp.purchasePricePaise,
            ':mrp': grp.mrpPaise,
            ':thresh': grp.lowStockThreshold,
            ':sid': input.supplierId,
            ':sname': supplierName,
            ':now': now,
            ':c': caller.clinicId,
            ':expectedQty': Number(existing.quantityOnHand),
          },
        },
      });
    } else {
      const batchId = randomUUID();
      resolvedBatch.set(grp.key, { id: batchId, action: 'Created' });
      txItems.push({
        Put: {
          TableName: tbl('TABLE_STOCK_BATCH'),
          Item: {
            id: batchId,
            clinicId: caller.clinicId,
            branchId,
            medicineId: grp.medicineId,
            batchNumber: grp.batchNumber,
            expiryDate: grp.expiryDate,
            quantityOnHand: grp.totalUnitsAdded,
            lowStockThreshold: grp.lowStockThreshold,
            mrpPaise: grp.mrpPaise,
            purchasePricePaise: grp.purchasePricePaise,
            supplierId: input.supplierId,
            supplierName,
            createdAt: now,
            updatedAt: now,
          },
          ConditionExpression: 'attribute_not_exists(id)',
        },
      });
    }
  }

  const storedLines = input.lines.map((l) => {
    const target = resolvedBatch.get(`${l.medicineId}::${l.batchNumber.trim().toUpperCase()}`)!;
    return { ...l, stockBatchId: target.id, batchAction: target.action };
  });

  const entryId = randomUUID();
  const entryItem: Record<string, unknown> = {
    id: entryId,
    clinicId: caller.clinicId,
    branchId,
    supplierId: input.supplierId,
    supplierName,
    invoiceNumber: input.invoiceNumber,
    invoiceDate: input.invoiceDate,
    itemsJson: JSON.stringify(storedLines),
    subtotalPaise: input.subtotalPaise,
    gstPaise: input.gstPaise,
    totalPaise: input.totalPaise,
    notes: input.notes ?? null,
    recordedById: caller.userId,
    recordedAt: now,
    createdAt: now,
    updatedAt: now,
  };
  txItems.push({
    Put: {
      TableName: tbl('TABLE_PURCHASE_ENTRY'),
      Item: entryItem,
      ConditionExpression: 'attribute_not_exists(id)',
    },
  });

  const totalUnits = input.batchGroups.reduce((s, g) => s + g.totalUnitsAdded, 0);
  txItems.push({
    Put: {
      TableName: tbl('TABLE_AUDIT_LOG'),
      Item: buildAuditEntry({
        id: randomUUID(),
        caller,
        branchId,
        action: 'recordPurchaseEntry',
        resourceType: 'PurchaseEntry',
        resourceId: entryId,
        outcome: 'Allowed',
        summary: `Purchase ${input.invoiceNumber}: +${totalUnits} units across ${input.batchGroups.length} batch(es)`,
        timestamp: now,
      }),
      ConditionExpression: 'attribute_not_exists(id)',
    },
  });

  try {
    await doc.send(new TransactWriteCommand({ TransactItems: txItems }));
  } catch (err) {
    if ((err as { name?: string })?.name === 'TransactionCanceledException') {
      throw new ValidationError('Concurrent stock update blocked this purchase; please refresh and retry.');
    }
    throw err;
  }
  return { ...entryItem, items: storedLines };
}

async function listClinicPurchases(
  doc: PurchaseDocClient,
  caller: CallerContext,
  rawSupplierId: unknown,
  rawBranchId: unknown,
): Promise<Array<Record<string, unknown>>> {
  requireRole(caller, ['Pharmacist', 'Doctor'], 'list purchases');
  const branchIds = new Set(resolveReadBranchIds(caller, rawBranchId));
  const supplierId = typeof rawSupplierId === 'string' ? rawSupplierId.trim() : '';
  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_PURCHASE_ENTRY'),
      FilterExpression: supplierId ? 'clinicId = :c AND supplierId = :s' : 'clinicId = :c',
      ExpressionAttributeValues: supplierId
        ? { ':c': caller.clinicId, ':s': supplierId }
        : { ':c': caller.clinicId },
    }),
  );
  return (res.Items ?? [])
    .filter((p) => branchIds.has(effectiveBranchId(p.branchId, caller.clinicId)))
    .map((p) => ({ ...p, items: parseItems(p.itemsJson) }))
    .sort((a, b) =>
      String((b as Record<string, unknown>).recordedAt ?? '').localeCompare(
        String((a as Record<string, unknown>).recordedAt ?? ''),
      ),
    );
}
