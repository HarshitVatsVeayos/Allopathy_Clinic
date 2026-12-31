// File: amplify/tests/analytics_security.test.ts
// Purpose: Unit tests for PlatformAdmin vs clinic Doctor isolation, zero-PII clinic analytics, and strict single-clinic boundaries.

import assert from 'node:assert/strict';
import test from 'node:test';

import { handleAdminOperation } from '../functions/clinical-ops/dynamo_admin.ts';
import { handlePharmacyOperation } from '../functions/clinical-ops/dynamo_pharmacy.ts';
import { handlePurchaseOperation } from '../functions/clinical-ops/dynamo_purchases.ts';
import { handleReportsOperation } from '../functions/clinical-ops/dynamo_reports.ts';
import { handler } from '../functions/clinical-ops/handler.ts';
import { type CallerContext, ForbiddenError } from '../functions/clinical-ops/types.ts';

function setupMockEnv(seed: Record<string, Array<Record<string, unknown>>> = {}) {
  const tables = new Map<string, Map<string, Record<string, unknown>>>();
  const envMap: Record<string, string> = {
    TABLE_CLINIC: 'MockClinic',
    TABLE_STAFF: 'MockStaff',
    TABLE_AUDIT_LOG: 'MockAuditLog',
    TABLE_VISIT: 'MockVisit',
    TABLE_QUEUE_ENTRY: 'MockQueue',
    TABLE_BILL: 'MockBill',
    TABLE_PAYMENT: 'MockPayment',
    TABLE_DIAGNOSIS: 'MockDiagnosis',
    TABLE_PRESCRIPTION: 'MockRx',
    TABLE_STOCK_BATCH: 'MockBatch',
    TABLE_DISPENSE: 'MockDispense',
    TABLE_SUPPLIER: 'MockSupplier',
    TABLE_PURCHASE_ENTRY: 'MockPurchase',
    TABLE_ALLERGY: 'MockAllergy',
  };
  for (const [k, tName] of Object.entries(envMap)) {
    process.env[k] = tName;
    const m = new Map<string, Record<string, unknown>>();
    for (const row of seed[tName] ?? []) {
      m.set(String(row.id ?? row.clinicId), { ...row });
    }
    tables.set(tName, m);
  }

  const doc = {
    async send(cmd: unknown) {
      const c = cmd as { constructor?: { name?: string }; input?: Record<string, unknown> };
      const name = c.constructor?.name ?? '';
      const input = c.input ?? {};
      const store = tables.get(String(input.TableName ?? '')) ?? new Map();

      if (name === 'DescribeContinuousBackupsCommand') {
        return {
          ContinuousBackupsDescription: {
            ContinuousBackupsStatus: 'ENABLED',
            PointInTimeRecoveryDescription: { PointInTimeRecoveryStatus: 'ENABLED' },
          },
        };
      }
      if (name === 'GetCommand') {
        const key = (input.Key as Record<string, unknown>)?.id;
        return { Item: store.get(String(key)) };
      }
      if (name === 'PutCommand') {
        const item = input.Item as Record<string, unknown>;
        store.set(String(item.id), { ...item });
        return {};
      }
      if (name === 'ScanCommand') {
        let items = [...store.values()];
        const expr = String(input.FilterExpression ?? '');
        const vals = (input.ExpressionAttributeValues ?? {}) as Record<string, unknown>;
        if (expr.includes('clinicId = :c') && vals[':c']) {
          items = items.filter((r) => r.clinicId === vals[':c']);
        }
        return { Items: items };
      }
      if (name === 'TransactWriteCommand') {
        for (const tx of (input.TransactItems as Array<Record<string, unknown>>) ?? []) {
          if (tx.Put) {
            const p = tx.Put as { TableName: string; Item: Record<string, unknown> };
            tables.get(p.TableName)?.set(String(p.Item.id), { ...p.Item });
          }
          if (tx.Update) {
            const u = tx.Update as {
              TableName: string;
              Key: Record<string, unknown>;
              UpdateExpression?: string;
              ExpressionAttributeValues?: Record<string, unknown>;
            };
            const s = tables.get(u.TableName);
            const cur = { ...(s?.get(String(u.Key.id)) ?? {}) };
            const vals = u.ExpressionAttributeValues ?? {};
            if (String(u.UpdateExpression ?? '').includes('quantityOnHand - :qty')) {
              cur.quantityOnHand = Number(cur.quantityOnHand ?? 0) - Number(vals[':qty'] ?? 0);
            } else if (String(u.UpdateExpression ?? '').includes('quantityOnHand + :qty')) {
              cur.quantityOnHand = Number(cur.quantityOnHand ?? 0) + Number(vals[':qty'] ?? 0);
            }
            if (vals[':ds']) cur.dispenseStatus = vals[':ds'];
            s?.set(String(u.Key.id), cur);
          }
        }
        return {};
      }
      return {};
    },
  };

  return { tables, doc };
}

const docA: CallerContext = { userId: 'doc-a1', clinicId: 'clinic-a', role: 'Doctor' };
const docB: CallerContext = { userId: 'doc-b1', clinicId: 'clinic-b', role: 'Doctor' };
const recA: CallerContext = { userId: 'rec-a1', clinicId: 'clinic-a', role: 'Receptionist' };
const pharmA: CallerContext = { userId: 'ph-a1', clinicId: 'clinic-a', role: 'Pharmacist' };
const pharmB: CallerContext = { userId: 'ph-b1', clinicId: 'clinic-b', role: 'Pharmacist' };
const platAdmin: CallerContext = { userId: 'plat-1', clinicId: 'VEAYOS', role: 'PlatformAdmin' };

test('PlatformAdmin vs clinic Doctor boundary: strict clinicId isolation, zero branchName', async () => {
  const { tables, doc } = setupMockEnv({
    MockClinic: [
      { id: 'clinic-a', clinicId: 'clinic-a', name: 'Clinic A', defaultConsultFeePaise: 50000, isActive: true },
      { id: 'clinic-b', clinicId: 'clinic-b', name: 'Clinic B', defaultConsultFeePaise: 60000, isActive: true },
    ],
    MockStaff: [
      { id: 'st-a1', clinicId: 'clinic-a', authUserId: 'doc-a1', name: 'Doc A', email: 'da@test', role: 'Doctor', regNumber: 'R1', isActive: true },
      { id: 'st-b1', clinicId: 'clinic-b', authUserId: 'doc-b1', name: 'Doc B', email: 'db@test', role: 'Doctor', regNumber: 'R2', isActive: true },
    ],
    MockAuditLog: [
      { id: 'au-a', clinicId: 'clinic-a', timestamp: '2026-12-30T10:00:00Z', action: 'testA', outcome: 'Allowed', summary: 'ok' },
      { id: 'au-b', clinicId: 'clinic-b', timestamp: '2026-12-30T10:00:00Z', action: 'testB', outcome: 'Allowed', summary: 'ok' },
    ],
  });

  // Clinic Doctor sees only own clinic, own staff, own audit logs
  const docClinics = (await handleAdminOperation(docA, 'listAllClinics', {}, doc)) as Array<Record<string, unknown>>;
  assert.deepEqual(docClinics.map((c) => c.clinicId), ['clinic-a']);

  const docStaff = (await handleAdminOperation(docA, 'listClinicStaff', { clinicId: 'clinic-a' }, doc)) as Array<Record<string, unknown>>;
  assert.deepEqual(docStaff.map((s) => s.clinicId), ['clinic-a']);
  await assert.rejects(
    () => handleAdminOperation(docA, 'listClinicStaff', { clinicId: 'clinic-b' }, doc),
    ForbiddenError,
  );

  const docAudits = (await handleAdminOperation(docA, 'listClinicAuditLogs', { clinicId: 'clinic-a' }, doc)) as Array<Record<string, unknown>>;
  assert.deepEqual(docAudits.map((a) => a.clinicId), ['clinic-a']);
  await assert.rejects(
    () => handleAdminOperation(docA, 'listClinicAuditLogs', { clinicId: 'clinic-b' }, doc),
    ForbiddenError,
  );

  // Updating clinic strips legacy branchName attribute cleanly
  const savedClinic = (await handleAdminOperation(
    docA,
    'createOrUpdateClinic',
    { payloadJson: JSON.stringify({ clinicId: 'clinic-a', name: 'Clinic A', branchName: 'Main OPD', defaultConsultFeePaise: 50000 }) },
    doc,
  )) as Record<string, unknown>;
  assert.equal(savedClinic.branchName, undefined);
  assert.equal(tables.get('MockClinic')!.get('clinic-a')!.branchName, undefined);

  // Receptionist & Pharmacist cannot access Admin endpoints
  for (const denied of [recA, pharmA]) {
    await assert.rejects(() => handleAdminOperation(denied, 'listAllClinics', {}, doc), ForbiddenError);
  }

  // Signed-out caller blocked at entrypoint
  await assert.rejects(() => handler({ fieldName: 'getClinicReports', arguments: {} }), ForbiddenError);

  // Clinic Doctor cannot cross-clinic write or invoke PlatformAdmin backups
  await assert.rejects(
    () =>
      handleAdminOperation(
        docA,
        'createOrUpdateClinic',
        { payloadJson: JSON.stringify({ clinicId: 'clinic-b', name: 'Hijack', defaultConsultFeePaise: 100 }) },
        doc,
      ),
    ForbiddenError,
  );
  await assert.rejects(() => handleReportsOperation(docA, 'getBackupStatus', {}, doc), ForbiddenError);

  // PlatformAdmin sees all clinics cleanly across clinics
  const allClinics = (await handleAdminOperation(platAdmin, 'listAllClinics', {}, doc)) as Array<Record<string, unknown>>;
  assert.equal(allClinics.length, 2);
});

test('Pharmacy and Suppliers enforce strict single-clinic isolation', async () => {
  const { doc } = setupMockEnv({
    MockSupplier: [
      { id: 'sup-a', clinicId: 'clinic-a', name: 'Supplier A', isActive: true },
      { id: 'sup-b', clinicId: 'clinic-b', name: 'Supplier B', isActive: true },
    ],
    MockBatch: [
      { id: 'bat-a1', clinicId: 'clinic-a', medicineId: 'med-1', batchNumber: 'B1', expiryDate: '2028-12-31', quantityOnHand: 20, lowStockThreshold: 5, mrpPaise: 500, purchasePricePaise: 300, supplierId: 'sup-a' },
      { id: 'bat-b1', clinicId: 'clinic-b', medicineId: 'med-1', batchNumber: 'B2', expiryDate: '2028-12-31', quantityOnHand: 15, lowStockThreshold: 5, mrpPaise: 500, purchasePricePaise: 300, supplierId: 'sup-b' },
    ],
    MockRx: [
      {
        id: 'rx-a1',
        clinicId: 'clinic-a',
        visitId: 'v1',
        patientId: 'pat-1',
        doctorId: 'doc-a1',
        status: 'Signed',
        dispenseStatus: 'Pending',
        itemsJson: JSON.stringify([{ medicineId: 'med-1', medicineName: 'Test', genericName: 'Test', drugClass: 'X', dose: '1', frequency: 'OD', durationDays: 1, quantity: 2, dispensedQuantity: 0 }]),
      },
    ],
  });

  const supListA = (await handlePurchaseOperation(pharmA, 'listClinicSuppliers', {}, doc)) as Array<Record<string, unknown>>;
  assert.deepEqual(supListA.map((s) => s.id), ['sup-a']);

  const batListB = (await handlePharmacyOperation(pharmB, 'listClinicStockBatches', {}, doc)) as Array<Record<string, unknown>>;
  assert.deepEqual(batListB.map((b) => b.id), ['bat-b1']);

  await assert.rejects(
    () =>
      handlePharmacyOperation(
        pharmB,
        'dispensePrescriptionItem',
        {
          payloadJson: JSON.stringify({
            prescriptionId: 'rx-a1',
            itemIndex: 0,
            stockBatchId: 'bat-a1',
            quantity: 1,
          }),
        },
        doc,
      ),
    ForbiddenError,
  );
  await assert.rejects(
    () =>
      handlePharmacyOperation(
        pharmA,
        'dispensePrescriptionItem',
        {
          payloadJson: JSON.stringify({
            prescriptionId: 'rx-a1',
            itemIndex: 0,
            stockBatchId: 'bat-b1',
            quantity: 1,
          }),
        },
        doc,
      ),
    ForbiddenError,
  );
});

test('Analytics isolates clinics, keeps commonDiagnoses Doctor-only, and never emits PII or byBranch', async () => {
  const { doc } = setupMockEnv({
    MockClinic: [
      { id: 'clinic-a', clinicId: 'clinic-a', name: 'Clinic A', isActive: true },
      { id: 'clinic-b', clinicId: 'clinic-b', name: 'Clinic B', isActive: true },
    ],
    MockVisit: [
      { id: 'v-a1', clinicId: 'clinic-a', patientId: 'pat-secret-1', status: 'Signed', signedAt: '2026-12-30T05:00:00Z' },
      { id: 'v-a1-sup', clinicId: 'clinic-a', patientId: 'pat-secret-1', status: 'Superseded', signedAt: '2026-12-30T04:00:00Z' },
      { id: 'v-a2', clinicId: 'clinic-a', patientId: 'pat-secret-2', status: 'Signed', signedAt: '2026-12-30T06:00:00Z' },
      { id: 'v-b1', clinicId: 'clinic-b', patientId: 'pat-secret-b', status: 'Signed', signedAt: '2026-12-30T06:00:00Z' },
    ],
    MockQueue: [
      { id: 'q1', clinicId: 'clinic-a', status: 'Done', queueDate: '2026-12-30' },
      { id: 'q2', clinicId: 'clinic-a', status: 'Waiting', queueDate: '2026-12-30' },
    ],
    MockBill: [
      { id: 'b1', clinicId: 'clinic-a', patientId: 'pat-secret-1', totalPaise: 50000, gstPaise: 0, paidPaise: 50000, refundedPaise: 5000, duePaise: 5000, createdAt: '2026-12-30T05:00:00Z' },
      { id: 'b2', clinicId: 'clinic-a', patientId: 'pat-secret-2', totalPaise: 90000, gstPaise: 0, paidPaise: 90000, refundedPaise: 0, duePaise: 0, createdAt: '2026-12-30T06:00:00Z' },
    ],
    MockPayment: [
      { id: 'p1', clinicId: 'clinic-a', type: 'Payment', mode: 'UPI', amountPaise: 50000, recordedAt: '2026-12-30T05:05:00Z' },
      { id: 'r1', clinicId: 'clinic-a', type: 'Refund', mode: 'Cash', amountPaise: 5000, recordedAt: '2026-12-30T05:10:00Z' },
    ],
    MockDiagnosis: [
      { id: 'd1', clinicId: 'clinic-a', visitId: 'v-a1', description: 'Viral fever', icd10Code: 'B34.9' },
      { id: 'd-sup', clinicId: 'clinic-a', visitId: 'v-a1-sup', description: 'Viral fever', icd10Code: 'B34.9' },
      { id: 'd2', clinicId: 'clinic-a', visitId: 'v-a2', description: 'Acute pharyngitis', icd10Code: 'J02.9' },
    ],
  });

  // Doctor blocked from other clinic analytics
  await assert.rejects(
    () => handleReportsOperation(docA, 'getClinicReports', { clinicId: 'clinic-b' }, doc),
    ForbiddenError,
  );
  // Receptionist & Pharmacist blocked
  for (const denied of [recA, pharmA, docB]) {
    if (denied !== docB) {
      await assert.rejects(() => handleReportsOperation(denied, 'getClinicReports', {}, doc), ForbiddenError);
    }
  }

  // Clinic A Doctor receives clinic-a totals, IST byDate, refund parity, and Doctor-only commonDiagnoses without Superseded or PII
  const docRes = (await handleReportsOperation(docA, 'getClinicReports', {}, doc)) as Record<string, unknown>;
  assert.equal(docRes.visitsTotal, 3);
  assert.equal(docRes.visitsSigned, 2);
  assert.equal(docRes.visitsSuperseded, 1);
  assert.equal(docRes.billedPaise, 140000);
  assert.equal(docRes.collectedPaise, 140000);
  assert.equal(docRes.refundedPaise, 5000);
  assert.equal(docRes.netCollectedPaise, 135000);
  assert.equal(docRes.duePaise, 5000);
  assert.equal(docRes.byBranch, undefined);
  assert.ok(!JSON.stringify(docRes).includes('pat-secret'));
  const diags = docRes.commonDiagnoses as Array<Record<string, unknown>>;
  assert.equal(diags.find((d) => d.icd10Code === 'B34.9')?.count, 1);

  // PlatformAdmin sees clinic aggregates across clinics WITHOUT commonDiagnoses
  const platRes = (await handleReportsOperation(platAdmin, 'getClinicReports', {}, doc)) as Record<string, unknown>;
  assert.equal(platRes.visitsTotal, 4);
  assert.deepEqual(platRes.commonDiagnoses, []);
});
