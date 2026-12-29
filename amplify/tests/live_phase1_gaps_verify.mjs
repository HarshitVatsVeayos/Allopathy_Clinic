// File: amplify/tests/live_phase1_gaps_verify.mjs
// Purpose: Live AppSync + DynamoDB verification for Phase 1 gap fixes across signed-out, cross-clinic, and all 5 roles.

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
  console.error('Set TEST_USER_PASSWORD env var before running live tests.');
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
  const sharedUhid = `P1GAP-${ts}`;

  // 1. Patient Consent, UHID uniqueness, Emergency contact & Edit Demographics
  expectDenied(
    'Patient: create without DPDP consent rejected',
    await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`, {
      p: JSON.stringify({ uhid: `${sharedUhid}-X`, name: 'No Consent', ageYears: 29, sex: 'Male', phone: '9000000101' }),
    }),
  );
  const patARes = await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`, {
    p: JSON.stringify({ uhid: sharedUhid, name: 'Gap Test Pat A', ageYears: 35, sex: 'Female', phone: '9000000111', emergencyContact: '9000000999', consentAccepted: true }),
  });
  expectAllowed('Patient: create with DPDP consent succeeds', patARes);
  const patAId = parseField(patARes, 'createPatientRecord')?.id;

  expectDenied(
    'Patient: duplicate UHID in same clinic rejected',
    await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`, {
      p: JSON.stringify({ uhid: sharedUhid.toLowerCase(), name: 'Dup', ageYears: 30, sex: 'Male', phone: '9000000112', consentAccepted: true }),
    }),
  );
  expectAllowed(
    'Patient: same UHID in clinic-b allowed',
    await gql(tokens['clinic-b'].Doctor, `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`, {
      p: JSON.stringify({ uhid: sharedUhid, name: 'Clinic B Pat', ageYears: 42, sex: 'Male', phone: '9000000222', consentAccepted: true }),
    }),
  );
  expectDenied('Patient Edit: Nurse rejected', await gql(tokens['clinic-a'].Nurse, `mutation($id: ID!, $p: AWSJSON!) { updatePatientRecord(patientId: $id, payloadJson: $p) }`, { id: patAId, p: JSON.stringify({ emergencyContact: '999' }) }));
  expectAllowed('Patient Edit: Receptionist updates emergencyContact', await gql(tokens['clinic-a'].Receptionist, `mutation($id: ID!, $p: AWSJSON!) { updatePatientRecord(patientId: $id, payloadJson: $p) }`, { id: patAId, p: JSON.stringify({ emergencyContact: '9000000888', address: 'Phase 1 Street' }) }));

  // 2. PastHistory (signed-out, cross-clinic, all 5 roles)
  const phPayload = { p: JSON.stringify({ patientId: patAId, category: 'Surgery', description: 'Appendectomy', yearOrDate: '2018' }) };
  const phMut = `mutation($p: AWSJSON!) { addPastHistoryRecord(payloadJson: $p) }`;
  expectDenied('PastHistory: Signed-out rejected', await gql(null, phMut, phPayload));
  expectDenied('PastHistory: Cross-clinic Doctor B rejected', await gql(tokens['clinic-b'].Doctor, phMut, phPayload));
  expectDenied('PastHistory: Admin rejected', await gql(tokens['clinic-a'].Admin, phMut, phPayload));
  expectDenied('PastHistory: Receptionist rejected', await gql(tokens['clinic-a'].Receptionist, phMut, phPayload));
  expectDenied('PastHistory: Pharmacist rejected', await gql(tokens['clinic-a'].Pharmacist, phMut, phPayload));
  expectAllowed('PastHistory: Nurse adds surgery entry', await gql(tokens['clinic-a'].Nurse, phMut, phPayload));
  expectAllowed('PastHistory: Doctor adds past illness entry', await gql(tokens['clinic-a'].Doctor, phMut, { p: JSON.stringify({ patientId: patAId, category: 'PastIllness', description: 'Typhoid fever', yearOrDate: '2021' }) }));

  const histRes = await gql(tokens['clinic-a'].Doctor, `query($id: ID!) { getPatientClinicalHistory(patientId: $id) }`, { id: patAId });
  expectAllowed('PastHistory: getPatientClinicalHistory returns pastHistory', histRes);
  const pastList = parseField(histRes, 'getPatientClinicalHistory')?.pastHistory ?? [];
  record('PastHistory: persisted count == 2', pastList.length === 2, `count=${pastList.length}`);

  // 3. Visit historyNotes persistence
  const draftRes = await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }`, {
    p: JSON.stringify({ patientId: patAId, chiefComplaint: 'Dry cough', historyNotes: 'Onset 4 days ago, worse at night', examinationNotes: 'Chest clear' }),
  });
  expectAllowed('Visit: saveConsultationDraft with historyNotes', draftRes);
  const draftId = parseField(draftRes, 'saveConsultationDraft')?.id;
  const bundleRes = await gql(tokens['clinic-a'].Doctor, `query($id: ID!) { getConsultationBundle(visitId: $id) }`, { id: draftId });
  record('Visit: getConsultationBundle returns historyNotes', parseField(bundleRes, 'getConsultationBundle')?.visit?.historyNotes === 'Onset 4 days ago, worse at night');

  // 4. Clinic timings (opdTimings) + Staff Enable/Disable toggle
  expectAllowed('Admin: updates clinic branchName & opdTimings', await gql(veayosAdmin, `mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }`, {
    p: JSON.stringify({ clinicId: 'clinic-a', name: 'Test Clinic A', branchName: 'Main OPD', opdTimings: 'Mon-Sat 09:00-13:00, 17:00-20:00', defaultConsultFeePaise: 50000, gstRatePct: 0 }),
  }));
  const settingsRes = await gql(tokens['clinic-a'].Doctor, `query { getClinicSettings }`);
  const settings = parseField(settingsRes, 'getClinicSettings');
  record('Clinic: opdTimings & branchName persisted', settings?.opdTimings === 'Mon-Sat 09:00-13:00, 17:00-20:00' && settings?.branchName === 'Main OPD');

  const tmpStaffRes = await gql(veayosAdmin, `mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }`, {
    p: JSON.stringify({ clinicId: 'clinic-a', name: 'Temp Receptionist', email: `temp-rec-${ts}@clinic-a.veayos.test`, role: 'Receptionist', provisionCognito: false }),
  });
  expectAllowed('Staff: Admin creates temp staff', tmpStaffRes);
  const tmpStaffId = parseField(tmpStaffRes, 'createClinicStaff')?.id;
  if (tmpStaffId) {
    const disRes = await gql(veayosAdmin, `mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }`, { id: tmpStaffId, p: JSON.stringify({ isActive: false, syncCognito: false }) });
    expectAllowed('Staff: Admin disables staff (isActive=false)', disRes);
    record('Staff: isActive persisted false', parseField(disRes, 'updateClinicStaff')?.isActive === false);
    const enRes = await gql(veayosAdmin, `mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }`, { id: tmpStaffId, p: JSON.stringify({ isActive: true, syncCognito: false }) });
    expectAllowed('Staff: Admin re-enables staff (isActive=true)', enRes);
  }

  // 5. Appointment reschedule, cancel, and queue check-in rules (all 5 roles, cross-clinic, signed-out)
  const ap1Res = await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { createAppointmentRecord(payloadJson: $p) }`, {
    p: JSON.stringify({ patientId: patAId, doctorId: 'doc-a', scheduledAt: '2026-12-30T10:00:00+05:30', slotMinutes: 15, reason: 'OPD Visit' }),
  });
  const ap2Res = await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { createAppointmentRecord(payloadJson: $p) }`, {
    p: JSON.stringify({ patientId: patAId, doctorId: 'doc-a', scheduledAt: '2026-12-30T11:00:00+05:30', slotMinutes: 15, reason: 'Cancelled Visit' }),
  });
  expectAllowed('Appointment: created appt1 & appt2', ap1Res);
  const ap1Id = parseField(ap1Res, 'createAppointmentRecord')?.id;
  const ap2Id = parseField(ap2Res, 'createAppointmentRecord')?.id;

  const reschMut = `mutation($id: ID!, $at: String!, $m: Int, $r: String) { rescheduleAppointment(appointmentId: $id, scheduledAt: $at, slotMinutes: $m, reason: $r) }`;
  const cancelMut = `mutation($id: ID!, $r: String) { cancelAppointment(appointmentId: $id, reason: $r) }`;
  expectDenied('Reschedule: Signed-out rejected', await gql(null, reschMut, { id: ap1Id, at: '2026-12-30T10:30:00+05:30' }));
  expectDenied('Reschedule: Cross-clinic Receptionist B rejected', await gql(tokens['clinic-b'].Receptionist, reschMut, { id: ap1Id, at: '2026-12-30T10:30:00+05:30' }));
  expectDenied('Reschedule: Admin rejected', await gql(veayosAdmin, reschMut, { id: ap1Id, at: '2026-12-30T10:30:00+05:30' }));
  expectDenied('Reschedule: Nurse rejected', await gql(tokens['clinic-a'].Nurse, reschMut, { id: ap1Id, at: '2026-12-30T10:30:00+05:30' }));
  expectDenied('Reschedule: Pharmacist rejected', await gql(tokens['clinic-a'].Pharmacist, reschMut, { id: ap1Id, at: '2026-12-30T10:30:00+05:30' }));
  expectAllowed('Reschedule: Doctor reschedules appt1', await gql(tokens['clinic-a'].Doctor, reschMut, { id: ap1Id, at: '2026-12-30T10:45:00+05:30', m: 20, r: 'Doctor slot adjusted' }));

  expectDenied('Cancel: Signed-out rejected', await gql(null, cancelMut, { id: ap2Id, r: 'No' }));
  expectDenied('Cancel: Cross-clinic Doctor B rejected', await gql(tokens['clinic-b'].Doctor, cancelMut, { id: ap2Id, r: 'Hack' }));
  expectDenied('Cancel: Nurse rejected', await gql(tokens['clinic-a'].Nurse, cancelMut, { id: ap2Id, r: 'No' }));
  expectDenied('Cancel: Pharmacist rejected', await gql(tokens['clinic-a'].Pharmacist, cancelMut, { id: ap2Id, r: 'No' }));
  expectDenied('Cancel: Admin rejected', await gql(veayosAdmin, cancelMut, { id: ap2Id, r: 'No' }));
  expectAllowed('Cancel: Receptionist cancels appt2', await gql(tokens['clinic-a'].Receptionist, cancelMut, { id: ap2Id, r: 'Patient requested cancel' }));
  expectDenied('Queue: Check-in of cancelled appt2 rejected', await gql(tokens['clinic-a'].Receptionist, `mutation($p: ID!, $d: String!, $a: ID) { createQueueToken(patientId: $p, doctorId: $d, appointmentId: $a) }`, { p: patAId, d: 'doc-a', a: ap2Id }));
  expectAllowed('Queue: Check-in of rescheduled appt1 allowed', await gql(tokens['clinic-a'].Receptionist, `mutation($p: ID!, $d: String!, $a: ID) { createQueueToken(patientId: $p, doctorId: $d, appointmentId: $a) }`, { p: patAId, d: 'doc-a', a: ap1Id }));

  // 6. Reports (signed-out, cross-clinic, all 5 roles, zero PII)
  const repQuery = `query($c: String, $f: String, $t: String) { getClinicReports(clinicId: $c, fromDate: $f, toDate: $t) }`;
  expectDenied('Reports: Signed-out rejected', await gql(null, repQuery, {}));
  expectDenied('Reports: Receptionist rejected', await gql(tokens['clinic-a'].Receptionist, repQuery, {}));
  expectDenied('Reports: Nurse rejected', await gql(tokens['clinic-a'].Nurse, repQuery, {}));
  expectDenied('Reports: Pharmacist rejected', await gql(tokens['clinic-a'].Pharmacist, repQuery, {}));
  expectDenied('Reports: Cross-clinic Doctor A asking for clinic-b rejected', await gql(tokens['clinic-a'].Doctor, repQuery, { c: 'clinic-b' }));
  const docRep = await gql(tokens['clinic-a'].Doctor, repQuery, {});
  expectAllowed('Reports: Doctor reads own clinic report', docRep);
  const admRep = await gql(veayosAdmin, repQuery, { c: 'clinic-a' });
  expectAllowed('Reports: Admin reads Clinic A report', admRep);
  const repBody = JSON.stringify(parseField(admRep, 'getClinicReports'));
  record('Reports: zero PII in payload & integer paise included', !repBody.includes('9000000') && !repBody.includes('Gap Test Pat') && repBody.includes('billedPaise'));

  // 7. Backup status (signed-out, all 5 roles, live PITR)
  const bkpQuery = `query { getBackupStatus }`;
  expectDenied('Backups: Signed-out rejected', await gql(null, bkpQuery));
  expectDenied('Backups: Doctor rejected', await gql(tokens['clinic-a'].Doctor, bkpQuery));
  expectDenied('Backups: Receptionist rejected', await gql(tokens['clinic-a'].Receptionist, bkpQuery));
  expectDenied('Backups: Nurse rejected', await gql(tokens['clinic-a'].Nurse, bkpQuery));
  expectDenied('Backups: Pharmacist rejected', await gql(tokens['clinic-a'].Pharmacist, bkpQuery));
  const bkpRes = await gql(veayosAdmin, bkpQuery);
  expectAllowed('Backups: Admin reads live PITR status', bkpRes);
  const bkp = parseField(bkpRes, 'getBackupStatus');
  record('Backups: DynamoDB PITR ENABLED across all 24 model tables', bkp?.allPitrEnabled === true && bkp?.pitrEnabledCount >= 24 && bkp?.pitrEnabledCount === bkp?.pitrTotalChecked, `${bkp?.pitrEnabledCount}/${bkp?.pitrTotalChecked}`);

  const failed = results.filter((r) => !r.passed).length;
  console.log(`\nSummary: ${results.length - failed}/${results.length} passed, ${failed} failed.`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
