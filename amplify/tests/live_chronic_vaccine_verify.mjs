// File: amplify/tests/live_chronic_vaccine_verify.mjs
// Purpose: Live Cognito + AppSync + DynamoDB verification for Diabetes/BP follow-ups & Doctor-approved clinic vaccines.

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
  throw new Error('Set TEST_USER_PASSWORD before running live_chronic_vaccine_verify.mjs.');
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
  record(name, allowed, allowed ? 'Allowed' : `UNEXPECTED DENY: ${JSON.stringify(res.json?.errors ?? res.json)}`);
  return allowed;
}

async function main() {
  const roles = ['Admin', 'Doctor', 'Receptionist', 'Nurse', 'Pharmacist'];
  const tokens = { 'clinic-a': {}, 'clinic-b': {} };
  for (const clinic of ['clinic-a', 'clinic-b']) {
    for (const role of roles) {
      tokens[clinic][role] = await signIn(`${role.toLowerCase()}@${clinic}.veayos.test`);
    }
  }
  const veayosAdmin = await signIn('admin@veayos.test');
  const ts = Date.now();

  // Pick/create fake patient in Clinic A with DPDP consent
  const patRes = await gql(
    tokens['clinic-a'].Receptionist,
    `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`,
    {
      p: JSON.stringify({
        uhid: `CARE-A-${ts}`,
        name: `Care Live Pat ${ts}`,
        ageYears: 52,
        sex: 'Female',
        phone: '9000000912',
        consentAccepted: true,
      }),
    },
  );
  expectAllowed('Patient: create Clinic A test patient with DPDP consent', patRes);
  const patAId = parseField(patRes, 'createPatientRecord')?.id;
  assert.ok(patAId);

  // Record 2 Vitals readings (BP + Sugar)
  const vMut = `mutation($p: AWSJSON!) { recordVitalsRecord(payloadJson: $p) }`;
  expectAllowed('Vitals #1: Nurse records BP+Sugar', await gql(tokens['clinic-a'].Nurse, vMut, { p: JSON.stringify({ patientId: patAId, bpSystolic: 146, bpDiastolic: 90, bloodSugarMgDl: 185, sugarType: 'Fasting' }) }));
  expectAllowed('Vitals #2: Nurse records follow-up BP+Sugar', await gql(tokens['clinic-a'].Nurse, vMut, { p: JSON.stringify({ patientId: patAId, bpSystolic: 132, bpDiastolic: 82, bloodSugarMgDl: 158, sugarType: 'Fasting' }) }));

  // 1. Chronic Diabetes/BP Follow-up RBAC & cross-clinic checks
  const savePlanMut = `mutation($p: AWSJSON!) { saveChronicFollowUpPlan(payloadJson: $p) }`;
  const summaryQ = `query($p: ID!) { getChronicCarePatientSummary(patientId: $p) }`;
  const overdueQ = `query($pg: String, $f: String) { listChronicOverdueFollowUps(program: $pg, filter: $f) }`;

  expectDenied('Chronic: Signed-out summary rejected', await gql(null, summaryQ, { p: patAId }));
  expectDenied('Chronic: Signed-out overdue list rejected', await gql(null, overdueQ, {}));
  for (const [label, tok] of [
    ['Admin', veayosAdmin],
    ['Receptionist', tokens['clinic-a'].Receptionist],
    ['Pharmacist', tokens['clinic-a'].Pharmacist],
    ['Doctor B', tokens['clinic-b'].Doctor],
    ['Nurse B', tokens['clinic-b'].Nurse],
  ]) {
    expectDenied(`Chronic: ${label} cannot save plan`, await gql(tok, savePlanMut, { p: JSON.stringify({ patientId: patAId, program: 'Both', nextReviewDate: '2026-12-01' }) }));
    expectDenied(`Chronic: ${label} cannot read summary`, await gql(tok, summaryQ, { p: patAId }));
  }
  expectDenied('Chronic: Admin cannot list overdue', await gql(veayosAdmin, overdueQ, {}));
  expectDenied('Chronic: Receptionist cannot list overdue', await gql(tokens['clinic-a'].Receptionist, overdueQ, {}));
  expectDenied('Chronic: Pharmacist cannot list overdue', await gql(tokens['clinic-a'].Pharmacist, overdueQ, {}));

  expectDenied(
    'Chronic: Nurse cannot set clinical targetNote',
    await gql(tokens['clinic-a'].Nurse, savePlanMut, { p: JSON.stringify({ patientId: patAId, program: 'Diabetes', nextReviewDate: '2026-12-01', targetNote: 'Target' }) }),
  );

  const planRes = await gql(
    tokens['clinic-a'].Doctor,
    savePlanMut,
    { p: JSON.stringify({ patientId: patAId, program: 'Both', nextReviewDate: '2026-12-01', targetNote: `Doctor note ${ts}` }) },
  );
  expectAllowed('Chronic: Doctor creates Diabetes+BP overdue plan', planRes);
  const plan = parseField(planRes, 'saveChronicFollowUpPlan');
  record('Chronic: overdue computed against nextReviewDate', plan?.isOverdue === true && plan?.daysOverdue > 0, `days=${plan?.daysOverdue}`);

  const nurseSum = await gql(tokens['clinic-a'].Nurse, summaryQ, { p: patAId });
  expectAllowed('Chronic: Nurse reads summary with readings', nurseSum);
  const sumData = parseField(nurseSum, 'getChronicCarePatientSummary');
  record(
    'Chronic: Nurse sees masked PII & chronological readings',
    sumData?.patient?.phone === '••••••0912' && (sumData?.vitals?.length ?? 0) === 2,
    `vitals=${sumData?.vitals?.length}`,
  );

  const ovRes = await gql(tokens['clinic-a'].Nurse, overdueQ, { pg: 'All', f: 'Overdue' });
  expectAllowed('Chronic: Nurse lists Clinic A overdue follow-ups', ovRes);
  const ovList = parseField(ovRes, 'listChronicOverdueFollowUps') ?? [];
  record('Chronic: Newly created overdue patient appears in overdue list', ovList.some((x) => x.patientId === patAId && x.patientPhoneMasked === '••••••0912'));

  // 2. Clinic Vaccine Schedule & Doctor Approval RBAC
  const listSchedQ = `query { listClinicVaccineSchedule }`;
  const saveSchedMut = `mutation($p: AWSJSON!) { saveClinicVaccineScheduleItem(payloadJson: $p) }`;
  const approveSchedMut = `mutation($id: ID!, $d: String) { approveClinicVaccineScheduleItem(scheduleId: $id, decision: $d) }`;
  const recVaxMut = `mutation($p: AWSJSON!) { recordPatientVaccination(payloadJson: $p) }`;
  const listVaxQ = `query($p: ID) { listClinicPatientVaccinations(patientId: $p) }`;

  expectDenied('Vaccine: Signed-out list schedule rejected', await gql(null, listSchedQ));
  for (const [label, tok] of [
    ['Admin', veayosAdmin],
    ['Receptionist', tokens['clinic-a'].Receptionist],
    ['Pharmacist', tokens['clinic-a'].Pharmacist],
  ]) {
    expectDenied(`Vaccine: ${label} cannot edit schedule`, await gql(tok, saveSchedMut, { p: JSON.stringify({ vaccineName: `Denied-${label}`, doseLabel: 'D1' }) }));
    expectDenied(`Vaccine: ${label} cannot list patient vaccinations`, await gql(tok, listVaxQ, { p: patAId }));
  }

  const schedDraftRes = await gql(tokens['clinic-a'].Nurse, saveSchedMut, {
    p: JSON.stringify({ vaccineName: `ClinicVax-${ts}`, doseLabel: 'Dose 1', scheduleNote: 'Clinic editable item TEST' }),
  });
  expectAllowed('Vaccine: Nurse creates editable clinic schedule item (Draft)', schedDraftRes);
  const schedDraft = parseField(schedDraftRes, 'saveClinicVaccineScheduleItem');
  record('Vaccine: New item starts Draft awaiting Doctor approval', schedDraft?.status === 'Draft');

  expectDenied(
    'Vaccine: Nurse cannot assign unapproved Draft schedule to patient',
    await gql(tokens['clinic-a'].Nurse, recVaxMut, { p: JSON.stringify({ patientId: patAId, scheduleItemId: schedDraft.id, dueDate: '2026-12-20' }) }),
  );
  expectDenied(
    'Vaccine: Nurse cannot approve schedule',
    await gql(tokens['clinic-a'].Nurse, approveSchedMut, { id: schedDraft.id, d: 'Approved' }),
  );
  expectDenied(
    'Vaccine: Clinic B Doctor cannot approve Clinic A schedule',
    await gql(tokens['clinic-b'].Doctor, approveSchedMut, { id: schedDraft.id, d: 'Approved' }),
  );

  const approvedRes = await gql(tokens['clinic-a'].Doctor, approveSchedMut, { id: schedDraft.id, d: 'Approved' });
  expectAllowed('Vaccine: Clinic A Doctor approves clinic schedule item', approvedRes);
  const schedApp = parseField(approvedRes, 'approveClinicVaccineScheduleItem');
  record('Vaccine: Status persisted Approved', schedApp?.status === 'Approved');

  expectDenied(
    'Vaccine: Future givenDate rejected',
    await gql(tokens['clinic-a'].Nurse, recVaxMut, { p: JSON.stringify({ patientId: patAId, scheduleItemId: schedDraft.id, dueDate: '2026-12-20', givenDate: '2099-01-01' }) }),
  );

  const vaxDueRes = await gql(tokens['clinic-a'].Nurse, recVaxMut, {
    p: JSON.stringify({ patientId: patAId, scheduleItemId: schedDraft.id, dueDate: '2026-12-20' }),
  });
  expectAllowed('Vaccine: Nurse assigns Approved vaccine with due date', vaxDueRes);
  const vaxDue = parseField(vaxDueRes, 'recordPatientVaccination');
  record('Vaccine: Overdue dueDate flagged Overdue', vaxDue?.computedStatus === 'Overdue', `status=${vaxDue?.computedStatus}`);

  const vaxGivenRes = await gql(tokens['clinic-a'].Doctor, recVaxMut, {
    p: JSON.stringify({ vaccinationId: vaxDue.id, patientId: patAId, dueDate: '2026-12-20', givenDate: '2026-12-30', lotOrBatch: 'LOT-LIVE-1' }),
  });
  expectAllowed('Vaccine: Doctor records givenDate on vaccination', vaxGivenRes);
  const vaxGiven = parseField(vaxGivenRes, 'recordPatientVaccination');
  record('Vaccine: Updated record status is Given', vaxGiven?.computedStatus === 'Given');

  expectDenied(
    'Vaccine: Cross-clinic Doctor B cannot read Clinic A patient vaccinations',
    await gql(tokens['clinic-b'].Doctor, listVaxQ, { p: patAId }),
  );

  // Audit log zero-PII check
  const auditRes = await gql(veayosAdmin, `query($c: String) { listClinicAuditLogs(clinicId: $c) }`, { c: 'clinic-a' });
  expectAllowed('AuditLog: VEAYOS Admin lists Clinic A logs', auditRes);
  const logs = parseField(auditRes, 'listClinicAuditLogs') ?? [];
  const hasChronic = logs.some((l) => l.action === 'saveChronicFollowUpPlan' && l.outcome === 'Allowed');
  const hasApprove = logs.some((l) => l.action === 'approveClinicVaccineScheduleItem' && l.outcome === 'Allowed');
  const rawLogs = JSON.stringify(logs);
  record(
    'AuditLog: Chronic & Vaccine operations logged with zero PII',
    hasChronic && hasApprove && !rawLogs.includes('9000000912') && !rawLogs.includes(`Care Live Pat ${ts}`),
    `chronic=${hasChronic}, approve=${hasApprove}`,
  );

  const failed = results.filter((r) => !r.passed).length;
  console.log(`\nSummary: ${results.length - failed}/${results.length} passed, ${failed} failed.`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
