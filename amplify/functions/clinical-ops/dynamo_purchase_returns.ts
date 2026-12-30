// File: amplify/functions/clinical-ops/dynamo_purchase_returns.ts
// Purpose: Server-enforced atomic PurchaseReturn handlers decreasing StockBatch quantities with AuditLog.

import { randomUUID } from 'node:crypto';
import {
  GetCommand,
  ScanCommand,
  TransactWriteCommand,
} from '@aws-sdk/lib-dynamodb';

import { buildAuditEntry } from './audit.ts';
import { requireRole, requireSameClinic } from './authz.ts';
import type { PurchaseDocClient } from './dynamo_purchases.ts';
import { validatePurchaseReturnInput } from './purchase_validation.ts';
import {
  type CallerContext,
  type StockBatchRecord,
  ValidationError,
} from './types.ts';
import { formatIstDate } from './validation.ts';

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function parseItems(raw: unknown): Array<Record<string, unknown>> {
  if (typeof raw === 'string') return JSON.parse(raw) as Array<Record<string, unknown>>;
  if (Array.isArray(raw)) return raw as Array<Record<string, unknown>>;
  return [];
}

/** Records a supplier purchase return, decreasing batches and writing AuditLog in one transaction. */
export async function recordPurchaseReturnOp(
  doc: PurchaseDocClient,
  caller: CallerContext,
  payload: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Pharmacist'], 'record purchase return');
  const todayIst = formatIstDate();
  const input = validatePurchaseReturnInput(payload, todayIst);
  const now = new Date().toISOString();

  const supRes = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_SUPPLIER'), Key: { id: input.supplierId } }),
  );
  const supplier = supRes.Item;
  if (!supplier) throw new ValidationError('Supplier not found.');
  requireSameClinic(caller, String(supplier.clinicId));
  const supplierName = String(supplier.name ?? '');

  if (input.purchaseEntryId) {
    const peRes = await doc.send(
      new GetCommand({ TableName: tbl('TABLE_PURCHASE_ENTRY'), Key: { id: input.purchaseEntryId } }),
    );
    if (!peRes.Item) throw new ValidationError('Referenced purchase entry not found.');
    requireSameClinic(caller, String(peRes.Item.clinicId));
    if (String(peRes.Item.supplierId) !== input.supplierId) {
      throw new ValidationError('Referenced purchase entry belongs to a different supplier.');
    }
  }

  const perBatchQty = new Map<string, number>();
  for (const line of input.lines) {
    perBatchQty.set(
      line.stockBatchId,
      (perBatchQty.get(line.stockBatchId) ?? 0) + line.quantityReturned,
    );
  }

  const batchesById = new Map<string, StockBatchRecord>();
  await Promise.all(
    [...perBatchQty.keys()].map(async (batchId) => {
      const res = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_STOCK_BATCH'), Key: { id: batchId } }),
      );
      const batch = res.Item as unknown as StockBatchRecord | undefined;
      if (!batch) throw new ValidationError(`Stock batch ${batchId} not found.`);
      requireSameClinic(caller, batch.clinicId);
      // Why: Prevent returning Supplier A stock batch against Supplier B return invoice.
      if (batch.supplierId && batch.supplierId !== input.supplierId) {
        throw new ValidationError(
          `Batch ${batch.batchNumber} belongs to another supplier and cannot be returned here.`,
        );
      }
      const retQty = perBatchQty.get(batchId) ?? 0;
      if (retQty > Number(batch.quantityOnHand)) {
        throw new ValidationError(
          `Cannot return ${retQty} units from batch ${batch.batchNumber}; only ${batch.quantityOnHand} on hand.`,
        );
      }
      batchesById.set(batchId, batch);
    }),
  );

  let totalCreditPaise = 0;
  const storedLines = input.lines.map((line) => {
    const batch = batchesById.get(line.stockBatchId)!;
    const unitCostPaise = line.unitCostPaise ?? Number(batch.purchasePricePaise ?? 0);
    const lineSub = line.quantityReturned * unitCostPaise;
    const lineTotalPaise = lineSub + Math.round((lineSub * line.gstPct) / 100);
    totalCreditPaise += lineTotalPaise;
    return {
      stockBatchId: batch.id,
      medicineId: batch.medicineId,
      batchNumber: batch.batchNumber,
      quantityReturned: line.quantityReturned,
      unitCostPaise,
      gstPct: line.gstPct,
      lineTotalPaise,
    };
  });

  const txItems: Array<Record<string, unknown>> = [];
  for (const [batchId, retQty] of perBatchQty.entries()) {
    txItems.push({
      Update: {
        TableName: tbl('TABLE_STOCK_BATCH'),
        Key: { id: batchId },
        UpdateExpression: 'SET quantityOnHand = quantityOnHand - :retQty, updatedAt = :now',
        ConditionExpression: 'clinicId = :c AND quantityOnHand >= :retQty',
        ExpressionAttributeValues: {
          ':retQty': retQty,
          ':now': now,
          ':c': caller.clinicId,
        },
      },
    });
  }

  const returnId = randomUUID();
  const returnNumber = `PRET-${Date.now().toString().slice(-8)}`;
  const returnItem: Record<string, unknown> = {
    id: returnId,
    clinicId: caller.clinicId,
    supplierId: input.supplierId,
    supplierName,
    purchaseEntryId: input.purchaseEntryId ?? null,
    returnNumber,
    returnDate: input.returnDate,
    reason: input.reason,
    itemsJson: JSON.stringify(storedLines),
    totalCreditPaise,
    recordedById: caller.userId,
    recordedAt: now,
    createdAt: now,
    updatedAt: now,
  };
  txItems.push({
    Put: {
      TableName: tbl('TABLE_PURCHASE_RETURN'),
      Item: returnItem,
      ConditionExpression: 'attribute_not_exists(id)',
    },
  });

  const totalReturned = [...perBatchQty.values()].reduce((a, b) => a + b, 0);
  // Why: Stock reduction, return ledger, and AuditLog commit or abort in one atomic transaction.
  txItems.push({
    Put: {
      TableName: tbl('TABLE_AUDIT_LOG'),
      Item: buildAuditEntry({
        id: randomUUID(),
        caller,
        action: 'recordPurchaseReturn',
        resourceType: 'PurchaseReturn',
        resourceId: returnId,
        outcome: 'Allowed',
        summary: `Purchase return ${returnNumber}: -${totalReturned} units`,
        timestamp: now,
      }),
      ConditionExpression: 'attribute_not_exists(id)',
    },
  });

  try {
    await doc.send(new TransactWriteCommand({ TransactItems: txItems }));
  } catch (err) {
    if ((err as { name?: string })?.name === 'TransactionCanceledException') {
      throw new ValidationError('Insufficient stock in batch for purchase return; please refresh and retry.');
    }
    throw err;
  }

  return { ...returnItem, items: storedLines };
}

/** Lists clinic purchase returns (Pharmacist and Doctor only). */
export async function listClinicPurchaseReturnsOp(
  doc: PurchaseDocClient,
  caller: CallerContext,
  rawSupplierId: unknown,
): Promise<Array<Record<string, unknown>>> {
  requireRole(caller, ['Pharmacist', 'Doctor'], 'list purchase returns');
  const supplierId = typeof rawSupplierId === 'string' ? rawSupplierId.trim() : '';
  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_PURCHASE_RETURN'),
      FilterExpression: supplierId ? 'clinicId = :c AND supplierId = :s' : 'clinicId = :c',
      ExpressionAttributeValues: supplierId
        ? { ':c': caller.clinicId, ':s': supplierId }
        : { ':c': caller.clinicId },
    }),
  );
  return (res.Items ?? [])
    .map((r) => ({ ...r, items: parseItems(r.itemsJson) }))
    .sort((a, b) =>
      String((b as Record<string, unknown>).recordedAt ?? '').localeCompare(
        String((a as Record<string, unknown>).recordedAt ?? ''),
      ),
    );
}
