// File: amplify/tests/live_queue_modes_verify.mjs
// Purpose: Live end-to-end AWS test for ReceptionLed vs DoctorLed queue modes, queue preservation across mode switch, Doctor adding/disabling Receptionist & Pharmacist, Receptionist restrictions, and finalised-only Print Rx.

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
  console.error('Set TEST_USER_PASSWORD env var before running live_queue_modes_verify.mjs.');
  process.exit(1);
}

async function signIn(email, password = PASSWORD) {
  const res = await fetch(`https://cognito-idp.${REGION}.amazonaws.com/`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/x-amz-json-1.1',
      'X-Amz-Target': 'AWSCognitoIdentityProviderService.InitiateAuth',
    },
    body: JSON.stringify({
      AuthFlow: 'USER_PASSWORD_AUTH',
      ClientId: CLIENT_ID,
      AuthParameters: { USERNAME: email, PASSWORD: password },
    }),
  });
  const data = await res.json();
  if (!res.ok || !data.AuthenticationResult?.AccessToken) {
    throw new Error(`Cognito login failed: ${data.__type || data.message || res.status}`);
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
  record(name, denied, denied ? 'Rejected' : 'UNEXPECTED ALLOW');
}

function expectAllowed(name, res) {
  const allowed = res.ok && !res.json?.errors?.length;
  record(name, allowed, allowed ? 'Allowed' : `DENIED: ${JSON.stringify(res.json?.errors ?? res.json)}`);
  return allowed;
}

async function main() {
  const ts = Date.now();
  const platformToken = await signIn('admin@veayos.test');
  const docToken = await signIn('doctor@clinic-a.veayos.test');
  const recToken = await signIn('receptionist@clinic-a.veayos.test');
  const pharmToken = await signIn('pharmacist@clinic-a.veayos.test');

  // 1. Mode permissions: Receptionist and Pharmacist blocked; PlatformAdmin & Doctor allowed
  expectDenied(
    'Receptionist cannot change queue mode',
    await gql(recToken, 'mutation($m: String!) { setClinicQueueMode(queueOwnershipMode: $m) }', { m: 'DoctorLed' }),
  );
  expectDenied(
    'Pharmacist cannot change queue mode',
    await gql(pharmToken, 'mutation($m: String!) { setClinicQueueMode(queueOwnershipMode: $m) }', { m: 'DoctorLed' }),
  );
  expectDenied(
    'Doctor cannot change Clinic B queue mode',
    await gql(docToken, 'mutation($m: String!, $c: String) { setClinicQueueMode(queueOwnershipMode: $m, clinicId: $c) }', { m: 'DoctorLed', c: 'clinic-b' }),
  );
  expectAllowed(
    'PlatformAdmin sets clinic-a ReceptionLed explicitly',
    await gql(platformToken, 'mutation($m: String!, $c: String) { setClinicQueueMode(queueOwnershipMode: $m, clinicId: $c) }', { m: 'ReceptionLed', c: 'clinic-a' }),
  );

  // 2. ReceptionLed workflow: Receptionist registers, checks in, issues token, records vitals, bills
  const patRecRes = await gql(recToken, 'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }', {
    p: JSON.stringify({
      uhid: `MOD-R-${ts}`,
      name: `Mode Rec Pat ${ts}`,
      ageYears: 29,
      sex: 'Female',
      phone: '9811111111',
      consentAccepted: true,
    }),
  });
  expectAllowed('ReceptionLed: Receptionist registers patient', patRecRes);
  const recPatId = parseField(patRecRes, 'createPatientRecord').id;

  expectAllowed(
    'ReceptionLed: Receptionist issues queue token',
    await gql(recToken, 'mutation($p: ID!, $d: String!) { createQueueToken(patientId: $p, doctorId: $d) }', {
      p: recPatId,
      d: 'clinic-doctor',
    }),
  );
  expectAllowed(
    'ReceptionLed: Receptionist records vitals',
    await gql(recToken, 'mutation($p: AWSJSON!) { recordVitalsRecord(payloadJson: $p) }', {
      p: JSON.stringify({ patientId: recPatId, bpSystolic: 118, bpDiastolic: 76, pulseBpm: 72, tempF: 98.4 }),
    }),
  );
  expectAllowed(
    'ReceptionLed: Receptionist bills patient',
    await gql(recToken, 'mutation($p: AWSJSON!) { createOrPayBill(payloadJson: $p) }', {
      p: JSON.stringify({ patientId: recPatId, items: [{ description: 'OPD Consult', qty: 1, unitPricePaise: 50000, discountPaise: 0, gstPct: 0 }] }),
    }),
  );

  const qBeforeRes = await gql(recToken, 'query { listClinicQueueEntries }');
  expectAllowed('Receptionist reads queue in ReceptionLed mode', qBeforeRes);
  const qCountBefore = (parseField(qBeforeRes, 'listClinicQueueEntries') ?? []).length;

  // 3. Switch clinic-a to DoctorLed -> today's queue preserved & Receptionist still opens queue without error!
  expectAllowed(
    'Doctor switches clinic-a to DoctorLed mode',
    await gql(docToken, 'mutation($m: String!) { setClinicQueueMode(queueOwnershipMode: $m) }', { m: 'DoctorLed' }),
  );
  const qRecInDoctorMode = await gql(recToken, 'query { listClinicQueueEntries }');
  expectAllowed('DoctorLed: Receptionist opens queue with zero permission error', qRecInDoctorMode);
  const recQueueAfter = parseField(qRecInDoctorMode, 'listClinicQueueEntries') ?? [];
  record(
    'Switching mode keeps today queue intact',
    recQueueAfter.some((q) => q.patientId === recPatId) && recQueueAfter.length >= qCountBefore,
    `count=${recQueueAfter.length}`,
  );

  // 4. DoctorLed workflow: Doctor does everything alone (register, appoint/check-in, token, vitals, consult & sign Rx, bill)
  const patDocRes = await gql(docToken, 'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }', {
    p: JSON.stringify({
      uhid: `MOD-D-${ts}`,
      name: `Mode Doc Pat ${ts}`,
      ageYears: 41,
      sex: 'Male',
      phone: '9822222222',
      consentAccepted: true,
    }),
  });
  expectAllowed('DoctorLed: Doctor registers patient alone', patDocRes);
  const docPatId = parseField(patDocRes, 'createPatientRecord').id;

  const apptDocRes = await gql(docToken, 'mutation($p: AWSJSON!) { createAppointmentRecord(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: docPatId,
      doctorId: 'clinic-doctor',
      scheduledAt: '2026-12-31T14:00:00Z',
      reason: 'DoctorLed test',
    }),
  });
  expectAllowed('DoctorLed: Doctor books appointment alone', apptDocRes);
  const apptId = parseField(apptDocRes, 'createAppointmentRecord').id;

  expectAllowed(
    'DoctorLed: Doctor checks in appointment & issues token alone',
    await gql(docToken, 'mutation($p: ID!, $d: String!, $a: ID) { createQueueToken(patientId: $p, doctorId: $d, appointmentId: $a) }', {
      p: docPatId,
      d: 'clinic-doctor',
      a: apptId,
    }),
  );
  expectAllowed(
    'DoctorLed: Doctor creates bill alone',
    await gql(docToken, 'mutation($p: AWSJSON!) { createOrPayBill(payloadJson: $p) }', {
      p: JSON.stringify({ patientId: docPatId, items: [{ description: 'DoctorLed Consult', qty: 1, unitPricePaise: 50000, discountPaise: 0, gstPct: 0 }] }),
    }),
  );

  // Create Signed Rx + Private Note + Draft Rx -> verify Reception Print Rx / Records hides diagnosis & Draft/PrivateNote!
  const draftVisRes = await gql(docToken, 'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: docPatId,
      chiefComplaint: 'Fever',
      diagnosisText: 'Viral Fever TEST',
      icd10Code: 'B34.9',
      privateNoteText: 'PRIVATE DOCTOR ONLY NOTE',
      advice: 'Rest & fluids',
    }),
  });
  expectAllowed('Doctor saves consultation draft', draftVisRes);
  const visitId = parseField(draftVisRes, 'saveConsultationDraft').id;
  const rxDraftRes = await gql(docToken, 'mutation($p: AWSJSON!) { createPrescriptionDraft(payloadJson: $p) }', {
    p: JSON.stringify({
      visitId,
      patientId: docPatId,
      items: [{ medicineId: 'm1', medicineName: 'Paracetamol 500mg', genericName: 'Paracetamol', drugClass: 'Analgesic', dose: '1 tab', frequency: '1-0-1', durationDays: 3, quantity: 6 }],
    }),
  });
  expectAllowed('Doctor creates Rx draft', rxDraftRes);
  const rxId = parseField(rxDraftRes, 'createPrescriptionDraft').id;

  expectDenied('Receptionist blocked from printing unfinalised Draft Rx', await gql(recToken, 'mutation($t: String!, $id: ID!) { recordPrintAuditEvent(resourceType: $t, resourceId: $id) }', {
    t: 'Prescription',
    id: rxId,
  }));

  expectAllowed(
    'Doctor finalises/signs Rx and Visit',
    await gql(docToken, 'mutation($id: ID!) { signPrescription(prescriptionId: $id) }', { id: rxId }),
  );
  expectAllowed(
    'Doctor signs visit record',
    await gql(docToken, 'mutation($id: ID!) { signVisit(visitId: $id) }', { id: visitId }),
  );

  // Receptionist Print Rx & Records check
  const recPrintListRes = await gql(recToken, 'query { listPrintableFinalisedItems }');
  expectAllowed('Receptionist calls listPrintableFinalisedItems', recPrintListRes);
  const recPrintData = parseField(recPrintListRes, 'listPrintableFinalisedItems');
  const foundSigned = recPrintData?.prescriptions?.find((r) => r.prescriptionId === rxId);
  const noPrivateOrDiag =
    !JSON.stringify(recPrintData).includes('PRIVATE DOCTOR ONLY NOTE') &&
    (!foundSigned || (foundSigned.diagnosisText === '' && foundSigned.icd10Code === ''));
  record('Receptionist Print Rx hides diagnosis and private notes', Boolean(foundSigned && noPrivateOrDiag));

  expectAllowed(
    'Receptionist logs print of finalised Rx',
    await gql(recToken, 'mutation($t: String!, $id: ID!, $d: String) { recordPrintAuditEvent(resourceType: $t, resourceId: $id, actionDetail: $d) }', {
      t: 'Prescription',
      id: rxId,
      d: 'Live A4 EN',
    }),
  );

  // Receptionist stays blocked from diagnosis/notes/Rx editing
  expectDenied('Receptionist blocked from consultation bundle', await gql(recToken, 'query($v: ID!) { getConsultationBundle(visitId: $v) }', { v: visitId }));
  expectDenied('Receptionist blocked from creating Rx draft', await gql(recToken, 'mutation($p: AWSJSON!) { createPrescriptionDraft(payloadJson: $p) }', {
    p: JSON.stringify({ visitId, patientId: docPatId, items: [] }),
  }));

  // 5. Doctor adds and disables own Receptionist & Pharmacist accounts
  const newRecEmail = `doc-rec-${ts}@veayos-synth.test`;
  const newPharmEmail = `doc-pharm-${ts}@veayos-synth.test`;
  const createRecRes = await gql(docToken, 'mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: 'clinic-a',
      name: `Added Rec ${ts}`,
      email: newRecEmail,
      role: 'Receptionist',
      provisionCognito: true,
      suppressEmail: true,
      tempPassword: PASSWORD,
    }),
  });
  const createPharmRes = await gql(docToken, 'mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: 'clinic-a',
      name: `Added Pharm ${ts}`,
      email: newPharmEmail,
      role: 'Pharmacist',
      provisionCognito: true,
      suppressEmail: true,
      tempPassword: PASSWORD,
    }),
  });
  expectAllowed('Doctor adds own Receptionist account', createRecRes);
  expectAllowed('Doctor adds own Pharmacist account', createPharmRes);
  const newRecId = parseField(createRecRes, 'createClinicStaff').id;
  const newPharmId = parseField(createPharmRes, 'createClinicStaff').id;

  expectAllowed(
    'Doctor disables own Receptionist account',
    await gql(docToken, 'mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }', {
      id: newRecId,
      p: JSON.stringify({ isActive: false }),
    }),
  );
  expectAllowed(
    'Doctor disables own Pharmacist account',
    await gql(docToken, 'mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }', {
      id: newPharmId,
      p: JSON.stringify({ isActive: false }),
    }),
  );

  // Disabled Receptionist token cannot access clinic API
  // Note: wait briefly isn't needed for Cognito AdminDisableUser on new signIn -> initiating auth fails
  let disabledBlocked = false;
  try {
    await signIn(newRecEmail, PASSWORD);
  } catch {
    disabledBlocked = true;
  }
  record('Disabled Receptionist Cognito login blocked immediately', disabledBlocked);

  // Restore clinic-a back to default ReceptionLed mode cleanly
  expectAllowed(
    'Doctor restores clinic-a to ReceptionLed mode',
    await gql(docToken, 'mutation($m: String!) { setClinicQueueMode(queueOwnershipMode: $m) }', { m: 'ReceptionLed' }),
  );

  const failed = results.filter((r) => !r.passed);
  console.log(`\nLive Queue Modes & Print Summary: ${results.length - failed.length}/${results.length} passed, ${failed.length} failed.`);
  if (failed.length > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
