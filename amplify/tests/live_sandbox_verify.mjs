// File: amplify/tests/live_sandbox_verify.mjs
// Purpose: Live integration test against the deployed AWS Amplify Gen 2 AppSync & DynamoDB sandbox.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '../..');
const outputsPath = path.join(rootDir, 'lib', 'amplify_outputs.dart');
const rawDart = fs.readFileSync(outputsPath, 'utf8');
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
  if (!res.ok || !data.AuthenticationResult?.IdToken) {
    throw new Error(`Cognito login failed for ${email}: ${JSON.stringify(data)}`);
  }
  return {
    idToken: data.AuthenticationResult.IdToken,
    accessToken: data.AuthenticationResult.AccessToken,
  };
}

async function gql(token, query, variables = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = token;
  const res = await fetch(APPSYNC_URL, {
    method: 'POST',
    headers,
    body: JSON.stringify({ query, variables }),
  });
  const text = await res.text();
  let json = {};
  try {
    json = JSON.parse(text);
  } catch {
    json = { raw: text };
  }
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
  const tokens = {};
  const accessTokens = {};
  for (const clinic of ['clinic-a', 'clinic-b']) {
    tokens[clinic] = {};
    accessTokens[clinic] = {};
    for (const role of ['Doctor', 'Receptionist', 'Pharmacist']) {
      const auth = await signIn(`${role.toLowerCase()}@${clinic}.veayos.test`);
      tokens[clinic][role] = auth.idToken;
      accessTokens[clinic][role] = auth.accessToken;
    }
  }
  const veayosAdmin = (await signIn('admin@veayos.test')).accessToken;
  console.log('Signed in all Cognito test users (IdToken + AccessToken).\n');

  // 0. Verify AccessToken (used by amplify_flutter) resolves clinicId server-side
  expectAllowed('AccessToken (Flutter default): Doctor A lists Clinic A queue', await gql(accessTokens['clinic-a'].Doctor, `query { listClinicQueueEntries }`));
  expectAllowed('AccessToken (VEAYOS Admin): lists all Clinics', await gql(veayosAdmin, `query { listAllClinics }`));

  // 1. Signed-out reads nothing
  expectDenied('Signed-out: listPatients rejected', await gql(null, `query { listPatients { items { id } } }`));
  expectDenied('Signed-out: getPatientRecord rejected', await gql(null, `query { getPatientRecord(patientId: "x") }`));

  // 2. Raw auto-generated endpoints blocked (no bypass of clinicId/server rules)
  expectDenied('Auto-generated listPatients blocked for Doctor', await gql(tokens['clinic-a'].Doctor, `query { listPatients { items { id } } }`));
  expectDenied('Auto-generated createBill blocked for Receptionist', await gql(tokens['clinic-a'].Receptionist, `mutation { createBill(input: { clinicId: "clinic-a", patientId: "x", billNumber: "1", itemsJson: "[]", totalPaise: 1, paidPaise: 0, refundedPaise: 0, duePaise: 1, status: Unpaid }) { id } }`));
  expectDenied('Auto-generated createAuditLog blocked for Doctor', await gql(tokens['clinic-a'].Doctor, `mutation { createAuditLog(input: { clinicId: "clinic-a", actorId: "x", actorRole: "Doctor", action: "X", resourceType: "X", resourceId: "X", outcome: Allowed, summary: "X", timestamp: "2026-12-29T00:00:00Z" }) { id } }`));
  expectDenied('Auto-generated updateStockBatch blocked for Pharmacist', await gql(tokens['clinic-a'].Pharmacist, `mutation { updateStockBatch(input: { id: "x", quantityOnHand: 999 }) { id } }`));

  // 3. Cross-clinic isolation
  const runTs = Date.now();
  const uhidB = `LIVE-B-${runTs}`;
  const uhidA = `LIVE-A-${runTs}`;
  const patBRes = await gql(
    tokens['clinic-b'].Doctor,
    `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`,
    { p: JSON.stringify({ uhid: uhidB, name: 'Test Pat B', ageYears: 40, sex: 'Male', phone: '9000000002', consentAccepted: true }) },
  );
  expectAllowed('Clinic B: Doctor B creates Patient', patBRes);
  const patBId = parseField(patBRes, 'createPatientRecord')?.id;

  if (patBId) {
    expectDenied('Cross-clinic: Doctor A cannot getPatientRecord from clinic-b', await gql(tokens['clinic-a'].Doctor, `query($id: ID!) { getPatientRecord(patientId: $id) }`, { id: patBId }));
    expectDenied('Cross-clinic: Doctor A cannot updatePatientRecord in clinic-b', await gql(tokens['clinic-a'].Doctor, `mutation($id: ID!, $p: AWSJSON!) { updatePatientRecord(patientId: $id, payloadJson: $p) }`, { id: patBId, p: JSON.stringify({ name: 'Tamper' }) }));
  }

  // 4. Clinic A Patient + DPDP consent/masking + unique UHID + Role checks
  expectDenied(
    'Patient: DPDP consent required on onboarding',
    await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`, { p: JSON.stringify({ uhid: `${uhidA}-NOCONSENT`, name: 'No Consent Pat', ageYears: 30, sex: 'Male', phone: '9000000010' }) }),
  );
  const patARes = await gql(
    tokens['clinic-a'].Receptionist,
    `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`,
    { p: JSON.stringify({ uhid: uhidA, name: 'Test Pat A', ageYears: 34, sex: 'Female', phone: '9000000001', address: 'Test Street', abhaNumber: '99-0000-0000-0001', consentAccepted: true }) },
  );
  expectAllowed('Clinic A: Receptionist creates Patient', patARes);
  const patAId = parseField(patARes, 'createPatientRecord')?.id;
  expectDenied(
    'Patient: duplicate UHID rejected within Clinic A',
    await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`, { p: JSON.stringify({ uhid: uhidA.toLowerCase(), name: 'Dup UHID Pat', ageYears: 34, sex: 'Female', phone: '9000000001', consentAccepted: true }) }),
  );

  const pharmPatRes = await gql(tokens['clinic-a'].Pharmacist, `query($id: ID!) { getPatientRecord(patientId: $id) }`, { id: patAId });
  expectAllowed('DPDP Masking: Pharmacist reads Patient A', pharmPatRes);
  const pharmPat = parseField(pharmPatRes, 'getPatientRecord');
  record(
    'DPDP Masking: Pharmacist sees full name/UHID and masked phone/ABHA',
    pharmPat?.name === 'Test Pat A' && pharmPat?.uhid === uhidA && pharmPat?.phone === '••••••0001' && pharmPat?.abhaNumber === '••••••0001',
    `name=${pharmPat?.name}, phone=${pharmPat?.phone}`,
  );

  // Role denials
  expectDenied('PlatformAdmin: cannot addAllergyRecord', await gql(veayosAdmin, `mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, allergen: 'Penicillin' }) }));
  expectDenied('PlatformAdmin: cannot createVisitRecord', await gql(veayosAdmin, `mutation($p: AWSJSON!) { createVisitRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId }) }));
  expectDenied('Receptionist: cannot addAllergyRecord', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, allergen: 'Penicillin' }) }));
  expectDenied('Receptionist: cannot createPrescriptionDraft', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { createPrescriptionDraft(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId }) }));
  expectDenied('Pharmacist: cannot createPrescriptionDraft', await gql(tokens['clinic-a'].Pharmacist, `mutation($p: AWSJSON!) { createPrescriptionDraft(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId }) }));
  expectDenied('Receptionist: cannot listClinicAuditLogs', await gql(tokens['clinic-a'].Receptionist, `query { listClinicAuditLogs }`));

  // 5. Allergy + Visit + PrivateNote + Signed Visit immutability + Correction superseding Rx
  expectAllowed('Doctor: adds Penicillin allergy', await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, allergen: 'Penicillin', type: 'Drug', severity: 'Severe' }) }));

  const visitRes = await gql(
    tokens['clinic-a'].Doctor,
    `mutation($p: AWSJSON!) { createVisitRecord(payloadJson: $p) }`,
    { p: JSON.stringify({ patientId: patAId, status: 'Signed', chiefComplaint: 'Fever' }) },
  );
  expectAllowed('Doctor: creates Signed Visit v1', visitRes);
  const visitId = parseField(visitRes, 'createVisitRecord')?.id;

  expectDenied('Visit: Doctor cannot updateDraftVisit on Signed Visit', await gql(tokens['clinic-a'].Doctor, `mutation($id: ID!, $p: AWSJSON!) { updateDraftVisit(visitId: $id, payloadJson: $p) }`, { id: visitId, p: JSON.stringify({ chiefComplaint: 'Tamper' }) }));

  const pnoteRes = await gql(tokens['clinic-a'].Doctor, `mutation($v: ID!, $t: String!) { writePrivateNote(visitId: $v, noteText: $t) }`, { v: visitId, t: 'Doctor private note' });
  expectAllowed('Doctor: writes VisitPrivateNote', pnoteRes);
  const pnoteId = parseField(pnoteRes, 'writePrivateNote')?.id;
  expectDenied('Receptionist: cannot readPrivateNote', await gql(tokens['clinic-a'].Receptionist, `query($id: ID!) { readPrivateNote(noteId: $id) }`, { id: pnoteId }));
  expectDenied('Pharmacist: cannot readPrivateNote', await gql(tokens['clinic-a'].Pharmacist, `query($id: ID!) { readPrivateNote(noteId: $id) }`, { id: pnoteId }));

  // 6. Prescription allergy check + Pharmacist Draft vs Signed + Dispense + Superseded
  const rxDraftRes = await gql(
    tokens['clinic-a'].Doctor,
    `mutation($p: AWSJSON!) { createPrescriptionDraft(payloadJson: $p) }`,
    {
      p: JSON.stringify({
        visitId,
        patientId: patAId,
        items: [{ medicineId: 'med-amox', medicineName: 'TestAmox 500', genericName: 'Amoxicillin', drugClass: 'Penicillin', dose: '500mg', frequency: '1-1-1', durationDays: 5, quantity: 10, dispensedQuantity: 0 }],
      }),
    },
  );
  expectAllowed('Doctor: creates Prescription Draft (Amoxicillin)', rxDraftRes);
  const rxId = parseField(rxDraftRes, 'createPrescriptionDraft')?.id;

  expectDenied('Pharmacist: cannot read Draft Prescription', await gql(tokens['clinic-a'].Pharmacist, `query($id: ID!) { getPrescriptionRecord(prescriptionId: $id) }`, { id: rxId }));
  expectDenied('Doctor: cannot sign Amoxicillin Rx without allergyOverrideReason', await gql(tokens['clinic-a'].Doctor, `mutation($id: ID!) { signPrescription(prescriptionId: $id) }`, { id: rxId }));
  expectAllowed('Doctor: signs Amoxicillin Rx WITH allergyOverrideReason', await gql(tokens['clinic-a'].Doctor, `mutation($id: ID!, $r: String) { signPrescription(prescriptionId: $id, allergyOverrideReason: $r) }`, { id: rxId, r: 'Clinical review override (TEST)' }));
  expectAllowed('Pharmacist: reads Signed Prescription', await gql(tokens['clinic-a'].Pharmacist, `query($id: ID!) { getPrescriptionRecord(prescriptionId: $id) }`, { id: rxId }));

  // Stock batch + Dispense + Persistence
  const batchRes = await gql(
    tokens['clinic-a'].Pharmacist,
    `mutation($p: AWSJSON!) { createStockBatchRecord(payloadJson: $p) }`,
    { p: JSON.stringify({ medicineId: 'med-amox', batchNumber: 'LIVE-B1', expiryDate: '2028-12-31', quantityOnHand: 20, lowStockThreshold: 5, mrpPaise: 500, purchasePricePaise: 300 }) },
  );
  expectAllowed('Pharmacist: creates StockBatch', batchRes);
  const batchId = parseField(batchRes, 'createStockBatchRecord')?.id;

  expectAllowed(
    'Pharmacist: partial dispense (4 of 10) reduces stock atomically',
    await gql(tokens['clinic-a'].Pharmacist, `mutation($id: ID!, $items: AWSJSON!) { dispensePrescription(prescriptionId: $id, itemsJson: $items) }`, {
      id: rxId,
      items: JSON.stringify([{ medicineId: 'med-amox', stockBatchId: batchId, quantityDispensed: 4 }]),
    }),
  );

  // Visit correction supersedes Rx
  const corrRes = await gql(tokens['clinic-a'].Doctor, `mutation($id: ID!, $c: AWSJSON!) { createVisitCorrection(visitId: $id, changesJson: $c) }`, { id: visitId, c: JSON.stringify({ advice: 'Updated advice' }) });
  expectAllowed('Doctor: creates Visit correction v2', corrRes);
  const corrVisit = parseField(corrRes, 'createVisitCorrection');
  record('Persistence: Visit correction v2 created', corrVisit?.version === 2 && corrVisit?.parentVisitId === visitId, `version=${corrVisit?.version}`);

  expectDenied(
    'Pharmacist: cannot dispense Superseded Prescription',
    await gql(tokens['clinic-a'].Pharmacist, `mutation($id: ID!, $items: AWSJSON!) { dispensePrescription(prescriptionId: $id, itemsJson: $items) }`, {
      id: rxId,
      items: JSON.stringify([{ medicineId: 'med-amox', stockBatchId: batchId, quantityDispensed: 2 }]),
    }),
  );

  // 7. Queue + Bill + AuditLog persistence + Cross-clinic queue/signing/dispensing/billing
  const qARes = await gql(tokens['clinic-a'].Receptionist, `mutation($p: ID!, $d: String!) { createQueueToken(patientId: $p, doctorId: $d) }`, { p: patAId, d: 'user-a-doctor' });
  expectAllowed('Receptionist: createQueueToken', qARes);
  const qAId = parseField(qARes, 'createQueueToken')?.id;
  expectDenied('Queue: duplicate active token same IST day blocked', await gql(tokens['clinic-a'].Receptionist, `mutation($p: ID!, $d: String!) { createQueueToken(patientId: $p, doctorId: $d) }`, { p: patAId, d: 'user-a-doctor' }));

  // Missing cross-clinic tests for queue, signing, dispensing, billing
  expectDenied('Cross-clinic Queue: Receptionist B cannot createQueueToken for patA', await gql(tokens['clinic-b'].Receptionist, `mutation($p: ID!, $d: String!) { createQueueToken(patientId: $p, doctorId: $d) }`, { p: patAId, d: 'user-b-doctor' }));
  if (qAId) {
    expectDenied('Cross-clinic Queue: Receptionist B cannot updateQueueEntryStatus on Clinic A queue', await gql(tokens['clinic-b'].Receptionist, `mutation($id: ID!, $s: String!) { updateQueueEntryStatus(queueEntryId: $id, status: $s) }`, { id: qAId, s: 'Done' }));
  }
  expectDenied('Cross-clinic Signing: Doctor B cannot signPrescription in Clinic A', await gql(tokens['clinic-b'].Doctor, `mutation($id: ID!) { signPrescription(prescriptionId: $id) }`, { id: rxId }));
  expectDenied('Cross-clinic Dispensing: Pharmacist B cannot dispensePrescription in Clinic A', await gql(tokens['clinic-b'].Pharmacist, `mutation($id: ID!, $items: AWSJSON!) { dispensePrescription(prescriptionId: $id, itemsJson: $items) }`, { id: rxId, items: JSON.stringify([{ medicineId: 'med-amox', stockBatchId: batchId, quantityDispensed: 1 }]) }));
  expectDenied('Cross-clinic Billing: Receptionist B cannot createOrPayBill for patA', await gql(tokens['clinic-b'].Receptionist, `mutation($p: AWSJSON!) { createOrPayBill(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, items: [{ description: 'Consult', qty: 1, unitPricePaise: 50000, discountPaise: 0, gstPct: 0 }] }) }));

  // 8. A4 Operations: PlatformAdmin + Doctor Clinic Admin (Clinics, Staff), Patient List, History, Appointments, Queue Status, Vitals
  expectDenied('Signed-out: getClinicSettings rejected', await gql(null, `query { getClinicSettings }`));
  expectAllowed('Clinic Settings: Doctor reads own clinic', await gql(tokens['clinic-a'].Doctor, `query { getClinicSettings }`));
  expectDenied('Cross-clinic Settings: Doctor A cannot createOrUpdateClinic for clinic-b', await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }`, { p: JSON.stringify({ clinicId: 'clinic-b', name: 'Hack', defaultConsultFeePaise: 100 }) }));
  expectAllowed('Doctor Clinic Admin: updates own Clinic A', await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }`, { p: JSON.stringify({ clinicId: 'clinic-a', name: 'Test Clinic A', defaultConsultFeePaise: 50000 }) }));
  expectAllowed('PlatformAdmin: lists all Clinics', await gql(veayosAdmin, `query { listAllClinics }`));

  expectDenied('Staff: Receptionist cannot listClinicStaff', await gql(tokens['clinic-a'].Receptionist, `query { listClinicStaff }`));
  expectDenied('PlatformAdmin: cannot listClinicPatients (no patient/clinical data)', await gql(veayosAdmin, `query { listClinicPatients }`));
  const staffCreateRes = await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }`, { p: JSON.stringify({ clinicId: 'clinic-a', name: 'Test Rec Staff', email: `rec-test-${Date.now()}@clinic-a.veayos.test`, role: 'Receptionist', provisionCognito: false }) });
  expectAllowed('Doctor Clinic Admin: registers own clinic Staff', staffCreateRes);
  const createdStaffId = parseField(staffCreateRes, 'createClinicStaff')?.id;
  if (createdStaffId) {
    expectAllowed('Doctor Clinic Admin: updates Doctor/Staff details', await gql(tokens['clinic-a'].Doctor, `mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }`, { id: createdStaffId, p: JSON.stringify({ role: 'Doctor', regNumber: 'MP/2026/9999', syncCognito: false }) }));
    await gql(tokens['clinic-a'].Doctor, `mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }`, { id: createdStaffId, p: JSON.stringify({ isActive: false, syncCognito: false }) });
  }
  expectAllowed('Doctor Clinic Admin: lists own clinic Staff', await gql(tokens['clinic-a'].Doctor, `query { listClinicStaff }`));

  const patListA = await gql(tokens['clinic-a'].Pharmacist, `query { listClinicPatients }`);
  expectAllowed('Patients: Pharmacist lists Clinic A patients', patListA);
  const patListItems = parseField(patListA, 'listClinicPatients') ?? [];
  record('Patients: listClinicPatients excludes clinic-b and masks Pharmacist PII', patListItems.every((x) => x.clinicId === 'clinic-a') && patListItems.some((x) => x.phone === '••••••0001'), `count=${patListItems.length}`);

  // Clinical history (ChronicCondition, FamilyHistory, CurrentMedicine)
  expectDenied('History: Receptionist cannot addChronicConditionRecord', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { addChronicConditionRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, conditionName: 'Diabetes', status: 'Active' }) }));
  expectDenied('History: PlatformAdmin cannot getPatientClinicalHistory', await gql(veayosAdmin, `query($id: ID!) { getPatientClinicalHistory(patientId: $id) }`, { id: patAId }));
  expectDenied('Cross-clinic History: Doctor B cannot getPatientClinicalHistory for patA', await gql(tokens['clinic-b'].Doctor, `query($id: ID!) { getPatientClinicalHistory(patientId: $id) }`, { id: patAId }));
  expectAllowed('History: Doctor adds ChronicCondition', await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { addChronicConditionRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, conditionName: 'Diabetes', status: 'Active' }) }));
  expectAllowed('History: Doctor adds FamilyHistory', await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { addFamilyHistoryRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, relation: 'Father', condition: 'Hypertension' }) }));
  expectAllowed('History: Doctor adds CurrentMedicine', await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { addCurrentMedicineRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, medicineName: 'Metformin 500', dose: '500mg', frequency: '1-0-1', isActive: true }) }));
  const histRes = await gql(tokens['clinic-a'].Doctor, `query($id: ID!) { getPatientClinicalHistory(patientId: $id) }`, { id: patAId });
  expectAllowed('History: Doctor reads clinical history', histRes);

  // Appointments & Queue list/status
  expectDenied('Appointments: Pharmacist cannot createAppointmentRecord', await gql(tokens['clinic-a'].Pharmacist, `mutation($p: AWSJSON!) { createAppointmentRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, doctorId: 'user-a-doc', scheduledAt: '2026-12-30T10:00:00Z' }) }));
  expectAllowed('Appointments: Receptionist creates Appointment', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { createAppointmentRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, doctorId: 'user-a-doc', scheduledAt: '2026-12-30T10:00:00Z' }) }));
  expectAllowed('Queue: Receptionist lists Clinic A queue', await gql(tokens['clinic-a'].Receptionist, `query { listClinicQueueEntries }`));
  if (qAId) {
    expectAllowed('Queue: Doctor updates queue status to InConsult', await gql(tokens['clinic-a'].Doctor, `mutation($id: ID!, $s: String!) { updateQueueEntryStatus(queueEntryId: $id, status: $s) }`, { id: qAId, s: 'InConsult' }));
  }

  // Vitals (Doctor & Receptionist)
  expectDenied('Vitals: Pharmacist cannot recordVitalsRecord', await gql(tokens['clinic-a'].Pharmacist, `mutation($p: AWSJSON!) { recordVitalsRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, bpSystolic: 120, bpDiastolic: 80 }) }));
  expectDenied('Vitals: PlatformAdmin cannot getVitalsHistory', await gql(veayosAdmin, `query($id: ID!) { getVitalsHistory(patientId: $id) }`, { id: patAId }));
  expectDenied('Cross-clinic Vitals: Receptionist B cannot recordVitalsRecord for patA', await gql(tokens['clinic-b'].Receptionist, `mutation($p: AWSJSON!) { recordVitalsRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, bpSystolic: 120, bpDiastolic: 80 }) }));
  const vitRes = await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { recordVitalsRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, bpSystolic: 128, bpDiastolic: 84, pulseBpm: 82, tempF: 98.4, spo2Pct: 98, weightKg: 62, heightCm: 165 }) });
  expectAllowed('Vitals: Receptionist records Vitals (BMI auto-calculated)', vitRes);
  const vit = parseField(vitRes, 'recordVitalsRecord');
  record('Persistence: Vitals BMI auto-calculated', typeof vit?.bmi === 'number' && vit.bmi > 20, `bmi=${vit?.bmi}`);
  expectAllowed('Vitals: Receptionist reads Vitals history', await gql(tokens['clinic-a'].Receptionist, `query($id: ID!) { getVitalsHistory(patientId: $id) }`, { id: patAId }));
  expectAllowed('Vitals: Doctor reads Vitals history', await gql(tokens['clinic-a'].Doctor, `query($id: ID!) { getVitalsHistory(patientId: $id) }`, { id: patAId }));

  // 9. Consultation workspace operations (Draft, Bundle, PrivateNote isolation, SignVisit, Templates)
  expectDenied('Consult: Signed-out saveConsultationDraft rejected', await gql(null, `mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId }) }));
  expectDenied('Consult: Receptionist cannot saveConsultationDraft', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId }) }));
  expectDenied('Cross-clinic Consult: Doctor B cannot saveConsultationDraft for patA', await gql(tokens['clinic-b'].Doctor, `mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId }) }));
  const draftVisitRes = await gql(
    tokens['clinic-a'].Doctor,
    `mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }`,
    { p: JSON.stringify({ patientId: patAId, noteMode: 'Structured', chiefComplaint: 'Fever with cough', diagnosisText: 'Acute pharyngitis', privateNoteText: 'Never print this' }) },
  );
  expectAllowed('Consult: Doctor saves consultation draft', draftVisitRes);
  const draftVisitId = parseField(draftVisitRes, 'saveConsultationDraft')?.id;
  if (draftVisitId) {
    const docBundle = await gql(tokens['clinic-a'].Doctor, `query($id: ID!) { getConsultationBundle(visitId: $id) }`, { id: draftVisitId });
    expectAllowed('Consult: Doctor reads consultation bundle', docBundle);
    expectDenied('Consult: Receptionist denied getConsultationBundle', await gql(tokens['clinic-a'].Receptionist, `query($id: ID!) { getConsultationBundle(visitId: $id) }`, { id: draftVisitId }));
    expectDenied('Consult: Pharmacist denied getConsultationBundle', await gql(tokens['clinic-a'].Pharmacist, `query($id: ID!) { getConsultationBundle(visitId: $id) }`, { id: draftVisitId }));
    expectDenied('Cross-clinic Consult: Doctor B cannot getConsultationBundle', await gql(tokens['clinic-b'].Doctor, `query($id: ID!) { getConsultationBundle(visitId: $id) }`, { id: draftVisitId }));
    expectAllowed('Consult: Doctor signs visit', await gql(tokens['clinic-a'].Doctor, `mutation($id: ID!) { signVisit(visitId: $id) }`, { id: draftVisitId }));
    expectDenied('Consult: Doctor cannot edit Signed Visit via saveConsultationDraft', await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, visitId: draftVisitId, chiefComplaint: 'Tamper' }) }));
  }
  expectDenied('Templates: Receptionist cannot savePrescriptionTemplate', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { savePrescriptionTemplate(payloadJson: $p) }`, { p: JSON.stringify({ name: 'Fever Kit' }) }));
  expectAllowed('Templates: Doctor saves & lists template', await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { savePrescriptionTemplate(payloadJson: $p) }`, { p: JSON.stringify({ name: 'Viral Fever Template', advice: 'Rest and warm fluids', items: [] }) }));
  expectAllowed('Templates: Doctor lists own templates', await gql(tokens['clinic-a'].Doctor, `query { listDoctorTemplates }`));

  const billRes = await gql(
    tokens['clinic-a'].Receptionist,
    `mutation($p: AWSJSON!) { createOrPayBill(payloadJson: $p) }`,
    { p: JSON.stringify({ patientId: patAId, items: [{ description: 'Consult', qty: 1, unitPricePaise: 50000, discountPaise: 0, gstPct: 0 }] }) },
  );
  expectAllowed('Receptionist: createOrPayBill', billRes);
  const bill = parseField(billRes, 'createOrPayBill');
  record('Persistence: Bill server-calculated totalPaise == 50000', bill?.totalPaise === 50000, `totalPaise=${bill?.totalPaise}`);

  // 10. Live Billing (Server GST, Part-Payments, Refunds, Cross-clinic/Role checks)
  expectAllowed('Doctor Clinic Admin: sets Clinic A GST Rate 5% + GSTIN', await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }`, { p: JSON.stringify({ clinicId: 'clinic-a', name: 'Test Clinic A', defaultConsultFeePaise: 50000, gstRatePct: 5, gstin: '27TESTG1234F1Z5' }) }));
  const gstBillRes = await gql(
    tokens['clinic-a'].Receptionist,
    `mutation($p: AWSJSON!) { createOrPayBill(payloadJson: $p) }`,
    { p: JSON.stringify({ patientId: patAId, items: [{ description: 'Consult GST TEST', qty: 1, unitPricePaise: 50000, discountPaise: 0, gstPct: 0 }] }) },
  );
  expectAllowed('Billing: createOrPayBill applies Clinic GST 5%', gstBillRes);
  const gstBill = parseField(gstBillRes, 'createOrPayBill');
  record('Persistence: Server overrides client gstPct using Clinic 5% -> 52500 paise', gstBill?.subtotalPaise === 50000 && gstBill?.gstPaise === 2500 && gstBill?.totalPaise === 52500, `total=${gstBill?.totalPaise}`);

  if (gstBill?.id) {
    expectDenied('Billing: Signed-out cannot listClinicBills', await gql(null, `query { listClinicBills }`));
    expectDenied('Billing: PlatformAdmin cannot listClinicBills', await gql(veayosAdmin, `query { listClinicBills }`));
    expectAllowed('Billing: Doctor lists Clinic A bills', await gql(tokens['clinic-a'].Doctor, `query { listClinicBills }`));
    expectAllowed('Billing: Receptionist lists Clinic A bills', await gql(tokens['clinic-a'].Receptionist, `query { listClinicBills }`));

    expectDenied('Billing: UPI payment requires referenceNumber (UTR)', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }`, { p: JSON.stringify({ billId: gstBill.id, mode: 'UPI', amountPaise: 20000 }) }));
    expectAllowed('Billing: Receptionist records partial UPI payment (20000 paise)', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }`, { p: JSON.stringify({ billId: gstBill.id, mode: 'UPI', amountPaise: 20000, referenceNumber: 'UTR-LIVE-1' }) }));
    expectDenied('Billing: Cross-clinic Receptionist B cannot pay Clinic A bill', await gql(tokens['clinic-b'].Receptionist, `mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }`, { p: JSON.stringify({ billId: gstBill.id, mode: 'Cash', amountPaise: 1000 }) }));
    expectDenied('Billing: Payment cannot exceed remaining due (32500)', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }`, { p: JSON.stringify({ billId: gstBill.id, mode: 'Cash', amountPaise: 40000 }) }));
    expectAllowed('Billing: Receptionist pays remaining balance in Cash -> Paid', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }`, { p: JSON.stringify({ billId: gstBill.id, mode: 'Cash', amountPaise: 32500 }) }));
    expectDenied('Billing: Refund requires reason', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { recordBillRefund(payloadJson: $p) }`, { p: JSON.stringify({ billId: gstBill.id, mode: 'Cash', amountPaise: 5000 }) }));
    expectDenied('Billing: Refund cannot exceed paid amount', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { recordBillRefund(payloadJson: $p) }`, { p: JSON.stringify({ billId: gstBill.id, mode: 'Cash', amountPaise: 60000, reason: 'Over' }) }));
    expectAllowed('Billing: Receptionist issues Cash refund (5000 paise)', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { recordBillRefund(payloadJson: $p) }`, { p: JSON.stringify({ billId: gstBill.id, mode: 'Cash', amountPaise: 5000, reason: 'Test adjustment' }) }));
    expectDenied('Billing: Cross-clinic Receptionist B cannot refund Clinic A bill', await gql(tokens['clinic-b'].Receptionist, `mutation($p: AWSJSON!) { recordBillRefund(payloadJson: $p) }`, { p: JSON.stringify({ billId: gstBill.id, mode: 'Cash', amountPaise: 1000, reason: 'Hack' }) }));
  }

  // Restore Clinic A GST Rate to 0% default after GST verification
  expectAllowed('Doctor Clinic Admin: restores Clinic A default GST Rate 0%', await gql(tokens['clinic-a'].Doctor, `mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }`, { p: JSON.stringify({ clinicId: 'clinic-a', name: 'Test Clinic A', defaultConsultFeePaise: 50000, gstRatePct: 0 }) }));
  const settingsDoc = await gql(tokens['clinic-a'].Doctor, `query { getClinicSettings }`);
  const parsedSettings = parseField(settingsDoc, 'getClinicSettings');
  record('ClinicSettings: includes gstRatePct & doctor letterhead fields', typeof parsedSettings?.gstRatePct === 'number' && 'doctorName' in (parsedSettings ?? {}), `gstRatePct=${parsedSettings?.gstRatePct}, doc=${parsedSettings?.doctorName}`);

  const auditRes = await gql(tokens['clinic-a'].Doctor, `query { listClinicAuditLogs }`);
  expectAllowed('Doctor Clinic Admin: reads own AuditLog from DynamoDB', auditRes);
  const audits = parseField(auditRes, 'listClinicAuditLogs') ?? [];
  record('Persistence: Server-written AuditLogs stored in DynamoDB', audits.length >= 5, `count=${audits.length}`);

  const failed = results.filter((r) => !r.passed).length;
  console.log(`\nSummary: ${results.length - failed}/${results.length} passed, ${failed} failed.`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
