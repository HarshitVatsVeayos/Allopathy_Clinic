// File: amplify/tests/pharmacy_security.test.ts
// Purpose: Unit, RBAC, expiry/negative-stock, partial dispense, and concurrent same-batch tests.

import assert from 'node:assert/strict';
import test from 'node:test';

import {
  handlePharmacyOperation,
  type PharmacyDocClient,
} from '../functions/clinical-ops/dynamo_pharmacy.ts';
import { ClinicalOpsService } from '../functions/clinical-ops/service.ts';
import {
  type CallerContext,
  ForbiddenError,
  ValidationError,
} from '../functions/clinical-ops/types.ts';
import { SEED_CALLERS, SEED_PLATFORM_ADMIN, seedFakeClinics } from '../seed/seed_clinics.ts';

/** Simulates DynamoDB Get/TransactWrite with true async interleaving and ConditionExpression enforcement. */
class ConcurrentMockDynamo implements PharmacyDocClient {
  readonly tables: Record<string, Map<string, Record<string, unknown>>> = {
    TABLE_STOCK_BATCH: new Map(),
    TABLE_PRESCRIPTION: new Map(),
    TABLE_DISPENSE: new Map(),
    TABLE_MEDICINE: new Map(),
    TABLE_PATIENT: new Map(),
    TABLE_ALLERGY: new Map(),
  };

  constructor() {
    process.env.TABLE_STOCK_BATCH = 'TABLE_STOCK_BATCH';
    process.env.TABLE_PRESCRIPTION = 'TABLE_PRESCRIPTION';
    process.env.TABLE_DISPENSE = 'TABLE_DISPENSE';
    process.env.TABLE_MEDICINE = 'TABLE_MEDICINE';
    process.env.TABLE_PATIENT = 'TABLE_PATIENT';
    process.env.TABLE_ALLERGY = 'TABLE_ALLERGY';
  }

  private getTableName(cmd: { input?: Record<string, unknown> }): string {
    return String(cmd.input?.TableName ?? '');
  }

  async send(command: unknown): Promise<{
    Item?: Record<string, unknown>;
    Items?: Array<Record<string, unknown>>;
  }> {
    const cmd = command as { constructor: { name: string }; input: Record<string, unknown> };
    const name = cmd.constructor.name;

    if (name === 'GetCommand') {
      // Yield a microtask so Promise.all callers interleave before Transaction commits.
      await Promise.resolve();
      const map = this.tables[this.getTableName(cmd)];
      const id = String((cmd.input.Key as Record<string, unknown>).id);
      const item = map.get(id);
      return { Item: item ? structuredClone(item) : undefined };
    }

    if (name === 'PutCommand') {
      const map = this.tables[this.getTableName(cmd)];
      const item = structuredClone(cmd.input.Item as Record<string, unknown>);
      map.set(String(item.id), item);
      return {};
    }

    if (name === 'ScanCommand') {
      const map = this.tables[this.getTableName(cmd)];
      return { Items: [...map.values()].map((x) => structuredClone(x)) };
    }

    if (name === 'TransactWriteCommand') {
      const txItems = cmd.input.TransactItems as Array<{
        Update?: {
          TableName: string;
          Key: Record<string, unknown>;
          ConditionExpression?: string;
          ExpressionAttributeValues: Record<string, unknown>;
        };
        Put?: { TableName: string; Item: Record<string, unknown> };
      }>;

      // Validate all conditions atomically before mutating state.
      const stagedBatches = new Map<string, Record<string, unknown>>();
      let stagedRx: { id: string; item: Record<string, unknown> } | null = null;
      let putDispense: Record<string, unknown> | null = null;

      for (const entry of txItems) {
        if (entry.Update && entry.Update.TableName === 'TABLE_STOCK_BATCH') {
          const id = String(entry.Update.Key.id);
          const batch = structuredClone(this.tables.TABLE_STOCK_BATCH.get(id));
          const vals = entry.Update.ExpressionAttributeValues;
          const qty = Number(vals[':qty']);
          const today = String(vals[':today']);
          if (
            !batch ||
            batch.clinicId !== vals[':c'] ||
            String(batch.expiryDate) < today ||
            Number(batch.quantityOnHand) < qty
          ) {
            const err = new Error('Transaction cancelled: stock condition failed');
            err.name = 'TransactionCanceledException';
            throw err;
          }
          batch.quantityOnHand = Number(batch.quantityOnHand) - qty;
          stagedBatches.set(id, batch);
        } else if (entry.Update && entry.Update.TableName === 'TABLE_PRESCRIPTION') {
          const id = String(entry.Update.Key.id);
          const rx = structuredClone(this.tables.TABLE_PRESCRIPTION.get(id));
          const vals = entry.Update.ExpressionAttributeValues;
          if (
            !rx ||
            rx.clinicId !== vals[':c'] ||
            rx.status !== vals[':signed'] ||
            rx.itemsJson !== vals[':expectedItems']
          ) {
            const err = new Error('Transaction cancelled: prescription condition failed');
            err.name = 'TransactionCanceledException';
            throw err;
          }
          rx.itemsJson = vals[':items'];
          rx.dispenseStatus = vals[':ds'];
          stagedRx = { id, item: rx };
        } else if (entry.Put && entry.Put.TableName === 'TABLE_DISPENSE') {
          putDispense = structuredClone(entry.Put.Item);
        }
      }

      // Commit atomically.
      for (const [id, b] of stagedBatches.entries()) {
        this.tables.TABLE_STOCK_BATCH.set(id, b);
      }
      if (stagedRx) {
        this.tables.TABLE_PRESCRIPTION.set(stagedRx.id, stagedRx.item);
      }
      if (putDispense) {
        this.tables.TABLE_DISPENSE.set(String(putDispense.id), putDispense);
      }
      return {};
    }

    throw new Error(`Unexpected command in mock: ${name}`);
  }
}

test('Pharmacy role boundaries: PlatformAdmin, Receptionist blocked; Doctor read-only; Clinic B isolated', () => {
  const store = seedFakeClinics();
  const svc = new ClinicalOpsService(store);
  const { Doctor, Receptionist, Pharmacist } = SEED_CALLERS.clinicA;
  const { Pharmacist: bPharm } = SEED_CALLERS.clinicB;

  // PlatformAdmin, Receptionist, signed-out cannot read stock batches.
  for (const caller of [null, SEED_PLATFORM_ADMIN, Receptionist]) {
    assert.throws(() => svc.listStockBatches(caller), ForbiddenError);
  }
  // Doctor can list own clinic stock, cannot create/adjust/dispense.
  assert.equal(svc.listStockBatches(Doctor).length, 2);
  assert.throws(
    () =>
      svc.createStockBatch(Doctor, {
        medicineId: 'med-para',
        batchNumber: 'B-DOC',
        expiryDate: '2028-12-31',
        quantityOnHand: 10,
        mrpPaise: 500,
      }),
    ForbiddenError,
  );
  assert.throws(
    () =>
      svc.adjustStockBatch(Doctor, {
        stockBatchId: 'batch-para-valid',
        delta: 2,
        reason: 'Doctor should not adjust',
      }),
    ForbiddenError,
  );

  // Pharmacist cannot mutate Clinic B batch or dispense Clinic B Rx.
  assert.throws(
    () =>
      svc.adjustStockBatch(bPharm, {
        stockBatchId: 'batch-para-valid',
        delta: -1,
        reason: 'Cross-clinic attempt',
      }),
    ForbiddenError,
  );
  assert.throws(
    () =>
      svc.dispenseMedicine(bPharm, 'rx-a-signed', [
        { medicineId: 'med-para', stockBatchId: 'batch-para-valid', quantityDispensed: 1 },
      ]),
    ForbiddenError,
  );

  // Pharmacist stock batch validation: bad calendar date and negative adjustment rejected.
  assert.throws(
    () =>
      svc.createStockBatch(Pharmacist, {
        medicineId: 'med-para',
        batchNumber: 'BAD-DATE',
        expiryDate: '2026-02-30',
        quantityOnHand: 5,
        mrpPaise: 500,
      }),
    ValidationError,
  );
  assert.throws(
    () =>
      svc.adjustStockBatch(Pharmacist, {
        stockBatchId: 'batch-para-valid',
        delta: -999,
        reason: 'Cannot drop below zero',
      }),
    ValidationError,
  );
});

test('Low-stock, expiring-soon, and expired batch alerts plus wrong-medicine guard', () => {
  const store = seedFakeClinics();
  const svc = new ClinicalOpsService(store);
  const { Pharmacist } = SEED_CALLERS.clinicA;

  const soonBatch = svc.createStockBatch(Pharmacist, {
    medicineId: 'med-para',
    batchNumber: 'B-SOON-LOW',
    expiryDate: '2026-12-31',
    quantityOnHand: 4,
    lowStockThreshold: 5,
    mrpPaise: 450,
  });
  const listed = svc.listStockBatches(
    Pharmacist,
    'med-para',
    new Date('2026-12-20T10:00:00Z'),
  );
  const soon = listed.find((b) => b.id === soonBatch.id)!;
  const expired = listed.find((b) => b.id === 'batch-para-expired')!;
  assert.equal(soon.isLowStock, true);
  assert.equal(soon.isExpiringSoon, true);
  assert.equal(soon.isExpired, false);
  assert.equal(expired.isExpired, true);

  // Batch medicine mismatch rejected (trying Amoxicillin Rx item against Paracetamol batch).
  assert.throws(
    () =>
      svc.dispenseMedicine(
        Pharmacist,
        'rx-a-signed',
        [{ medicineId: 'med-amox', stockBatchId: 'batch-para-valid', quantityDispensed: 1 }],
        new Date('2026-12-20T10:00:00Z'),
      ),
    ValidationError,
  );
});

test('Concurrency: two pharmacists dispensing the SAME batch concurrently cannot overshoot or drop below zero', async () => {
  const mockDoc = new ConcurrentMockDynamo();
  const pharm1: CallerContext = { userId: 'pharm-1', clinicId: 'clinic-a', role: 'Pharmacist' };
  const pharm2: CallerContext = { userId: 'pharm-2', clinicId: 'clinic-a', role: 'Pharmacist' };

  mockDoc.tables.TABLE_STOCK_BATCH.set('b-shared', {
    id: 'b-shared',
    clinicId: 'clinic-a',
    medicineId: 'med-para',
    batchNumber: 'B-CONC-1',
    expiryDate: '2029-12-31',
    quantityOnHand: 6,
    lowStockThreshold: 2,
    mrpPaise: 500,
  });
  mockDoc.tables.TABLE_PRESCRIPTION.set('rx-1', {
    id: 'rx-1',
    clinicId: 'clinic-a',
    visitId: 'v-1',
    patientId: 'pat-1',
    doctorId: 'doc-1',
    status: 'Signed',
    dispenseStatus: 'Pending',
    itemsJson: JSON.stringify([
      {
        medicineId: 'med-para',
        medicineName: 'TestPara 650',
        genericName: 'Paracetamol',
        drugClass: 'Analgesic',
        dose: '650 mg',
        frequency: '1-0-1',
        durationDays: 5,
        quantity: 10,
        dispensedQuantity: 0,
      },
    ]),
  });
  mockDoc.tables.TABLE_PRESCRIPTION.set('rx-2', {
    id: 'rx-2',
    clinicId: 'clinic-a',
    visitId: 'v-2',
    patientId: 'pat-2',
    doctorId: 'doc-1',
    status: 'Signed',
    dispenseStatus: 'Pending',
    itemsJson: JSON.stringify([
      {
        medicineId: 'med-para',
        medicineName: 'TestPara 650',
        genericName: 'Paracetamol',
        drugClass: 'Analgesic',
        dose: '650 mg',
        frequency: '1-0-1',
        durationDays: 5,
        quantity: 10,
        dispensedQuantity: 0,
      },
    ]),
  });

  // Scenario A: Two pharmacists simultaneously dispense 4 units each from the SAME batch (6 on hand) across Rx-1 & Rx-2.
  const resultsDiffRx = await Promise.allSettled([
    handlePharmacyOperation(
      pharm1,
      'dispensePrescription',
      {
        prescriptionId: 'rx-1',
        itemsJson: [{ medicineId: 'med-para', stockBatchId: 'b-shared', quantityDispensed: 4 }],
      },
      mockDoc,
    ),
    handlePharmacyOperation(
      pharm2,
      'dispensePrescription',
      {
        prescriptionId: 'rx-2',
        itemsJson: [{ medicineId: 'med-para', stockBatchId: 'b-shared', quantityDispensed: 4 }],
      },
      mockDoc,
    ),
  ]);

  assert.equal(resultsDiffRx.filter((r) => r.status === 'fulfilled').length, 1);
  assert.equal(resultsDiffRx.filter((r) => r.status === 'rejected').length, 1);
  assert.equal(mockDoc.tables.TABLE_STOCK_BATCH.get('b-shared')?.quantityOnHand, 2);
  assert.equal(mockDoc.tables.TABLE_DISPENSE.size, 1);

  // Scenario B: Replenish stock to 20, then two pharmacists concurrently dispense 6 units each on the SAME rx-2 (qty 10).
  const batchRef = mockDoc.tables.TABLE_STOCK_BATCH.get('b-shared')!;
  batchRef.quantityOnHand = 20;
  const resultsSameRx = await Promise.allSettled([
    handlePharmacyOperation(
      pharm1,
      'dispensePrescription',
      {
        prescriptionId: 'rx-2',
        itemsJson: [{ medicineId: 'med-para', stockBatchId: 'b-shared', quantityDispensed: 6 }],
      },
      mockDoc,
    ),
    handlePharmacyOperation(
      pharm2,
      'dispensePrescription',
      {
        prescriptionId: 'rx-2',
        itemsJson: [{ medicineId: 'med-para', stockBatchId: 'b-shared', quantityDispensed: 6 }],
      },
      mockDoc,
    ),
  ]);

  assert.equal(resultsSameRx.filter((r) => r.status === 'fulfilled').length, 1);
  assert.equal(resultsSameRx.filter((r) => r.status === 'rejected').length, 1);
  assert.equal(mockDoc.tables.TABLE_STOCK_BATCH.get('b-shared')?.quantityOnHand, 14);
  const rx2Items = JSON.parse(String(mockDoc.tables.TABLE_PRESCRIPTION.get('rx-2')?.itemsJson));
  assert.equal(rx2Items[0].dispensedQuantity, 6);
});
