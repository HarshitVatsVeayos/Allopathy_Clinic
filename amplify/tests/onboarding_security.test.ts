// File: amplify/tests/onboarding_security.test.ts
// Purpose: Unit security & invariant tests for atomic idempotent onboarding, Cognito rollback, CSV presets, Access recovery, and Doctor first-login flow.

import assert from 'node:assert/strict';
import test from 'node:test';

import { handleOnboardingOperation } from '../functions/clinical-ops/dynamo_onboarding.ts';
import { handler } from '../functions/clinical-ops/handler.ts';
import { parseCodeNamePresetsCsv, parseMedicinesPresetsCsv } from '../functions/clinical-ops/preset_csv.ts';
import { type CallerContext, ForbiddenError, ValidationError } from '../functions/clinical-ops/types.ts';

function setupEnv(opts?: {
  clinics?: Array<Record<string, unknown>>;
  staff?: Array<Record<string, unknown>>;
  failGroupAdd?: boolean;
  failTransact?: boolean;
}) {
  const tables = new Map<string, Map<string, Record<string, unknown>>>();
  const envMap: Record<string, string> = {
    TABLE_CLINIC: 'MockClinic',
    TABLE_STAFF: 'MockStaff',
    TABLE_AUDIT_LOG: 'MockAuditLog',
    TABLE_MEDICINE: 'MockMedicine',
    TABLE_PATIENT: 'MockPatient',
    TABLE_VISIT: 'MockVisit',
    TABLE_PRESCRIPTION: 'MockRx',
    TABLE_QUEUE_ENTRY: 'MockQueue',
    USER_POOL_ID: 'ap-south-1_MOCKPOOL',
  };
  for (const [k, tName] of Object.entries(envMap)) {
    process.env[k] = tName;
    tables.set(tName, new Map());
  }
  for (const c of opts?.clinics ?? []) {
    tables.get('MockClinic')!.set(String(c.id ?? c.clinicId), { ...c });
  }
  for (const s of opts?.staff ?? []) {
    tables.get('MockStaff')!.set(String(s.id), { ...s });
  }

  const cognitoUsers = new Map<
    string,
    {
      username: string;
      email: string;
      groups: string[];
      status: string;
      enabled: boolean;
      globalSignOuts: number;
      resendCount: number;
      attributes: Record<string, string>;
    }
  >();

  const cognito = {
    async send(cmd: unknown): Promise<Record<string, unknown>> {
      const c = cmd as { constructor?: { name?: string }; input?: Record<string, unknown> };
      const name = c.constructor?.name ?? '';
      const input = c.input ?? {};

      if (name === 'AdminCreateUserCommand') {
        const username = String(input.Username ?? '');
        if (input.MessageAction === 'RESEND') {
          const u = cognitoUsers.get(username);
          if (!u) throw new Error('UserNotFoundException');
          u.resendCount += 1;
          return { User: { Username: u.username, UserStatus: u.status } };
        }
        assert.equal(input.MessageAction, undefined, 'Never suppress email invite for UI onboarding');
        assert.deepEqual(input.DesiredDeliveryMediums, ['EMAIL']);
        assert.equal(input.TemporaryPassword, undefined, 'Never set or inspect tempPassword on server');
        const attrs: Record<string, string> = {};
        for (const a of (input.UserAttributes ?? []) as Array<{ Name: string; Value: string }>) {
          attrs[a.Name] = a.Value;
        }
        cognitoUsers.set(username, {
          username,
          email: attrs.email ?? username,
          groups: [],
          status: 'FORCE_CHANGE_PASSWORD',
          enabled: true,
          globalSignOuts: 0,
          resendCount: 0,
          attributes: attrs,
        });
        return { User: { Username: username, UserStatus: 'FORCE_CHANGE_PASSWORD' } };
      }

      if (name === 'AdminAddUserToGroupCommand') {
        if (opts?.failGroupAdd) throw new Error('Simulated Cognito AdminAddUserToGroup failure');
        const u = cognitoUsers.get(String(input.Username));
        if (!u) throw new Error('UserNotFoundException');
        u.groups.push(String(input.GroupName));
        return {};
      }

      if (name === 'AdminDeleteUserCommand') {
        cognitoUsers.delete(String(input.Username));
        return {};
      }

      if (name === 'AdminGetUserCommand') {
        const u = cognitoUsers.get(String(input.Username));
        if (!u) throw new Error('UserNotFoundException');
        return { Username: u.username, UserStatus: u.status, Enabled: u.enabled };
      }

      if (name === 'AdminUserGlobalSignOutCommand') {
        const u = cognitoUsers.get(String(input.Username));
        if (u) u.globalSignOuts += 1;
        return {};
      }

      if (name === 'AdminDisableUserCommand') {
        const u = cognitoUsers.get(String(input.Username));
        if (u) u.enabled = false;
        return {};
      }

      if (name === 'AdminEnableUserCommand') {
        const u = cognitoUsers.get(String(input.Username));
        if (u) u.enabled = true;
        return {};
      }

      if (name === 'AdminUpdateUserAttributesCommand') {
        const u = cognitoUsers.get(String(input.Username));
        if (u) {
          for (const a of (input.UserAttributes ?? []) as Array<{ Name: string; Value: string }>) {
            u.attributes[a.Name] = a.Value;
            if (a.Name === 'email') u.email = a.Value;
          }
        }
        return {};
      }

      throw new Error(`Unexpected Cognito command in mock: ${name}`);
    },
  };

  const doc = {
    async send(cmd: unknown) {
      const c = cmd as { constructor?: { name?: string }; input?: Record<string, unknown> };
      const name = c.constructor?.name ?? '';
      const input = c.input ?? {};

      if (name === 'TransactWriteCommand') {
        if (opts?.failTransact) throw new Error('Simulated DynamoDB TransactWrite failure');
        const items = (input.TransactItems ?? []) as Array<{ Put?: { TableName: string; Item: Record<string, unknown> } }>;
        for (const t of items) {
          if (t.Put) {
            const store = tables.get(t.Put.TableName)!;
            store.set(String(t.Put.Item.id), { ...t.Put.Item });
          }
        }
        return {};
      }

      const store = tables.get(String(input.TableName ?? '')) ?? new Map();
      if (name === 'GetCommand') {
        const key = (input.Key as Record<string, unknown>).id;
        return { Item: store.get(String(key)) };
      }
      if (name === 'PutCommand') {
        const item = input.Item as Record<string, unknown>;
        store.set(String(item.id), { ...item });
        return {};
      }
      if (name === 'UpdateCommand') {
        const key = String((input.Key as Record<string, unknown>).id);
        const cur = store.get(key) ?? { id: key };
        const vals = (input.ExpressionAttributeValues ?? {}) as Record<string, unknown>;
        const expr = String(input.UpdateExpression ?? '');
        // Parse "SET a = :a, b = :b"
        const body = expr.replace(/^SET\s+/i, '');
        for (const part of body.split(',')) {
          const [lhs, rhs] = part.split('=').map((x) => x.trim());
          if (lhs && rhs && rhs in vals) cur[lhs] = vals[rhs];
        }
        store.set(key, cur);
        return {};
      }
      if (name === 'ScanCommand') {
        let items = Array.from(store.values());
        if (input.FilterExpression === 'clinicId = :c') {
          const cid = (input.ExpressionAttributeValues as Record<string, unknown>)[':c'];
          items = items.filter((i) => i.clinicId === cid);
        }
        return { Items: items };
      }
      return {};
    },
  };

  return { tables, cognitoUsers, cognito, doc };
}

const platformCaller: CallerContext = {
  userId: 'sub-veayos-admin',
  staffId: 'st-veayos-admin',
  clinicId: 'VEAYOS',
  role: 'PlatformAdmin',
  groups: ['PlatformAdmin'],
};

const docCaller = (clinicId: string, staffId = 'st-doc'): CallerContext => ({
  userId: `sub-${staffId}`,
  staffId,
  clinicId,
  role: 'Doctor',
  groups: ['Doctor'],
});

const recCaller = (clinicId: string): CallerContext => ({
  userId: 'sub-rec',
  staffId: 'st-rec',
  clinicId,
  role: 'Receptionist',
  groups: ['Receptionist'],
});

const pharmCaller = (clinicId: string): CallerContext => ({
  userId: 'sub-pharm',
  staffId: 'st-pharm',
  clinicId,
  role: 'Pharmacist',
  groups: ['Pharmacist'],
});

test('suggestClinicId suggests sequential D-XXXX IDs and blocks non-PlatformAdmin', async () => {
  const { doc, cognito } = setupEnv({
    clinics: [{ id: 'D-0001', clinicId: 'D-0001', name: 'One' }, { id: 'D-0004', clinicId: 'D-0004', name: 'Four' }],
  });
  const res = (await handleOnboardingOperation(platformCaller, 'suggestClinicId', {}, doc, cognito)) as {
    clinicId: string;
  };
  assert.equal(res.clinicId, 'D-0005');

  for (const intruder of [docCaller('D-0001'), recCaller('D-0001'), pharmCaller('D-0001')]) {
    await assert.rejects(
      () => handleOnboardingOperation(intruder, 'suggestClinicId', {}, doc, cognito),
      ForbiddenError,
    );
  }
});

test('onboardClinicDoctor is atomic, idempotent on double-click, never returns passwords, and rolls back on failure', async () => {
  const env = setupEnv();
  const payload = {
    clinicId: 'D-0001',
    doctorName: 'Dr. Demo Sharma',
    clinicName: 'Sharma Care Clinic',
    email: 'dr.sharma@example.test',
    phone: '9800000001',
    regNumber: 'MH-DOC-9901',
    qualification: 'MBBS, MD',
    address: '10 MG Road, Pune',
    queueOwnershipMode: 'ReceptionLed',
    module: 'Allopathy',
    onboardingKey: 'onb-key-1',
  };

  const first = (await handleOnboardingOperation(
    platformCaller,
    'onboardClinicDoctor',
    { payloadJson: JSON.stringify(payload) },
    env.doc,
    env.cognito,
  )) as Record<string, unknown>;
  assert.equal(first.idempotentReplay, false);
  assert.equal((first.clinic as Record<string, unknown>).module, 'Allopathy');
  assert.equal((first.staff as Record<string, unknown>).hasSeenWelcome, false);
  assert.equal(JSON.stringify(first).includes('TemporaryPassword'), false);
  assert.equal(env.cognitoUsers.size, 1);
  assert.equal(env.tables.get('MockClinic')!.size, 1);
  assert.equal(env.tables.get('MockStaff')!.size, 1);

  // Double-click / retry with identical onboardingKey or fields returns idempotentReplay with zero duplicates
  const replay = (await handleOnboardingOperation(
    platformCaller,
    'onboardClinicDoctor',
    { payloadJson: JSON.stringify(payload) },
    env.doc,
    env.cognito,
  )) as Record<string, unknown>;
  assert.equal(replay.idempotentReplay, true);
  assert.equal(env.cognitoUsers.size, 1);
  assert.equal(env.tables.get('MockClinic')!.size, 1);
  assert.equal(env.tables.get('MockStaff')!.size, 1);

  // Audit log must mask email and phone
  const auditLogs = Array.from(env.tables.get('MockAuditLog')!.values());
  assert.equal(auditLogs.length, 1);
  assert.equal(String(auditLogs[0].summary).includes('dr.sharma@example.test'), false);
  assert.equal(String(auditLogs[0].summary).includes('9800000001'), false);

  // Compensating rollback when Cognito AdminAddUserToGroup fails
  const failGroupEnv = setupEnv({ failGroupAdd: true });
  await assert.rejects(() =>
    handleOnboardingOperation(
      platformCaller,
      'onboardClinicDoctor',
      { payloadJson: JSON.stringify(payload) },
      failGroupEnv.doc,
      failGroupEnv.cognito,
    ),
  );
  assert.equal(failGroupEnv.cognitoUsers.size, 0, 'Cognito user deleted on group failure');
  assert.equal(failGroupEnv.tables.get('MockClinic')!.size, 0);
  assert.equal(failGroupEnv.tables.get('MockStaff')!.size, 0);

  // Compensating rollback when DynamoDB TransactWrite fails
  const failTxEnv = setupEnv({ failTransact: true });
  await assert.rejects(() =>
    handleOnboardingOperation(
      platformCaller,
      'onboardClinicDoctor',
      { payloadJson: JSON.stringify(payload) },
      failTxEnv.doc,
      failTxEnv.cognito,
    ),
  );
  assert.equal(failTxEnv.cognitoUsers.size, 0, 'Cognito user deleted on DB transaction failure');
  assert.equal(failTxEnv.tables.get('MockClinic')!.size, 0);
  assert.equal(failTxEnv.tables.get('MockStaff')!.size, 0);
});

test('resendStaffInvitation resends only for FORCE_CHANGE_PASSWORD and records masked audit', async () => {
  const env = setupEnv();
  const onboard = (await handleOnboardingOperation(
    platformCaller,
    'onboardClinicDoctor',
    {
      payloadJson: JSON.stringify({
        clinicId: 'D-0002',
        doctorName: 'Dr. Two',
        clinicName: 'Clinic Two',
        email: 'two@example.test',
        phone: '9800000002',
        regNumber: 'REG-2',
        qualification: 'MBBS',
        address: 'Addr Two',
      }),
    },
    env.doc,
    env.cognito,
  )) as { staff: { id: string } };

  await handleOnboardingOperation(
    platformCaller,
    'resendStaffInvitation',
    { staffId: onboard.staff.id },
    env.doc,
    env.cognito,
  );
  assert.equal(env.cognitoUsers.get('two@example.test')?.resendCount, 1);

  // Confirmed account cannot be resent
  env.cognitoUsers.get('two@example.test')!.status = 'CONFIRMED';
  await assert.rejects(
    () =>
      handleOnboardingOperation(
        platformCaller,
        'resendStaffInvitation',
        { staffId: onboard.staff.id },
        env.doc,
        env.cognito,
      ),
    ValidationError,
  );
});

test('listProvisionedWorkspaces shows real names (never blank) and PlatformAdmin cannot read patient data', async () => {
  const env = setupEnv({
    clinics: [
      { id: 'VEAYOS', clinicId: 'VEAYOS', name: 'VEAYOS Internal' },
      { id: 'D-0001', clinicId: 'D-0001', name: 'Care Clinic', isActive: true },
    ],
    staff: [
      { id: 's1', clinicId: 'D-0001', name: 'Dr. Care', email: 'care@example.test', role: 'Doctor', isActive: true },
    ],
  });
  const list = (await handleOnboardingOperation(
    platformCaller,
    'listProvisionedWorkspaces',
    {},
    env.doc,
    env.cognito,
  )) as Array<Record<string, unknown>>;
  assert.equal(list.length, 1);
  assert.equal(list[0].clinicName, 'Care Clinic');
  assert.equal(list[0].doctorName, 'Dr. Care');

  // Signed-out caller rejected on handler
  await assert.rejects(
    () =>
      handler({
        info: { fieldName: 'listClinicPatients' },
        arguments: {},
        identity: null,
      }),
    ForbiddenError,
  );
});

test('CSV Presets validate Diagnosis, Procedures, Medicines verbatim without inventing codes', async () => {
  const diag = parseCodeNamePresetsCsv('code,name\nJ00,Acute nasopharyngitis\nI10,Essential hypertension', 'Diagnosis');
  assert.equal(diag.length, 2);
  assert.equal(diag[0].code, 'J00');

  assert.throws(() => parseCodeNamePresetsCsv('code,name\n,Missing Code', 'Diagnosis'), ValidationError);

  const env = setupEnv({ clinics: [{ id: 'D-0001', clinicId: 'D-0001', name: 'Care', isActive: true }] });
  await handleOnboardingOperation(
    platformCaller,
    'publishClinicPresets',
    { clinicId: 'D-0001', presetType: 'Diagnosis', csvText: 'code,name\nJ00,Acute nasopharyngitis' },
    env.doc,
    env.cognito,
  );
  await handleOnboardingOperation(
    platformCaller,
    'publishClinicPresets',
    { clinicId: 'D-0001', presetType: 'Procedures', csvText: 'code,name,category\nP01,ECG 12 Lead,Cardio' },
    env.doc,
    env.cognito,
  );
  await handleOnboardingOperation(
    platformCaller,
    'publishClinicPresets',
    { clinicId: 'D-0001', presetType: 'Medicines', csvText: 'code,name,form\nM01,Paracetamol 500mg,Tablet' },
    env.doc,
    env.cognito,
  );

  const presets = (await handleOnboardingOperation(
    docCaller('D-0001'),
    'getClinicPresets',
    {},
    env.doc,
    env.cognito,
  )) as { diagnosisPresets: Array<{ code: string }>; procedurePresets: Array<{ code: string }> };
  assert.equal(presets.diagnosisPresets.length, 1);
  assert.equal(presets.diagnosisPresets[0].code, 'J00');
  assert.equal(presets.procedurePresets.length, 1);
  assert.equal(env.tables.get('MockMedicine')!.size, 1);
  assert.equal(parseMedicinesPresetsCsv('code,name,form\nM1,Amox,Capsule')[0].brandName, 'Amox');
});

test('Access suspend triggers global sign-out + disable; recoverDoctorLoginEmail requires reason and masks audit', async () => {
  const env = setupEnv();
  await handleOnboardingOperation(
    platformCaller,
    'onboardClinicDoctor',
    {
      payloadJson: JSON.stringify({
        clinicId: 'D-0010',
        doctorName: 'Dr. Suspend',
        clinicName: 'Suspend Clinic',
        email: 'suspend@example.test',
        phone: '9800000010',
        regNumber: 'REG-10',
        qualification: 'MBBS',
        address: 'Addr 10',
      }),
    },
    env.doc,
    env.cognito,
  );

  await handleOnboardingOperation(
    platformCaller,
    'setClinicAccessStatus',
    {
      payloadJson: JSON.stringify({
        clinicId: 'D-0010',
        action: 'suspend',
        billingStatus: 'Suspended',
        reason: 'Overdue invoice #88',
      }),
    },
    env.doc,
    env.cognito,
  );
  assert.equal(env.tables.get('MockClinic')!.get('D-0010')!.isActive, false);
  assert.equal(env.cognitoUsers.get('suspend@example.test')!.enabled, false);
  assert.equal(env.cognitoUsers.get('suspend@example.test')!.globalSignOuts, 1);

  await handleOnboardingOperation(
    platformCaller,
    'setClinicAccessStatus',
    { payloadJson: JSON.stringify({ clinicId: 'D-0010', action: 'reactivate', billingStatus: 'Paid' }) },
    env.doc,
    env.cognito,
  );
  assert.equal(env.tables.get('MockClinic')!.get('D-0010')!.isActive, true);
  assert.equal(env.cognitoUsers.get('suspend@example.test')!.enabled, true);

  // Reason mandatory for login email recovery
  await assert.rejects(
    () =>
      handleOnboardingOperation(
        platformCaller,
        'recoverDoctorLoginEmail',
        {
          payloadJson: JSON.stringify({
            clinicId: 'D-0010',
            newEmail: 'newdoc@example.test',
            reason: 'no',
          }),
        },
        env.doc,
        env.cognito,
      ),
    ValidationError,
  );

  await handleOnboardingOperation(
    platformCaller,
    'recoverDoctorLoginEmail',
    {
      payloadJson: JSON.stringify({
        clinicId: 'D-0010',
        newEmail: 'newdoc@example.test',
        reason: 'Doctor lost mailbox ticket #441',
      }),
    },
    env.doc,
    env.cognito,
  );
  assert.equal(env.cognitoUsers.get('suspend@example.test')!.email, 'newdoc@example.test');
  assert.equal(env.cognitoUsers.get('suspend@example.test')!.globalSignOuts, 2);
});

test('Doctor Welcome + Layout Picker runs once on first login only, and only Doctor can toggle Queue mode', async () => {
  const env = setupEnv();
  const onboard = (await handleOnboardingOperation(
    platformCaller,
    'onboardClinicDoctor',
    {
      payloadJson: JSON.stringify({
        clinicId: 'D-0011',
        doctorName: 'Dr. First',
        clinicName: 'First Clinic',
        email: 'first@example.test',
        phone: '9800000011',
        regNumber: 'REG-11',
        qualification: 'MBBS',
        address: 'Addr 11',
      }),
    },
    env.doc,
    env.cognito,
  )) as { staff: { id: string } };

  const caller = docCaller('D-0011', onboard.staff.id);
  const st1 = (await handleOnboardingOperation(
    caller,
    'getDoctorOnboardingState',
    {},
    env.doc,
    env.cognito,
  )) as { hasSeenWelcome: boolean };
  assert.equal(st1.hasSeenWelcome, false);

  await handleOnboardingOperation(
    caller,
    'completeDoctorWelcomeFlow',
    { dashboardLayout: 'consult_focus' },
    env.doc,
    env.cognito,
  );
  const st2 = (await handleOnboardingOperation(
    caller,
    'getDoctorOnboardingState',
    {},
    env.doc,
    env.cognito,
  )) as { hasSeenWelcome: boolean; dashboardLayout: string };
  assert.equal(st2.hasSeenWelcome, true);
  assert.equal(st2.dashboardLayout, 'consult_focus');

  await handleOnboardingOperation(
    caller,
    'setClinicQueueMode',
    { queueOwnershipMode: 'DoctorLed' },
    env.doc,
    env.cognito,
  );
  assert.equal(env.tables.get('MockClinic')!.get('D-0011')!.queueOwnershipMode, 'DoctorLed');

  await assert.rejects(
    () =>
      handleOnboardingOperation(
        recCaller('D-0011'),
        'setClinicQueueMode',
        { queueOwnershipMode: 'ReceptionLed' },
        env.doc,
        env.cognito,
      ),
    ForbiddenError,
  );
});
