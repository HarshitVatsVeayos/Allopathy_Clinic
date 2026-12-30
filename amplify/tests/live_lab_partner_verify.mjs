// File: amplify/tests/live_lab_partner_verify.mjs
// Purpose: Live Cognito + AppSync + DynamoDB verification for TEST CSV/JSON partner imports, hold queue, PITR, and RBAC.

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '../..');
const rawDart = fs.readFileSync(path.join(rootDir, 'lib', 'amplify_outputs.dart'), 'utf8');
const config = JSON.parse(rawDart.match(/r'''([\s\S]*?)'''/)[1]);

const REGION = config.auth.aws_region;
const CLIENT_ID = config.auth.user_pool_client_id;
const APPSYNC_URL = config.data.url;
const PASSWORD = process.env.TEST_USER_PASSWORD ?? process.env.VEAYOS_TEST_PASSWORD;
if (!PASSWORD) {
  console.error('Set TEST_USER_PASSWORD env var before running live_lab_partner_verify.mjs.');
  process.exit(1);
}

async function signIn(email) {
  const res = await fetch(`https://cognito-idp.${REGION}.amazonaws.com/`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/x-amz-json-1.1',
      'X-Amz-Target': 'AWSCognitoIdentityProviderService.InitiateAuth',
    },
    body: JSON.stringify({
      AuthFlow: 'USER_PASSWORD_AUTH',
      ClientId: CLIENT_ID,
      AuthParameters: { USERNAME: email, PASSWORD },
    }),
  });
  const data = await res.json();
  if (!res.ok || !data.AuthenticationResult?.AccessToken) {
    throw new Error(`Cognito login failed for ${email}: ${JSON.stringify(data)}`);
  }
  return data.AuthenticationResult.AccessToken;
}

async function gql(token, query, variables = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = token;
  const res = await fetch(APPSYNC_URL, {
    method: 'POST',
    headers,
    body: JSON.stringify({ query, variables }),
  });
  const json = await res.json().catch(() => ({}));
  return { status: res.status, ok: res.ok && !json.errors?.length, json };
}

function parseField(res, fieldName) {
  const raw = res.json?.data?.[fieldName];
  if (!raw) return null;
  return typeof raw === 'string' ? JSON.parse(raw) : raw;
}

async function run() {
  const ts = Date.now();
  const platformAdmin = await signIn('admin@veayos.test');
  const adminA = await signIn('admin@clinic-a.veayos.test');
  const docA = await signIn('doctor@clinic-a.veayos.test');
  const nurseA = await signIn('nurse@clinic-a.veayos.test');
  const recA = await signIn('receptionist@clinic-a.veayos.test');
  const pharmA = await signIn('pharmacist@clinic-a.veayos.test');
  const docB = await signIn('doctor@clinic-b.veayos.test');

  // 1. Verify PITR enabled across all DynamoDB tables (including new LabImportRecord)
  const bkpRes = await gql(platformAdmin, 'query { getBackupStatus }');
  assert.ok(bkpRes.ok, `getBackupStatus failed: ${JSON.stringify(bkpRes.json)}`);
  const bkp = parseField(bkpRes, 'getBackupStatus');
  assert.equal(bkp?.allPitrEnabled, true, `Expected all PITR enabled: ${JSON.stringify(bkp)}`);
  assert.ok((bkp?.pitrTotalChecked ?? 0) >= 34, `Expected >=34 tables with LabImportRecord, got ${bkp?.pitrTotalChecked}`);
  console.log(`PASS | PITR verified active across ${bkp.pitrEnabledCount}/${bkp.pitrTotalChecked} tables`);

  // 2. Signed-out & disallowed roles denied
  const anonRes = await gql(null, 'query { listClinicLabImports }');
  assert.ok(!anonRes.ok, 'Signed-out must be denied');

  for (const [roleLabel, tok] of [
    ['PlatformAdmin', platformAdmin],
    ['Admin', adminA],
    ['Receptionist', recA],
    ['Pharmacist', pharmA],
  ]) {
    const deniedList = await gql(tok, 'query { listClinicLabImports }');
    assert.ok(!deniedList.ok, `${roleLabel} must be denied listClinicLabImports`);
    const deniedImp = await gql(
      tok,
      'mutation($p: AWSJSON!) { importLabPartnerResults(payloadJson: $p) }',
      { p: JSON.stringify({ format: 'TEST_CSV_V1', rawPayload: 'testName,valueText\nCBC,12' }) },
    );
    assert.ok(!deniedImp.ok, `${roleLabel} must be denied importLabPartnerResults`);
  }
  console.log('PASS | Signed-out & disallowed role denials verified');

  // 3. Create synthetic clinic-a patient + 3 LabOrders in default branch
  const patUhid = `LIVE-PART-${ts}`;
  const patSecretName = `PartnerFake-${ts}`;
  const patRes = await gql(
    recA,
    'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }',
    {
      p: JSON.stringify({
        uhid: patUhid,
        name: patSecretName,
        ageYears: 39,
        sex: 'Female',
        phone: '9000008899',
        consentAccepted: true,
      }),
    },
  );
  assert.ok(patRes.ok, `createPatientRecord failed: ${JSON.stringify(patRes.json)}`);
  const patId = parseField(patRes, 'createPatientRecord').id;

  const ordHba1c = parseField(
    await gql(docA, 'mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }', {
      p: JSON.stringify({
        patientId: patId,
        visitId: 'standalone',
        testName: 'HbA1c',
        branchId: 'clinic-a__default',
      }),
    }),
    'createLabOrderRecord',
  );
  const ordFbs = parseField(
    await gql(docA, 'mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }', {
      p: JSON.stringify({
        patientId: patId,
        visitId: 'standalone',
        testName: 'FBS',
        branchId: 'clinic-a__default',
      }),
    }),
    'createLabOrderRecord',
  );
  const ordTsh = parseField(
    await gql(docA, 'mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }', {
      p: JSON.stringify({
        patientId: patId,
        visitId: 'standalone',
        testName: 'TSH',
        branchId: 'clinic-a__default',
      }),
    }),
    'createLabOrderRecord',
  );
  assert.ok(ordHba1c?.id && ordFbs?.id && ordTsh?.id);

  // 4. Nurse imports TEST CSV: 1 explicit order match (no bounds -> NotSpecified), 1 UHID+test match (High), 1 unmatched held
  const csv = [
    'externalResultId,uhid,patientName,labOrderId,testName,valueText,valueNumeric,unit,referenceRange,referenceLow,referenceHigh,resultDate',
    `LIVE-CSV-1-${ts},${patUhid},${patSecretName},${ordHba1c.id},HbA1c,7.4,7.4,%,,,,2026-12-30`,
    `LIVE-CSV-2-${ts},${patUhid},${patSecretName},,FBS,118,118,mg/dL,70 - 99 mg/dL,70,99,2026-12-30`,
    `LIVE-CSV-3-${ts},UNKNOWN-UHID-${ts},${patSecretName},,TSH,4.2,4.2,mIU/L,,,,2026-12-30`,
  ].join('\n');

  const csvRes = await gql(
    nurseA,
    'mutation($p: AWSJSON!) { importLabPartnerResults(payloadJson: $p) }',
    { p: JSON.stringify({ format: 'TEST_CSV_V1', rawPayload: csv, branchId: 'clinic-a__default' }) },
  );
  assert.ok(csvRes.ok, `CSV import failed: ${JSON.stringify(csvRes.json)}`);
  const csvBatch = parseField(csvRes, 'importLabPartnerResults');
  assert.equal(csvBatch.matchedCount, 2);
  assert.equal(csvBatch.heldCount, 1);

  const patResults = parseField(
    await gql(docA, 'query($p: ID) { listPatientLabResults(patientId: $p) }', { p: patId }),
    'listPatientLabResults',
  );
  const hba1cSaved = patResults.find((r) => r.labOrderId === ordHba1c.id);
  const fbsSaved = patResults.find((r) => r.labOrderId === ordFbs.id);
  assert.equal(hba1cSaved?.abnormalFlag, 'NotSpecified', 'Must never invent range when CSV bounds omitted');
  assert.equal(fbsSaved?.abnormalFlag, 'High', 'Entered bounds 70..99 must flag 118 as High');
  console.log('PASS | TEST_CSV_V1 auto-matched HbA1c (NotSpecified) & FBS (High), held UNKNOWN UHID');

  // 5. Nurse imports TEST JSON with duplicate externalResultId & name-only row -> both held
  const jsonPayload = JSON.stringify({
    formatVersion: 'veayos-lab-test-v1',
    partnerCode: 'LIVE_TEST_JSON',
    records: [
      {
        externalResultId: `LIVE-CSV-1-${ts}`,
        uhid: patUhid,
        labOrderId: ordTsh.id,
        testName: 'TSH',
        valueText: '3.2',
        valueNumeric: 3.2,
        unit: 'mIU/L',
        resultDate: '2026-12-30',
      },
      {
        externalResultId: `LIVE-JSON-NAMEONLY-${ts}`,
        patientName: patSecretName,
        testName: 'Vitamin D',
        valueText: '19',
        valueNumeric: 19,
        unit: 'ng/mL',
        resultDate: '2026-12-30',
      },
    ],
  });
  const jsonRes = await gql(
    nurseA,
    'mutation($p: AWSJSON!) { importLabPartnerResults(payloadJson: $p) }',
    { p: JSON.stringify({ format: 'TEST_JSON_V1', rawPayload: jsonPayload, branchId: 'clinic-a__default' }) },
  );
  assert.ok(jsonRes.ok, `JSON import failed: ${JSON.stringify(jsonRes.json)}`);
  const jsonBatch = parseField(jsonRes, 'importLabPartnerResults');
  assert.equal(jsonBatch.matchedCount, 0);
  assert.equal(jsonBatch.heldCount, 2);

  const heldCsvRow = csvBatch.imports.find((i) => i.matchStatus === 'Unmatched');
  const heldNameOnly = jsonBatch.imports[1];
  assert.ok(heldCsvRow?.id && heldNameOnly?.id);

  // 6. Cross-clinic Doctor B cannot view/resolve/reject Clinic A imports
  const docBImports = parseField(await gql(docB, 'query { listClinicLabImports }'), 'listClinicLabImports') ?? [];
  assert.ok(!docBImports.some((i) => i.id === heldCsvRow.id), 'Clinic B must not see Clinic A held import');
  assert.ok(
    !(await gql(docB, 'mutation($i: ID!, $o: ID!) { resolveLabPartnerImport(importId: $i, labOrderId: $o) }', {
      i: heldCsvRow.id,
      o: ordTsh.id,
    })).ok,
    'Clinic B must be denied resolveLabPartnerImport on Clinic A',
  );
  assert.ok(
    !(await gql(docB, 'mutation($i: ID!, $r: String) { rejectLabPartnerImport(importId: $i, reason: $r) }', {
      i: heldNameOnly.id,
      r: 'Cross-clinic hijack',
    })).ok,
    'Clinic B must be denied rejectLabPartnerImport on Clinic A',
  );
  console.log('PASS | Cross-clinic isolation verified');

  // 7. Cross-branch isolation: West Branch Nurse cannot access Main Branch held imports
  await gql(adminA, 'mutation($p: AWSJSON!) { createOrUpdateBranch(payloadJson: $p) }', {
    p: JSON.stringify({ id: 'clinic-a__west', clinicId: 'clinic-a', name: 'West Branch', code: 'WEST', isActive: true }),
  });
  const westNurseEmail = `west-nurse-${ts}@clinic-a.veayos.test`;
  const wNurseRes = await gql(adminA, 'mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: 'clinic-a',
      name: `West Nurse ${ts}`,
      email: westNurseEmail,
      role: 'Nurse',
      assignedBranchIds: ['clinic-a__west'],
      defaultBranchId: 'clinic-a__west',
      tempPassword: PASSWORD,
      provisionCognito: true,
    }),
  });
  assert.ok(wNurseRes.ok, `West nurse seed failed: ${JSON.stringify(wNurseRes.json)}`);
  const westNurseStaffId = parseField(wNurseRes, 'createClinicStaff').id;
  try {
    const westNurse = await signIn(westNurseEmail);
    const wList = parseField(await gql(westNurse, 'query { listClinicLabImports }'), 'listClinicLabImports') ?? [];
    assert.ok(!wList.some((i) => i.id === heldCsvRow.id), 'West branch Nurse must not see Main branch import');
    assert.ok(
      !(await gql(westNurse, 'mutation($i: ID!, $o: ID!) { resolveLabPartnerImport(importId: $i, labOrderId: $o) }', {
        i: heldCsvRow.id,
        o: ordTsh.id,
      })).ok,
      'West nurse cannot resolve Main branch held import',
    );
    assert.ok(
      !(await gql(westNurse, 'mutation($p: AWSJSON!) { importLabPartnerResults(payloadJson: $p) }', {
        p: JSON.stringify({
          format: 'TEST_CSV_V1',
          rawPayload: 'testName,valueText\nTSH,3.1',
          branchId: 'clinic-a__default',
        }),
      })).ok,
      'West nurse cannot import into unassigned Main branch',
    );
  } finally {
    await gql(adminA, 'mutation($s: ID!, $a: Boolean!) { setStaffActiveStatus(staffId: $s, isActive: $a) }', {
      s: westNurseStaffId,
      a: false,
    });
  }
  console.log('PASS | Cross-branch isolation verified');

  // 8. Doctor manually resolves held TSH row & rejects name-only row
  const resolved = await gql(
    docA,
    'mutation($i: ID!, $o: ID!) { resolveLabPartnerImport(importId: $i, labOrderId: $o) }',
    { i: heldCsvRow.id, o: ordTsh.id },
  );
  assert.ok(resolved.ok, `resolveLabPartnerImport failed: ${JSON.stringify(resolved.json)}`);
  assert.equal(parseField(resolved, 'resolveLabPartnerImport').matchStatus, 'Resolved');

  const rejected = await gql(
    docA,
    'mutation($i: ID!, $r: String) { rejectLabPartnerImport(importId: $i, reason: $r) }',
    { i: heldNameOnly.id, r: 'Live verification cleanup' },
  );
  assert.ok(rejected.ok, `rejectLabPartnerImport failed: ${JSON.stringify(rejected.json)}`);
  assert.equal(parseField(rejected, 'rejectLabPartnerImport').matchStatus, 'Rejected');

  // 9. Verify AuditLog contains partner actions & ZERO PII/values
  const auditsRes = await gql(adminA, 'query { listClinicAuditLogs }');
  assert.ok(auditsRes.ok);
  const audits = parseField(auditsRes, 'listClinicAuditLogs') ?? [];
  const actions = new Set(audits.map((a) => a.action));
  for (const act of [
    'ImportLabPartnerMatched',
    'ImportLabPartnerHeld',
    'ResolveLabPartnerImport',
    'RejectLabPartnerImport',
  ]) {
    assert.ok(actions.has(act), `AuditLog missing ${act}`);
  }
  for (const a of audits) {
    assert.ok(!String(a.summary).includes(patSecretName), 'AuditLog leaked patient name');
    assert.ok(!String(a.summary).includes(patUhid), 'AuditLog leaked UHID');
  }
  console.log('PASS | Manual resolve/reject & zero-PII AuditLog verified');
  console.log('ALL LIVE LAB PARTNER VERIFICATION CHECKS PASSED.');
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
