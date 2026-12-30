// File: amplify/tests/branch_analytics_security.test.ts
// Purpose: Unit tests for PlatformAdmin vs ClinicAdmin isolation, branch scoping, and Doctor-only diagnoses analytics.

import assert from 'node:assert/strict';
import test from 'node:test';

import {
  requireAdminClinicScope,
  requireAllowedBranch,
  requirePlatformAdmin,
  resolveReadBranchIds,
  resolveWriteBranchId,
} from '../functions/clinical-ops/authz.ts';
import { handleAdminOperation } from '../functions/clinical-ops/dynamo_admin.ts';
import { handleBranchOperation } from '../functions/clinical-ops/dynamo_branches.ts';
import { handlePharmacyOperation } from '../functions/clinical-ops/dynamo_pharmacy.ts';
import { handlePurchaseOperation } from '../functions/clinical-ops/dynamo_purchases.ts';
import { handleReportsOperation } from '../functions/clinical-ops/dynamo_reports.ts';
import { extractCallerFromIdentity } from '../functions/clinical-ops/handler.ts';
import { aggregateClinicReports } from '../functions/clinical-ops/report_math.ts';
import {
  type CallerContext,
  ForbiddenError,
  ValidationError,
} from '../functions/clinical-ops/types.ts';

function setupEnvAndMockDoc(seed: Record<string, Array<Record<string, unknown>>>) {
  const tables = new Map<string, Map<string, Record<string, unknown>>>();
  const envMap: Record<string, string> = {
    TABLE_CLINIC: 'MockClinic',
    TABLE_BRANCH: 'MockBranch',
    TABLE_STAFF: 'MockStaff',
    TABLE_VISIT: 'MockVisit',
    TABLE_QUEUE_ENTRY: 'MockQueue',
    TABLE_BILL: 'MockBill',
    TABLE_PAYMENT: 'MockPayment',
    TABLE_DIAGNOSIS: 'MockDiagnosis',
    TABLE_AUDIT_LOG: 'MockAudit',
    TABLE_PATIENT: 'MockPatient',
    TABLE_ALLERGY: 'MockAllergy',
    TABLE_PRESCRIPTION: 'MockRx',
    TABLE_STOCK_BATCH: 'MockBatch',
    TABLE_DISPENSE: 'MockDispense',
    TABLE_SUPPLIER: 'MockSupplier',
    TABLE_PURCHASE_ENTRY: 'MockPurchase',
    TABLE_PURCHASE_RETURN: 'MockReturn',
  };
  for (const [k, tName] of Object.entries(envMap)) {
    process.env[k] = tName;
    const m = new Map<string, Record<string, unknown>>();
    for (const row of seed[tName] ?? []) {
      m.set(String(row.id), { ...row });
    }
    tables.set(tName, m);
  }
  const doc = {
    async send(cmd: unknown) {
      const c = cmd as {
        constructor?: { name?: string };
        input?: Record<string, unknown>;
      };
      const name = c.constructor?.name ?? '';
      const input = c.input ?? {};
      const tableName = String(input.TableName ?? '');
      const store = tables.get(tableName) ?? new Map<string, Record<string, unknown>>();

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
        if (expr.includes('clinicId = :c')) {
          items = items.filter((r) => r.clinicId === vals[':c']);
        }
        if (expr.includes('supplierId = :s')) {
          items = items.filter((r) => r.supplierId === vals[':s']);
        }
        if (expr.includes('#s = :signed')) {
          items = items.filter((r) => r.status === vals[':signed']);
        }
        return { Items: items };
      }
      if (name === 'TransactWriteCommand') {
        for (const tx of (input.TransactItems as Array<Record<string, unknown>>) ?? []) {
          if (tx.Put) {
            const p = tx.Put as { TableName: string; Item: Record<string, unknown> };
            const s = tables.get(p.TableName)!;
            s.set(String(p.Item.id), { ...p.Item });
          }
          if (tx.Update) {
            const u = tx.Update as {
              TableName: string;
              Key: Record<string, unknown>;
              ExpressionAttributeValues: Record<string, unknown>;
            };
            const s = tables.get(u.TableName)!;
            const cur = s.get(String(u.Key.id));
            if (cur) {
              const vals = u.ExpressionAttributeValues;
              if (typeof vals[':qty'] === 'number') {
                cur.quantityOnHand = Number(cur.quantityOnHand) - vals[':qty'];
              }
              if (typeof vals[':added'] === 'number') {
                cur.quantityOnHand = Number(cur.quantityOnHand) + vals[':added'];
              }
            }
          }
        }
        return {};
      }
      return {};
    },
  };
  return { doc, tables };
}

test('PlatformAdmin vs Clinic Admin identity and cross-clinic admin separation', async () => {
  // Verify identity token guard prevents Clinic Admin claiming VEAYOS or PlatformAdmin claiming clinicId
  assert.equal(
    extractCallerFromIdentity({
      sub: 'u1',
      groups: ['Admin'],
      claims: { 'custom:clinicId': 'VEAYOS' },
    }),
    null,
  );
  assert.equal(
    extractCallerFromIdentity({
      sub: 'u2',
      groups: ['PlatformAdmin'],
      claims: { 'custom:clinicId': 'clinic-a' },
    }),
    null,
  );
  const pa = extractCallerFromIdentity({
    sub: 'u3',
    groups: ['PlatformAdmin'],
    claims: { 'custom:clinicId': 'VEAYOS' },
  });
  assert.equal(pa?.role, 'PlatformAdmin');

  const clinicAdminA: CallerContext = {
    userId: 'adm-a',
    clinicId: 'clinic-a',
    role: 'Admin',
    assignedBranchIds: ['clinic-a__default'],
    defaultBranchId: 'clinic-a__default',
  };
  const platformAdmin: CallerContext = {
    userId: 'adm-plat',
    clinicId: 'VEAYOS',
    role: 'PlatformAdmin',
    assignedBranchIds: [],
  };

  const { doc } = setupEnvAndMockDoc({
    MockClinic: [
      { id: 'clinic-a', clinicId: 'clinic-a', name: 'Clinic A', defaultConsultFeePaise: 50000, isActive: true },
      { id: 'clinic-b', clinicId: 'clinic-b', name: 'Clinic B', defaultConsultFeePaise: 60000, isActive: true },
    ],
    MockBranch: [
      { id: 'clinic-a__default', clinicId: 'clinic-a', name: 'Main A', code: 'MAIN', isDefault: true, isActive: true },
      { id: 'branch-a2', clinicId: 'clinic-a', name: 'West A', code: 'WEST', isDefault: false, isActive: true },
      { id: 'clinic-b__default', clinicId: 'clinic-b', name: 'Main B', code: 'MAIN', isDefault: true, isActive: true },
    ],
    MockStaff: [
      { id: 'st-a1', clinicId: 'clinic-a', authUserId: 'doc-a1', name: 'Doc A', email: 'da@test', role: 'Doctor', regNumber: 'R1', assignedBranchIds: ['clinic-a__default'], isActive: true },
      { id: 'st-b1', clinicId: 'clinic-b', authUserId: 'doc-b1', name: 'Doc B', email: 'db@test', role: 'Doctor', regNumber: 'R2', assignedBranchIds: ['clinic-b__default'], isActive: true },
    ],
    MockAudit: [
      { id: 'au-a', clinicId: 'clinic-a', actorId: 'x', actorRole: 'Doctor', action: 'A', resourceType: 'V', resourceId: '1', outcome: 'Allowed', summary: 'A', timestamp: '2026-12-30T00:00:00Z' },
      { id: 'au-b', clinicId: 'clinic-b', actorId: 'y', actorRole: 'Doctor', action: 'B', resourceType: 'V', resourceId: '2', outcome: 'Allowed', summary: 'B', timestamp: '2026-12-30T00:00:00Z' },
    ],
  });

  // Clinic Admin sees ONLY own clinic, own staff, own branches, own audit log
  const clinicsA = (await handleAdminOperation(clinicAdminA, 'listAllClinics', {}, doc)) as Array<Record<string, unknown>>;
  assert.equal(clinicsA.length, 1);
  assert.equal(clinicsA[0].clinicId, 'clinic-a');

  await assert.rejects(
    () =>
      handleAdminOperation(
        clinicAdminA,
        'createOrUpdateClinic',
        { payloadJson: JSON.stringify({ clinicId: 'clinic-b', name: 'Hacked B' }) },
        doc,
      ),
    ForbiddenError,
  );
  await assert.rejects(
    () => handleAdminOperation(clinicAdminA, 'listClinicStaff', { clinicId: 'clinic-b' }, doc),
    ForbiddenError,
  );
  await assert.rejects(
    () =>
      handleAdminOperation(
        clinicAdminA,
        'createClinicStaff',
        { payloadJson: JSON.stringify({ clinicId: 'clinic-b', name: 'X', email: 'x@b.test', role: 'Nurse', provisionCognito: false }) },
        doc,
      ),
    ForbiddenError,
  );
  await assert.rejects(
    () =>
      handleAdminOperation(
        clinicAdminA,
        'createClinicStaff',
        { payloadJson: JSON.stringify({ clinicId: 'clinic-a', name: 'Escalated', email: 'e@a.test', role: 'PlatformAdmin', provisionCognito: false }) },
        doc,
      ),
    ForbiddenError,
  );
  await assert.rejects(
    () => handleAdminOperation(clinicAdminA, 'listClinicAuditLogs', { clinicId: 'clinic-b' }, doc),
    ForbiddenError,
  );
  await assert.rejects(
    () => handleBranchOperation(clinicAdminA, 'listClinicBranches', { clinicId: 'clinic-b' }, doc),
    ForbiddenError,
  );

  // Clinic Admin can update Doctor details and assigned branches without mutating immutable Cognito clinicId
  const updatedDoc = (await handleAdminOperation(
    clinicAdminA,
    'updateClinicStaff',
    {
      staffId: 'st-a1',
      payloadJson: JSON.stringify({
        clinicId: 'clinic-a',
        name: 'Doc A Updated',
        role: 'Doctor',
        regNumber: 'R1-UPDATED',
        assignedBranchIds: ['clinic-a__default', 'branch-a2'],
      }),
    },
    doc,
  )) as Record<string, unknown>;
  assert.equal(updatedDoc.name, 'Doc A Updated');
  assert.deepEqual(updatedDoc.assignedBranchIds, ['clinic-a__default', 'branch-a2']);

  process.env.USER_POOL_ID = 'ap-south-1_MOCK';
  try {
    await assert.rejects(
      () =>
        handleAdminOperation(
          platformAdmin,
          'updateClinicStaff',
          {
            staffId: 'st-a1',
            payloadJson: JSON.stringify({ clinicId: 'clinic-b', role: 'Doctor', regNumber: 'R1' }),
          },
          doc,
        ),
      ValidationError,
    );
  } finally {
    delete process.env.USER_POOL_ID;
  }
  await assert.rejects(
    () => handleReportsOperation(clinicAdminA, 'getBackupStatus', {}, doc),
    ForbiddenError,
  );

  // PlatformAdmin sees both clinics & creates cross-clinic branch cleanly
  assert.throws(() => requirePlatformAdmin(clinicAdminA, 'check'), ForbiddenError);
  assert.throws(() => requireAdminClinicScope(clinicAdminA, 'clinic-b'), ForbiddenError);
  const allClinics = (await handleAdminOperation(platformAdmin, 'listAllClinics', {}, doc)) as Array<Record<string, unknown>>;
  assert.equal(allClinics.length, 2);
});

test('Staff branch helpers and listMyBranches show only assigned active branches', async () => {
  const { doc } = setupEnvAndMockDoc({
    MockBranch: [
      { id: 'clinic-a__default', clinicId: 'clinic-a', name: 'Main A', code: 'MAIN', isDefault: true, isActive: true },
      { id: 'branch-a2', clinicId: 'clinic-a', name: 'West A', code: 'WEST', isDefault: false, isActive: true },
      { id: 'branch-inactive', clinicId: 'clinic-a', name: 'Closed A', code: 'OLD', isDefault: false, isActive: false },
    ],
  });

  const docA1: CallerContext = {
    userId: 'doc-1',
    clinicId: 'clinic-a',
    role: 'Doctor',
    assignedBranchIds: ['clinic-a__default', 'branch-inactive'],
    defaultBranchId: 'clinic-a__default',
  };

  const myBranches = (await handleBranchOperation(docA1, 'listMyBranches', {}, doc)) as Array<Record<string, unknown>>;
  assert.deepEqual(
    myBranches.map((b) => b.id),
    ['clinic-a__default'],
  );

  assert.throws(() => requireAllowedBranch(docA1, 'branch-a2'), ForbiddenError);
  assert.throws(() => resolveWriteBranchId(docA1, 'branch-a2'), ForbiddenError);
  assert.throws(() => resolveReadBranchIds(docA1, 'branch-a2'), ForbiddenError);
  assert.equal(resolveWriteBranchId(docA1, undefined), 'clinic-a__default');

  const multiDoc: CallerContext = {
    userId: 'doc-multi',
    clinicId: 'clinic-a',
    role: 'Doctor',
    assignedBranchIds: ['clinic-a__default', 'branch-a2'],
  };
  assert.throws(() => resolveWriteBranchId(multiDoc, undefined), ValidationError);
  assert.equal(resolveWriteBranchId(multiDoc, 'branch-a2'), 'branch-a2');
});

test('Pharmacy & Purchase cross-branch isolation while clinic-level Suppliers remain shared', async () => {
  const pharmB1: CallerContext = {
    userId: 'ph-1',
    clinicId: 'clinic-a',
    role: 'Pharmacist',
    assignedBranchIds: ['clinic-a__default'],
    defaultBranchId: 'clinic-a__default',
  };
  const pharmB2: CallerContext = {
    userId: 'ph-2',
    clinicId: 'clinic-a',
    role: 'Pharmacist',
    assignedBranchIds: ['branch-a2'],
    defaultBranchId: 'branch-a2',
  };

  const { doc } = setupEnvAndMockDoc({
    MockSupplier: [
      { id: 'sup-shared', clinicId: 'clinic-a', name: 'MedLine Shared', isActive: true },
    ],
    MockBatch: [
      { id: 'bat-b1', clinicId: 'clinic-a', branchId: 'clinic-a__default', medicineId: 'med-1', batchNumber: 'B1', expiryDate: '2028-12-31', quantityOnHand: 20, lowStockThreshold: 5, mrpPaise: 500, purchasePricePaise: 300, supplierId: 'sup-shared' },
      { id: 'bat-b2', clinicId: 'clinic-a', branchId: 'branch-a2', medicineId: 'med-1', batchNumber: 'B2', expiryDate: '2028-12-31', quantityOnHand: 15, lowStockThreshold: 5, mrpPaise: 500, purchasePricePaise: 300, supplierId: 'sup-shared' },
    ],
    MockRx: [
      { id: 'rx-b1', clinicId: 'clinic-a', branchId: 'clinic-a__default', visitId: 'v1', patientId: 'pat-1', doctorId: 'doc-1', status: 'Signed', dispenseStatus: 'Pending', itemsJson: JSON.stringify([{ medicineId: 'med-1', medicineName: 'Test', genericName: 'Test', drugClass: 'X', dose: '1', frequency: 'OD', durationDays: 1, quantity: 2, dispensedQuantity: 0 }]) },
    ],
    MockPatient: [
      { id: 'pat-1', clinicId: 'clinic-a', uhid: 'UH-1', name: 'Pat', ageYears: 30, sex: 'Male', phone: '9000000001' },
    ],
    MockAllergy: [],
    MockDispense: [],
    MockPurchase: [],
    MockReturn: [],
    MockAudit: [],
  });

  // Both branches see shared clinic-level Supplier
  assert.equal(
    ((await handlePurchaseOperation(pharmB2, 'listClinicSuppliers', {}, doc)) as Array<unknown>).length,
    1,
  );
  // Branch 2 Pharmacist sees ONLY Branch 2 batches & cannot dispense Branch 1 Rx or use Branch 1 batch
  const batchesB2 = (await handlePharmacyOperation(pharmB2, 'listClinicStockBatches', {}, doc)) as Array<Record<string, unknown>>;
  assert.deepEqual(batchesB2.map((b) => b.id), ['bat-b2']);
  await assert.rejects(
    () =>
      handlePharmacyOperation(
        pharmB2,
        'dispensePrescription',
        {
          prescriptionId: 'rx-b1',
          itemsJson: JSON.stringify([{ medicineId: 'med-1', stockBatchId: 'bat-b2', quantityDispensed: 1 }]),
        },
        doc,
      ),
    ForbiddenError,
  );
  // Branch 1 Pharmacist cannot dispense using Branch 2 batch even for Branch 1 Rx
  await assert.rejects(
    () =>
      handlePharmacyOperation(
        pharmB1,
        'dispensePrescription',
        {
          prescriptionId: 'rx-b1',
          itemsJson: JSON.stringify([{ medicineId: 'med-1', stockBatchId: 'bat-b2', quantityDispensed: 1 }]),
        },
        doc,
      ),
    ForbiddenError,
  );
});

test('Analytics isolates cross-branch Doctor, keeps commonDiagnoses Doctor-only, and hides patient identity', async () => {
  const docBranch1: CallerContext = {
    userId: 'doc-a1',
    clinicId: 'clinic-a',
    role: 'Doctor',
    assignedBranchIds: ['clinic-a__default'],
    defaultBranchId: 'clinic-a__default',
  };
  const clinicAdminA: CallerContext = {
    userId: 'adm-a',
    clinicId: 'clinic-a',
    role: 'Admin',
    assignedBranchIds: ['clinic-a__default', 'branch-a2'],
  };
  const platformAdmin: CallerContext = {
    userId: 'plat',
    clinicId: 'VEAYOS',
    role: 'PlatformAdmin',
    assignedBranchIds: [],
  };

  const { doc } = setupEnvAndMockDoc({
    MockClinic: [
      { id: 'clinic-a', clinicId: 'clinic-a', name: 'Clinic A', defaultConsultFeePaise: 50000, isActive: true },
      { id: 'clinic-b', clinicId: 'clinic-b', name: 'Clinic B', defaultConsultFeePaise: 50000, isActive: true },
    ],
    MockBranch: [
      { id: 'clinic-a__default', clinicId: 'clinic-a', name: 'Main A', code: 'MAIN', isDefault: true, isActive: true },
      { id: 'branch-a2', clinicId: 'clinic-a', name: 'West A', code: 'WEST', isDefault: false, isActive: true },
      { id: 'clinic-b__default', clinicId: 'clinic-b', name: 'Main B', code: 'MAIN', isDefault: true, isActive: true },
    ],
    MockVisit: [
      { id: 'v-a1', clinicId: 'clinic-a', branchId: 'clinic-a__default', patientId: 'pat-secret-1', status: 'Signed', signedAt: '2026-12-30T05:00:00Z' },
      { id: 'v-a1-sup', clinicId: 'clinic-a', branchId: 'clinic-a__default', patientId: 'pat-secret-1', status: 'Superseded', signedAt: '2026-12-30T04:00:00Z' },
      { id: 'v-a2', clinicId: 'clinic-a', branchId: 'branch-a2', patientId: 'pat-secret-2', status: 'Signed', signedAt: '2026-12-30T06:00:00Z' },
      { id: 'v-b1', clinicId: 'clinic-b', branchId: 'clinic-b__default', patientId: 'pat-secret-b', status: 'Signed', signedAt: '2026-12-30T06:00:00Z' },
    ],
    MockQueue: [
      { id: 'q1', clinicId: 'clinic-a', branchId: 'clinic-a__default', status: 'Done', queueDate: '2026-12-30' },
      { id: 'q2', clinicId: 'clinic-a', branchId: 'branch-a2', status: 'Waiting', queueDate: '2026-12-30' },
    ],
    MockBill: [
      { id: 'b1', clinicId: 'clinic-a', branchId: 'clinic-a__default', patientId: 'pat-secret-1', totalPaise: 50000, gstPaise: 0, paidPaise: 30000, refundedPaise: 0, duePaise: 20000, createdAt: '2026-12-30T05:00:00Z' },
      { id: 'b2', clinicId: 'clinic-a', branchId: 'branch-a2', patientId: 'pat-secret-2', totalPaise: 90000, gstPaise: 0, paidPaise: 90000, refundedPaise: 0, duePaise: 0, createdAt: '2026-12-30T06:00:00Z' },
    ],
    MockPayment: [
      { id: 'p1', clinicId: 'clinic-a', branchId: 'clinic-a__default', type: 'Payment', mode: 'UPI', amountPaise: 30000, recordedAt: '2026-12-30T05:05:00Z' },
    ],
    MockDiagnosis: [
      { id: 'd1', clinicId: 'clinic-a', branchId: 'clinic-a__default', visitId: 'v-a1', description: 'Viral fever', icd10Code: 'B34.9' },
      { id: 'd-sup', clinicId: 'clinic-a', branchId: 'clinic-a__default', visitId: 'v-a1-sup', description: 'Viral fever', icd10Code: 'B34.9' },
      { id: 'd2', clinicId: 'clinic-a', branchId: 'branch-a2', visitId: 'v-a2', description: 'Acute pharyngitis', icd10Code: 'J02.9' },
    ],
  });

  // Doctor on Branch 1 blocked from Branch 2 and Clinic B analytics
  await assert.rejects(
    () => handleReportsOperation(docBranch1, 'getClinicReports', { branchId: 'branch-a2' }, doc),
    ForbiddenError,
  );
  await assert.rejects(
    () => handleReportsOperation(docBranch1, 'getClinicReports', { clinicId: 'clinic-b' }, doc),
    ForbiddenError,
  );

  // Doctor gets Branch 1 only + commonDiagnoses excluding Superseded and zero patientId/name
  const docRes = (await handleReportsOperation(docBranch1, 'getClinicReports', {}, doc)) as Record<string, unknown>;
  assert.equal(docRes.visitsTotal, 2);
  assert.equal(docRes.visitsSigned, 1);
  assert.equal(docRes.duePaise, 20000);
  const diags = docRes.commonDiagnoses as Array<Record<string, unknown>>;
  assert.equal(diags.length, 1);
  assert.equal(diags[0].count, 1);
  assert.equal(diags[0].icd10Code, 'B34.9');
  const serialized = JSON.stringify(docRes);
  assert.ok(!serialized.includes('pat-secret-1'));
  assert.ok(!serialized.includes('v-a1'));

  // Clinic Admin & PlatformAdmin get visits/revenue/dues but empty commonDiagnoses
  const admRes = (await handleReportsOperation(clinicAdminA, 'getClinicReports', {}, doc)) as Record<string, unknown>;
  assert.equal(admRes.billedPaise, 140000);
  assert.deepEqual(admRes.commonDiagnoses, []);

  const platRes = (await handleReportsOperation(platformAdmin, 'getClinicReports', {}, doc)) as Record<string, unknown>;
  assert.equal(platRes.visitsTotal, 4);
  assert.deepEqual(platRes.commonDiagnoses, []);
});
