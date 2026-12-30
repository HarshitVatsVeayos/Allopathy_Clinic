// File: amplify/tests/purchase_security.test.ts
// Purpose: Unit, RBAC, transaction atomicity, batch add/create, return, concurrency, and AuditLog tests for pharmacy procurement.

import assert from 'node:assert/strict';
import test from 'node:test';

import {
  handlePurchaseOperation,
  type PurchaseDocClient,
} from '../functions/clinical-ops/dynamo_purchases.ts';
import {
  type CallerContext,
  ForbiddenError,
  ValidationError,
} from '../functions/clinical-ops/types.ts';

/** Simulates DynamoDB Get/Put/Scan/TransactWrite with true async interleaving and atomic rollback. */
class ConcurrentPurchaseMockDynamo implements PurchaseDocClient {
  readonly tables: Record<string, Map<string, Record<string, unknown>>> = {
    TABLE_SUPPLIER: new Map(),
    TABLE_STOCK_BATCH: new Map(),
    TABLE_PURCHASE_ENTRY: new Map(),
    TABLE_PURCHASE_RETURN: new Map(),
    TABLE_AUDIT_LOG: new Map(),
  };

  constructor() {
    for (const key of Object.keys(this.tables)) {
      process.env[key] = key;
    }
  }

  private tbl(cmd: { input?: Record<string, unknown> }): string {
    return String(cmd.input?.TableName ?? '');
  }

  async send(command: unknown): Promise<{
    Item?: Record<string, unknown>;
    Items?: Array<Record<string, unknown>>;
  }> {
    const cmd = command as { constructor: { name: string }; input: Record<string, unknown> };
    const name = cmd.constructor.name;

    if (name === 'GetCommand') {
      await Promise.resolve();
      const map = this.tables[this.tbl(cmd)];
      const id = String((cmd.input.Key as Record<string, unknown>).id);
      const item = map.get(id);
      return { Item: item ? structuredClone(item) : undefined };
    }

    if (name === 'PutCommand') {
      const map = this.tables[this.tbl(cmd)];
      const item = structuredClone(cmd.input.Item as Record<string, unknown>);
      map.set(String(item.id), item);
      return {};
    }

    if (name === 'ScanCommand') {
      const map = this.tables[this.tbl(cmd)];
      const vals = (cmd.input.ExpressionAttributeValues ?? {}) as Record<string, unknown>;
      const items = [...map.values()].filter((row) => {
        if (vals[':c'] && row.clinicId !== vals[':c']) return false;
        if (vals[':s'] && row.supplierId !== vals[':s']) return false;
        return true;
      });
      return { Items: items.map((x) => structuredClone(x)) };
    }

    if (name === 'TransactWriteCommand') {
      const txItems = cmd.input.TransactItems as Array<{
        Put?: { TableName: string; Item: Record<string, unknown>; ConditionExpression?: string };
        Update?: {
          TableName: string;
          Key: Record<string, unknown>;
          UpdateExpression: string;
          ConditionExpression?: string;
          ExpressionAttributeValues: Record<string, unknown>;
        };
      }>;

      // Stage mutations & verify every condition atomically before applying any write.
      const stagedPuts: Array<{ tbl: string; id: string; item: Record<string, unknown> }> = [];
      const stagedUpdates: Array<{ tbl: string; id: string; item: Record<string, unknown> }> = [];

      for (const tx of txItems) {
        if (tx.Put) {
          const id = String(tx.Put.Item.id);
          if (tx.Put.ConditionExpression === 'attribute_not_exists(id)' && this.tables[tx.Put.TableName].has(id)) {
            const err = new Error('Transaction cancelled: duplicate id');
            err.name = 'TransactionCanceledException';
            throw err;
          }
          stagedPuts.push({ tbl: tx.Put.TableName, id, item: structuredClone(tx.Put.Item) });
        } else if (tx.Update && tx.Update.TableName === 'TABLE_STOCK_BATCH') {
          const id = String(tx.Update.Key.id);
          const batch = structuredClone(this.tables.TABLE_STOCK_BATCH.get(id));
          const vals = tx.Update.ExpressionAttributeValues;
          if (!batch || batch.clinicId !== vals[':c']) {
            const err = new Error('Transaction cancelled: clinic check failed');
            err.name = 'TransactionCanceledException';
            throw err;
          }
          if (vals[':expectedQty'] !== undefined) {
            if (Number(batch.quantityOnHand) !== Number(vals[':expectedQty'])) {
              const err = new Error('Transaction cancelled: optimistic lock mismatch');
              err.name = 'TransactionCanceledException';
              throw err;
            }
            batch.quantityOnHand = Number(batch.quantityOnHand) + Number(vals[':added']);
            batch.purchasePricePaise = Number(vals[':cost']);
            batch.mrpPaise = Number(vals[':mrp']);
            batch.lowStockThreshold = Number(vals[':thresh']);
            batch.supplierId = vals[':sid'];
            batch.supplierName = vals[':sname'];
            batch.updatedAt = vals[':now'];
          } else if (vals[':retQty'] !== undefined) {
            const retQty = Number(vals[':retQty']);
            if (Number(batch.quantityOnHand) < retQty) {
              const err = new Error('Transaction cancelled: insufficient stock for return');
              err.name = 'TransactionCanceledException';
              throw err;
            }
            batch.quantityOnHand = Number(batch.quantityOnHand) - retQty;
            batch.updatedAt = vals[':now'];
          }
          stagedUpdates.push({ tbl: 'TABLE_STOCK_BATCH', id, item: batch });
        }
      }

      for (const u of stagedUpdates) this.tables[u.tbl].set(u.id, u.item);
      for (const p of stagedPuts) this.tables[p.tbl].set(p.id, p.item);
      return {};
    }

    throw new Error(`Unsupported command: ${name}`);
  }
}

function makeCallers() {
  return {
    pharmA: { userId: 'pharm-a', clinicId: 'clinic-a', role: 'Pharmacist' } as CallerContext,
    docA: { userId: 'doc-a', clinicId: 'clinic-a', role: 'Doctor' } as CallerContext,
    adminA: { userId: 'adm-a', clinicId: 'clinic-a', role: 'Admin' } as CallerContext,
    nurseA: { userId: 'nur-a', clinicId: 'clinic-a', role: 'Nurse' } as CallerContext,
    recA: { userId: 'rec-a', clinicId: 'clinic-a', role: 'Receptionist' } as CallerContext,
    pharmB: { userId: 'pharm-b', clinicId: 'clinic-b', role: 'Pharmacist' } as CallerContext,
  };
}

test('Suppliers & Purchases RBAC: Pharmacist mutates, Doctor read-only, Admin/Nurse/Receptionist/ClinicB blocked', async () => {
  const doc = new ConcurrentPurchaseMockDynamo();
  const { pharmA, docA, adminA, nurseA, recA, pharmB } = makeCallers();

  // Only Pharmacist can create suppliers
  for (const denied of [docA, adminA, nurseA, recA]) {
    await assert.rejects(
      () => handlePurchaseOperation(denied, 'createOrUpdateSupplier', { payloadJson: JSON.stringify({ name: 'Acme Pharma TEST' }) }, doc),
      ForbiddenError,
    );
  }
  const supA = (await handlePurchaseOperation(
    pharmA,
    'createOrUpdateSupplier',
    { payloadJson: JSON.stringify({ name: 'Veayos Test Distributors', gstin: '27AABCV1234F1Z5', phone: '9000000900' }) },
    doc,
  )) as Record<string, unknown>;
  assert.ok(supA.id);

  // Doctor may read lists, but Admin/Nurse/Receptionist cannot
  const docList = (await handlePurchaseOperation(docA, 'listClinicSuppliers', {}, doc)) as unknown[];
  assert.equal(docList.length, 1);
  for (const denied of [adminA, nurseA, recA]) {
    await assert.rejects(() => handlePurchaseOperation(denied, 'listClinicSuppliers', {}, doc), ForbiddenError);
    await assert.rejects(() => handlePurchaseOperation(denied, 'listClinicPurchases', {}, doc), ForbiddenError);
    await assert.rejects(() => handlePurchaseOperation(denied, 'listClinicPurchaseReturns', {}, doc), ForbiddenError);
  }

  // Clinic B Pharmacist cannot record a purchase against Clinic A supplier
  await assert.rejects(
    () =>
      handlePurchaseOperation(
        pharmB,
        'recordPurchaseEntry',
        {
          payloadJson: JSON.stringify({
            supplierId: supA.id,
            invoiceNumber: 'INV-CROSS',
            invoiceDate: '2026-12-30',
            items: [{ medicineId: 'med-para', batchNumber: 'B1', expiryDate: '2028-12-31', quantityPurchased: 10, purchasePricePaise: 200, mrpPaise: 500 }],
          }),
        },
        doc,
      ),
    ForbiddenError,
  );
});

test('Purchase creates batch then adds to same batch with expiry/cost, prevents expired/duplicate invoice, and logs atomically', async () => {
  const doc = new ConcurrentPurchaseMockDynamo();
  const { pharmA, docA } = makeCallers();
  const sup = (await handlePurchaseOperation(
    pharmA,
    'createOrUpdateSupplier',
    { payloadJson: JSON.stringify({ name: 'Apex Med Supply TEST' }) },
    doc,
  )) as Record<string, unknown>;

  // Expired batch purchase rejected cleanly without side effects
  await assert.rejects(
    () =>
      handlePurchaseOperation(
        pharmA,
        'recordPurchaseEntry',
        {
          payloadJson: JSON.stringify({
            supplierId: sup.id,
            invoiceNumber: 'INV-EXP',
            invoiceDate: '2026-12-30',
            items: [{ medicineId: 'med-1', batchNumber: 'E1', expiryDate: '2020-01-01', quantityPurchased: 5, purchasePricePaise: 100, mrpPaise: 200 }],
          }),
        },
        doc,
      ),
    ValidationError,
  );
  assert.equal(doc.tables.TABLE_AUDIT_LOG.size, 0);

  // First purchase creates new batch with 10 + 2 free = 12 units
  const pe1 = (await handlePurchaseOperation(
    pharmA,
    'recordPurchaseEntry',
    {
      payloadJson: JSON.stringify({
        supplierId: sup.id,
        invoiceNumber: 'INV-001',
        invoiceDate: '2026-12-30',
        items: [
          {
            medicineId: 'med-amox',
            medicineName: 'TestAmox 500',
            batchNumber: 'AMX-26A',
            expiryDate: '2028-12-31',
            quantityPurchased: 10,
            freeQuantity: 2,
            purchasePricePaise: 400,
            mrpPaise: 650,
            gstPct: 12,
          },
        ],
      }),
    },
    doc,
  )) as Record<string, unknown>;

  assert.equal(pe1.subtotalPaise, 4000);
  assert.equal(pe1.gstPaise, 480);
  assert.equal(pe1.totalPaise, 4480);
  assert.equal(doc.tables.TABLE_STOCK_BATCH.size, 1);
  const createdBatch = [...doc.tables.TABLE_STOCK_BATCH.values()][0];
  assert.equal(createdBatch.quantityOnHand, 12);
  assert.equal(createdBatch.purchasePricePaise, 400);
  assert.equal(createdBatch.supplierId, sup.id);
  assert.equal(doc.tables.TABLE_AUDIT_LOG.size, 1);

  // Second purchase for SAME medicineId + batchNumber + expiry ADDS to existing batch in one tx
  const pe2 = (await handlePurchaseOperation(
    pharmA,
    'recordPurchaseEntry',
    {
      payloadJson: JSON.stringify({
        supplierId: sup.id,
        invoiceNumber: 'INV-002',
        invoiceDate: '2026-12-30',
        items: [
          {
            medicineId: 'med-amox',
            medicineName: 'TestAmox 500',
            batchNumber: 'amx-26a',
            expiryDate: '2028-12-31',
            quantityPurchased: 8,
            freeQuantity: 0,
            purchasePricePaise: 420,
            mrpPaise: 700,
            gstPct: 12,
          },
        ],
      }),
    },
    doc,
  )) as Record<string, unknown>;

  assert.equal(doc.tables.TABLE_STOCK_BATCH.size, 1);
  const updatedBatch = doc.tables.TABLE_STOCK_BATCH.get(String(createdBatch.id))!;
  assert.equal(updatedBatch.quantityOnHand, 20);
  assert.equal(updatedBatch.purchasePricePaise, 420);
  assert.equal(updatedBatch.mrpPaise, 700);
  assert.equal((pe2.items as Array<Record<string, unknown>>)[0].batchAction, 'Added');
  assert.equal(doc.tables.TABLE_AUDIT_LOG.size, 2);

  // Conflicting expiry on existing batch number rejected
  await assert.rejects(
    () =>
      handlePurchaseOperation(
        pharmA,
        'recordPurchaseEntry',
        {
          payloadJson: JSON.stringify({
            supplierId: sup.id,
            invoiceNumber: 'INV-003',
            invoiceDate: '2026-12-30',
            items: [{ medicineId: 'med-amox', batchNumber: 'AMX-26A', expiryDate: '2029-06-30', quantityPurchased: 5, purchasePricePaise: 420, mrpPaise: 700 }],
          }),
        },
        doc,
      ),
    ValidationError,
  );

  // Duplicate invoice number rejected
  await assert.rejects(
    () =>
      handlePurchaseOperation(
        pharmA,
        'recordPurchaseEntry',
        {
          payloadJson: JSON.stringify({
            supplierId: sup.id,
            invoiceNumber: 'INV-001',
            invoiceDate: '2026-12-30',
            items: [{ medicineId: 'med-amox', batchNumber: 'NEW-99', expiryDate: '2028-12-31', quantityPurchased: 5, purchasePricePaise: 420, mrpPaise: 700 }],
          }),
        },
        doc,
      ),
    ValidationError,
  );

  // Doctor blocked from purchase returns
  await assert.rejects(
    () =>
      handlePurchaseOperation(
        docA,
        'recordPurchaseReturn',
        { payloadJson: JSON.stringify({ supplierId: sup.id, returnDate: '2026-12-30', reason: 'Damaged', items: [{ stockBatchId: createdBatch.id, quantityReturned: 2 }] }) },
        doc,
      ),
    ForbiddenError,
  );
});

test('Concurrency: simultaneous purchase returns on same batch never drop below zero and write single AuditLog', async () => {
  const doc = new ConcurrentPurchaseMockDynamo();
  const { pharmA } = makeCallers();
  const supA = (await handlePurchaseOperation(
    pharmA,
    'createOrUpdateSupplier',
    { payloadJson: JSON.stringify({ name: 'Supplier Alpha TEST' }) },
    doc,
  )) as Record<string, unknown>;
  const supB = (await handlePurchaseOperation(
    pharmA,
    'createOrUpdateSupplier',
    { payloadJson: JSON.stringify({ name: 'Supplier Beta TEST' }) },
    doc,
  )) as Record<string, unknown>;

  await handlePurchaseOperation(
    pharmA,
    'recordPurchaseEntry',
    {
      payloadJson: JSON.stringify({
        supplierId: supA.id,
        invoiceNumber: 'INV-RET-1',
        invoiceDate: '2026-12-30',
        items: [{ medicineId: 'med-1', batchNumber: 'RET-B1', expiryDate: '2028-12-31', quantityPurchased: 5, purchasePricePaise: 300, mrpPaise: 500 }],
      }),
    },
    doc,
  );
  const batch = [...doc.tables.TABLE_STOCK_BATCH.values()][0];

  // Cross-supplier return blocked
  await assert.rejects(
    () =>
      handlePurchaseOperation(
        pharmA,
        'recordPurchaseReturn',
        {
          payloadJson: JSON.stringify({
            supplierId: supB.id,
            returnDate: '2026-12-30',
            reason: 'Wrong supplier test',
            items: [{ stockBatchId: batch.id, quantityReturned: 1 }],
          }),
        },
        doc,
      ),
    ValidationError,
  );

  // Two simultaneous returns of 4 units against 5 available: only ONE can succeed
  const res = await Promise.allSettled([
    handlePurchaseOperation(
      pharmA,
      'recordPurchaseReturn',
      { payloadJson: JSON.stringify({ supplierId: supA.id, returnDate: '2026-12-30', reason: 'Damaged box 1', items: [{ stockBatchId: batch.id, quantityReturned: 4, gstPct: 10 }] }) },
      doc,
    ),
    handlePurchaseOperation(
      pharmA,
      'recordPurchaseReturn',
      { payloadJson: JSON.stringify({ supplierId: supA.id, returnDate: '2026-12-30', reason: 'Damaged box 2', items: [{ stockBatchId: batch.id, quantityReturned: 4, gstPct: 10 }] }) },
      doc,
    ),
  ]);

  assert.equal(res.filter((r) => r.status === 'fulfilled').length, 1);
  assert.equal(res.filter((r) => r.status === 'rejected').length, 1);
  assert.equal(doc.tables.TABLE_STOCK_BATCH.get(String(batch.id))?.quantityOnHand, 1);
  assert.equal(doc.tables.TABLE_PURCHASE_RETURN.size, 1);
  // 1 audit from purchase entry + 1 audit from the single committed return
  assert.equal(doc.tables.TABLE_AUDIT_LOG.size, 2);
});
