// File: amplify/tests/live_analytics_verify.mjs
// Purpose: Live Cognito + AppSync verification for PlatformAdmin vs clinic Doctor isolation, clinic-b standalone flow, Doctor-only diagnoses, and refund due parity.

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
const PASSWORD = process.env.TEST_USER_PASSWORD;
if (!PASSWORD) {
  console.error('Set TEST_USER_PASSWORD env var before running live_analytics_verify.mjs.');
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

const results = [];
function record(name, passed, detail = '') {
  results.push({ name, passed, detail });
  console.log(`${passed ? 'PASS' : 'FAIL'} | ${name}${detail ? ` -> ${detail}` : ''}`);
}

function expectDenied(name, res) {
  const denied = !res.ok || res.status === 401 || Boolean(res.json?.errors?.length);
  record(name, denied, denied ? 'Rejected' : `UNEXPECTED ALLOW: ${JSON.stringify(res.json)}`);
}

function expectAllowed(name, res) {
  const allowed = res.ok && !res.json?.errors?.length;
  record(
    name,
    allowed,
    allowed ? 'Allowed' : `UNEXPECTED DENY: ${JSON.stringify(res.json?.errors ?? res.json)}`,
  );
  return allowed;
}

async function main() {
  const ts = Date.now();
  const platformAdmin = await signIn('admin@veayos.test');
  const docA = await signIn('doctor@clinic-a.veayos.test');
  const recA = await signIn('receptionist@clinic-a.veayos.test');
  const docB = await signIn('doctor@clinic-b.veayos.test');
  const recB = await signIn('receptionist@clinic-b.veayos.test');
  const pharmB = await signIn('pharmacist@clinic-b.veayos.test');

  // 1. PlatformAdmin vs Clinic Admin (Doctor) strict separation
  const allClinicsPlat = await gql(platformAdmin, 'query { listAllClinics }');
  expectAllowed('PlatformAdmin: lists all clinics', allClinicsPlat);
  const platClinicIds = (parseField(allClinicsPlat, 'listAllClinics') ?? []).map((c) => c.clinicId);
  record(
    'PlatformAdmin: sees both clinic-a and clinic-b',
    platClinicIds.includes('clinic-a') && platClinicIds.includes('clinic-b'),
    platClinicIds.join(','),
  );

  const clinicsForDocA = await gql(docA, 'query { listAllClinics }');
  expectAllowed('Doctor Clinic Admin A: listAllClinics returns own clinic only', clinicsForDocA);
  const docAClinics = (parseField(clinicsForDocA, 'listAllClinics') ?? []).map((c) => c.clinicId);
  record(
    'Doctor Clinic Admin A: locked to clinic-a only',
    docAClinics.length === 1 && docAClinics[0] === 'clinic-a',
    docAClinics.join(','),
  );

  expectDenied('Doctor A: cannot read clinic-b staff', await gql(docA, 'query($c: String) { listClinicStaff(clinicId: $c) }', { c: 'clinic-b' }));
  expectDenied('Doctor A: cannot read clinic-b audit logs', await gql(docA, 'query($c: String) { listClinicAuditLogs(clinicId: $c) }', { c: 'clinic-b' }));
  expectDenied('Doctor A: cannot read clinic-b analytics', await gql(docA, 'query($c: String) { getClinicReports(clinicId: $c) }', { c: 'clinic-b' }));
  expectDenied(
    'Doctor A: cannot update clinic-b settings',
    await gql(docA, 'mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }', {
      p: JSON.stringify({ clinicId: 'clinic-b', name: 'Hijack', defaultConsultFeePaise: 100 }),
    }),
  );
  expectDenied('Doctor A: cannot access PlatformAdmin PITR getBackupStatus', await gql(docA, 'query { getBackupStatus }'));

  const bkpRes = await gql(platformAdmin, 'query { getBackupStatus }');
  expectAllowed('PlatformAdmin: reads PITR backup status (no Branch table)', bkpRes);
  const bkp = parseField(bkpRes, 'getBackupStatus');
  record(
    'PlatformAdmin: PITR enabled across all app tables (>= 25)',
    bkp?.allPitrEnabled === true && bkp?.pitrEnabledCount >= 25 && bkp?.pitrEnabledCount === bkp?.pitrTotalChecked,
    `${bkp?.pitrEnabledCount}/${bkp?.pitrTotalChecked}`,
  );
  expectDenied('PlatformAdmin: blocked from patient records', await gql(platformAdmin, 'query { listClinicPatients }'));

  // 2. clinic-b works cleanly without branches and stays isolated from clinic-a
  expectAllowed('clinic-b Doctor: reads Clinic Settings without branches', await gql(docB, 'query { getClinicSettings }'));
  const patBRes = await gql(recB, 'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }', {
    p: JSON.stringify({
      uhid: `CB-${ts}`,
      name: `ClinicB Pat ${ts}`,
      ageYears: 30,
      sex: 'Female',
      phone: '9800000099',
      consentAccepted: true,
    }),
  });
  expectAllowed('clinic-b Receptionist: creates clinic-b Patient without branchId', patBRes);
  const patBId = parseField(patBRes, 'createPatientRecord')?.id;
  expectAllowed('clinic-b Pharmacist: lists stock batches cleanly', await gql(pharmB, 'query { listClinicStockBatches }'));

  const patAList = parseField(await gql(docA, 'query { listClinicPatients }'), 'listClinicPatients') ?? [];
  record('Cross-clinic: Clinic A cannot see clinic-b patient', !patAList.some((p) => p.id === patBId));

  // 3. Doctor analytics (no byBranch, zero PII, Doctor-only commonDiagnoses) + Refund due parity
  const patARes = await gql(recA, 'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }', {
    p: JSON.stringify({
      uhid: `CA-${ts}`,
      name: `ClinicA Pat ${ts}`,
      ageYears: 42,
      sex: 'Male',
      phone: '9000007777',
      consentAccepted: true,
    }),
  });
  expectAllowed('clinic-a Receptionist: creates Clinic A Patient', patARes);
  const patAId = parseField(patARes, 'createPatientRecord')?.id;

  const visitRes = await gql(docA, 'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: patAId,
      chiefComplaint: 'Single clinic fever',
      diagnosisText: 'Acute pharyngitis',
      icd10Code: 'J02.9',
      privateNoteText: 'PRIVATE_NOTE_NEVER_ANALYTICS',
    }),
  });
  expectAllowed('clinic-a Doctor: creates visit', visitRes);
  const visitId = parseField(visitRes, 'saveConsultationDraft')?.id;
  expectAllowed('clinic-a Doctor: signs visit', await gql(docA, 'mutation($id: ID!) { signVisit(visitId: $id) }', { id: visitId }));

  const docRepRes = await gql(docA, 'query { getClinicReports }');
  expectAllowed('Doctor Analytics: reads clinic-a reports', docRepRes);
  const docRep = parseField(docRepRes, 'getClinicReports');
  record(
    'Doctor Analytics: includes commonDiagnoses, excludes byBranch and PII',
    Array.isArray(docRep?.commonDiagnoses) &&
      docRep.byBranch == null &&
      !JSON.stringify(docRep).includes(`ClinicA Pat ${ts}`) &&
      !JSON.stringify(docRep).includes('PRIVATE_NOTE_NEVER_ANALYTICS'),
  );

  // Refund due parity on GST bill
  await gql(docA, 'mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }', {
    p: JSON.stringify({ clinicId: 'clinic-a', name: 'Test Clinic A', defaultConsultFeePaise: 50000, gstRatePct: 5 }),
  });
  const gstBillRes = await gql(recA, 'mutation($p: AWSJSON!) { createOrPayBill(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: patAId,
      items: [{ description: 'Consult Refund Check', qty: 1, unitPricePaise: 50000, discountPaise: 0, gstPct: 0 }],
    }),
  });
  expectAllowed('Billing: creates 5% GST bill (52500 paise)', gstBillRes);
  const bill = parseField(gstBillRes, 'createOrPayBill');
  expectAllowed(
    'Billing: full payment -> due=0',
    await gql(recA, 'mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }', {
      p: JSON.stringify({ billId: bill.id, mode: 'Cash', amountPaise: 52500 }),
    }),
  );
  const refRes = await gql(recA, 'mutation($p: AWSJSON!) { recordBillRefund(payloadJson: $p) }', {
    p: JSON.stringify({ billId: bill.id, mode: 'Cash', amountPaise: 5000, reason: 'Live refund check' }),
  });
  expectAllowed('Billing: Cash refund (5000 paise) succeeds', refRes);
  const afterRef = parseField(refRes, 'recordBillRefund')?.bill;
  record(
    'Billing Refund Parity: billed=52500, paid=52500, refunded=5000, due=0',
    afterRef?.totalPaise === 52500 &&
      afterRef?.paidPaise === 52500 &&
      afterRef?.refundedPaise === 5000 &&
      afterRef?.duePaise === 0,
  );

  // Restore clinic-a 0% GST default
  await gql(docA, 'mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }', {
    p: JSON.stringify({ clinicId: 'clinic-a', name: 'Test Clinic A', opdTimings: 'Mon-Sat 09:00-13:00, 17:00-20:00', defaultConsultFeePaise: 50000, gstRatePct: 0 }),
  });

  // 4. Temp Cognito Doctor create -> edit without immutable clinicId error -> disable
  const tempDocEmail = `temp-doc-${ts}@clinic-a.veayos.test`;
  const tempCreateRes = await gql(docA, 'mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: 'clinic-a',
      name: `Dr Temp ${ts}`,
      email: tempDocEmail,
      role: 'Doctor',
      regNumber: `MP/TMP/${ts}`,
      tempPassword: PASSWORD,
      provisionCognito: true,
    }),
  });
  expectAllowed('Staff Create: Doctor Clinic Admin creates temp Cognito Doctor', tempCreateRes);
  const tempId = parseField(tempCreateRes, 'createClinicStaff')?.id;
  if (tempId) {
    const editRes = await gql(
      docA,
      'mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }',
      {
        id: tempId,
        p: JSON.stringify({
          clinicId: 'clinic-a',
          name: `Dr Temp Edited ${ts}`,
          role: 'Doctor',
          regNumber: `MP/TMP/UPD/${ts}`,
          syncCognito: true,
        }),
      },
    );
    expectAllowed('Staff Edit: Doctor updated cleanly without immutable clinicId error', editRes);
    expectAllowed(
      'Staff Disable: temp Doctor disabled in Cognito + Staff',
      await gql(docA, 'mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }', {
        id: tempId,
        p: JSON.stringify({ isActive: false, syncCognito: true }),
      }),
    );
  }

  const passed = results.filter((r) => r.passed).length;
  const failed = results.filter((r) => !r.passed).length;
  console.log(`\nSUMMARY: ${passed} passed, ${failed} failed (total ${results.length})`);
  assert.equal(failed, 0, `${failed} live analytics checks failed`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
