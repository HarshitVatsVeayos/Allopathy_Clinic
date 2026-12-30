// File: amplify/tests/migration_plan.test.ts
// Purpose: Dry-run, idempotency, Cognito role separation, and pre/post totals parity tests for branch migration.

import assert from 'node:assert/strict';
import test from 'node:test';

import {
  BRANCH_SCOPED_TABLE_KEYS,
  CLINIC_SHARED_TABLE_KEYS,
  runDefaultBranchMigration,
} from '../scripts/migration_core.ts';

function buildMigrationMock() {
  const db = new Map<string, Map<string, Record<string, unknown>>>();
  const tableMap: Record<string, string> = {
    TABLE_CLINIC: 'Clinic',
    TABLE_BRANCH: 'Branch',
    TABLE_STAFF: 'Staff',
    TABLE_VITALS: 'Vitals',
    TABLE_AUDIT_LOG: 'AuditLog',
  };
  for (const k of BRANCH_SCOPED_TABLE_KEYS) tableMap[k] = k.replace('TABLE_', '');
  for (const k of CLINIC_SHARED_TABLE_KEYS) tableMap[k] = k.replace('TABLE_', '');
  for (const t of Object.values(tableMap)) db.set(t, new Map());

  const seed = (t: string, rows: Array<Record<string, unknown>>) => {
    for (const r of rows) db.get(t)!.set(String(r.id), { ...r });
  };
  seed('Clinic', [
    { id: 'clinic-a', clinicId: 'clinic-a', name: 'Clinic A', branchName: 'A Main', isActive: true },
    { id: 'clinic-b', clinicId: 'clinic-b', name: 'Clinic B', isActive: true },
  ]);
  seed('Staff', [
    { id: 'st-doc-a', clinicId: 'clinic-a', role: 'Doctor', isActive: true },
    { id: 'st-adm-a', clinicId: 'clinic-a', role: 'Admin', isActive: true },
    { id: 'st-plat', clinicId: 'VEAYOS', role: 'Admin', isActive: true },
  ]);
  seed('PATIENT', [{ id: 'pat-a1', clinicId: 'clinic-a', uhid: 'U1', name: 'Shared Pat' }]);
  seed('VISIT', [{ id: 'vis-1', clinicId: 'clinic-a', patientId: 'pat-a1', status: 'Signed' }]);
  seed('QUEUE_ENTRY', [{ id: 'q-1', clinicId: 'clinic-a', patientId: 'pat-a1', status: 'Done' }]);
  seed('BILL', [{ id: 'bil-1', clinicId: 'clinic-a', patientId: 'pat-a1', totalPaise: 52500, gstPaise: 2500, paidPaise: 30000, refundedPaise: 0, duePaise: 22500 }]);
  seed('PAYMENT', [{ id: 'pay-1', clinicId: 'clinic-a', billId: 'bil-1', type: 'Payment', mode: 'UPI', amountPaise: 30000 }]);
  seed('AuditLog', [
    { id: 'au-a', clinicId: 'clinic-a', action: 'create', summary: 'old' },
    { id: 'au-plat', clinicId: 'VEAYOS', action: 'listAllClinics', summary: 'plat' },
  ]);

  const groups: Record<string, Array<{ Username: string; Attributes: Array<{ Name: string; Value: string }> }>> = {
    Admin: [
      { Username: 'veayos-sub', Attributes: [{ Name: 'custom:clinicId', Value: 'VEAYOS' }] },
      { Username: 'clinic-a-adm-sub', Attributes: [{ Name: 'custom:clinicId', Value: 'clinic-a' }] },
    ],
    PlatformAdmin: [],
  };

  const doc = {
    async send(cmd: unknown) {
      const c = cmd as { constructor?: { name?: string }; input?: Record<string, unknown> };
      const name = c.constructor?.name ?? '';
      const input = c.input ?? {};
      const store = db.get(String(input.TableName ?? ''))!;
      if (name === 'ScanCommand') return { Items: [...store.values()] };
      if (name === 'PutCommand') {
        const item = input.Item as Record<string, unknown>;
        if (String(input.ConditionExpression ?? '').includes('attribute_not_exists') && store.has(String(item.id))) {
          throw new Error('ConditionalCheckFailedException');
        }
        store.set(String(item.id), { ...item });
        return {};
      }
      if (name === 'UpdateCommand') {
        const cur = store.get(String((input.Key as Record<string, unknown>).id))!;
        const vals = (input.ExpressionAttributeValues ?? {}) as Record<string, unknown>;
        if (vals[':b']) cur.branchId = vals[':b'];
        if (vals[':ab']) cur.assignedBranchIds = vals[':ab'];
        if (vals[':db']) cur.defaultBranchId = vals[':db'];
        if (vals[':pa']) cur.role = vals[':pa'];
        return {};
      }
      return {};
    },
  };

  const cognito = {
    async send(cmd: unknown) {
      const c = cmd as { constructor?: { name?: string }; input?: Record<string, unknown> };
      const name = c.constructor?.name ?? '';
      const input = c.input ?? {};
      if (name === 'ListUsersInGroupCommand') {
        return { Users: groups[String(input.GroupName)] ?? [] };
      }
      if (name === 'AdminAddUserToGroupCommand') {
        groups.PlatformAdmin.push({ Username: String(input.Username), Attributes: [{ Name: 'custom:clinicId', Value: 'VEAYOS' }] });
      }
      if (name === 'AdminRemoveUserFromGroupCommand') {
        groups.Admin = groups.Admin.filter((u) => u.Username !== String(input.Username));
      }
      return {};
    },
  };

  return { db, tableMap, doc, cognito, groups };
}

test('Dry-run makes zero mutations; real run moves branch records cleanly with identical totals and idempotency', async () => {
  const { db, tableMap, doc, cognito, groups } = buildMigrationMock();

  const dry = await runDefaultBranchMigration({
    doc,
    cognito,
    userPoolId: 'pool-1',
    tableMap,
    dryRun: true,
  });
  assert.equal(dry.defaultBranchesToCreate, 2);
  assert.equal(dry.staffNeedingBranches, 3);
  assert.equal(dry.platformAdminMovesNeeded, 1);
  assert.equal(db.get('Branch')!.size, 0);
  assert.equal(db.get('VISIT')!.get('vis-1')!.branchId, undefined);
  assert.equal(groups.Admin.length, 2);

  const applied = await runDefaultBranchMigration({
    doc,
    cognito,
    userPoolId: 'pool-1',
    tableMap,
    dryRun: false,
  });
  assert.deepEqual(applied.after, applied.before);
  assert.equal(applied.after.billedPaise, 52500);
  assert.equal(applied.after.duePaise, 22500);
  assert.equal(db.get('Branch')!.get('clinic-a__default')!.name, 'A Main');
  assert.equal(db.get('Branch')!.get('clinic-b__default')!.name, 'Main Branch');
  assert.equal(db.get('VISIT')!.get('vis-1')!.branchId, 'clinic-a__default');
  assert.equal(db.get('BILL')!.get('bil-1')!.branchId, 'clinic-a__default');
  assert.equal(db.get('PATIENT')!.get('pat-a1')!.branchId, undefined);
  assert.deepEqual(db.get('Staff')!.get('st-doc-a')!.assignedBranchIds, ['clinic-a__default']);
  assert.equal(db.get('Staff')!.get('st-plat')!.role, 'PlatformAdmin');
  assert.deepEqual(groups.Admin.map((u) => u.Username), ['clinic-a-adm-sub']);
  assert.deepEqual(groups.PlatformAdmin.map((u) => u.Username), ['veayos-sub']);
  assert.equal(db.get('AuditLog')!.get('au-a')!.branchId, 'clinic-a__default');
  assert.equal(db.get('AuditLog')!.get('au-plat')!.branchId, undefined);

  // Second run must be 100% idempotent
  const rerun = await runDefaultBranchMigration({
    doc,
    cognito,
    userPoolId: 'pool-1',
    tableMap,
    dryRun: false,
  });
  assert.equal(rerun.defaultBranchesToCreate, 0);
  assert.equal(rerun.staffNeedingBranches, 0);
  assert.equal(rerun.platformAdminMovesNeeded, 0);
  assert.ok(rerun.tableCounts.every((row) => row.rowsNeedingBranch === 0));
});
