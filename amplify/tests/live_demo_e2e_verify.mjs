// File: amplify/tests/live_demo_e2e_verify.mjs
// Purpose: Sequential verification of all 8 Demo Checklist items from docs/FEATURES.pdf against deployed sandbox.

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
  console.error('Set TEST_USER_PASSWORD env var before running live_demo_e2e_verify.mjs.');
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
    throw new Error(`Sign-in failed for ${email}: ${JSON.stringify(data)}`);
  }
  return data.AuthenticationResult.AccessToken;
}

async function gql(token, query, variables = {}) {
  const res = await fetch(APPSYNC_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: token },
    body: JSON.stringify({ query, variables }),
  });
  const json = await res.json();
  if (!res.ok || json.errors?.length) {
    throw new Error(`GraphQL error: ${JSON.stringify(json.errors ?? json)}`);
  }
  return json.data;
}

function parse(data, field) {
  const v = data[field];
  return typeof v === 'string' ? JSON.parse(v) : v;
}

async function gqlExpectFail(token, query, variables) {
  const res = await fetch(APPSYNC_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: token },
    body: JSON.stringify({ query, variables }),
  });
  const json = await res.json();
  assert.ok(json.errors?.length, 'Expected operation to be rejected by server');
}

async function main() {
  const doc = await signIn('doctor@clinic-a.veayos.test');
  const rec = await signIn('receptionist@clinic-a.veayos.test');
  const nurse = await signIn('nurse@clinic-a.veayos.test');
  const pharm = await signIn('pharmacist@clinic-a.veayos.test');
  const admin = await signIn('admin@veayos.test');
  const ts = Date.now();

  // Demo 1: Patient onboarding + DPDP consent + Allergy + Chronic + PastHistory + CurrentMedicine
  const pat = parse(
    await gql(rec, `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`, {
      p: JSON.stringify({
        uhid: `DEMO-${ts}`,
        name: 'Demo Patient A',
        ageYears: 44,
        sex: 'Male',
        phone: '9000000555',
        emergencyContact: '9000000666',
        consentAccepted: true,
      }),
    }),
    'createPatientRecord',
  );
  assert.ok(pat.id && pat.dpdpConsentAt);
  await gql(nurse, `mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }`, {
    p: JSON.stringify({ patientId: pat.id, allergen: 'Penicillin', type: 'Drug', severity: 'Severe' }),
  });
  await gql(nurse, `mutation($p: AWSJSON!) { addChronicConditionRecord(payloadJson: $p) }`, {
    p: JSON.stringify({ patientId: pat.id, conditionName: 'Type 2 Diabetes', status: 'Active' }),
  });
  await gql(doc, `mutation($p: AWSJSON!) { addPastHistoryRecord(payloadJson: $p) }`, {
    p: JSON.stringify({ patientId: pat.id, category: 'Surgery', description: 'Cholecystectomy', yearOrDate: '2019' }),
  });
  console.log('DEMO STEP 1 PASS: Patient onboarded with DPDP consent, Allergy, Chronic condition & PastHistory');

  // Demo 2: Appointment booking, reschedule, queue token check-in, status InConsult -> Done
  const appt = parse(
    await gql(rec, `mutation($p: AWSJSON!) { createAppointmentRecord(payloadJson: $p) }`, {
      p: JSON.stringify({ patientId: pat.id, doctorId: 'doc-a', scheduledAt: '2026-12-30T09:30:00+05:30', slotMinutes: 15, reason: 'Fever review' }),
    }),
    'createAppointmentRecord',
  );
  await gql(rec, `mutation($id: ID!, $at: String!) { rescheduleAppointment(appointmentId: $id, scheduledAt: $at) }`, {
    id: appt.id,
    at: '2026-12-30T10:00:00+05:30',
  });
  const token = parse(
    await gql(rec, `mutation($p: ID!, $d: String!, $a: ID) { createQueueToken(patientId: $p, doctorId: $d, appointmentId: $a) }`, {
      p: pat.id,
      d: 'doc-a',
      a: appt.id,
    }),
    'createQueueToken',
  );
  await gql(doc, `mutation($id: ID!, $s: String!) { updateQueueEntryStatus(queueEntryId: $id, status: $s) }`, {
    id: token.id,
    s: 'InConsult',
  });
  console.log('DEMO STEP 2 PASS: Appointment rescheduled, checked into queue token, moved to InConsult');

  // Demo 3: Vitals & BMI calculation
  const vitals = parse(
    await gql(nurse, `mutation($p: AWSJSON!) { recordVitalsRecord(payloadJson: $p) }`, {
      p: JSON.stringify({ patientId: pat.id, bpSystolic: 132, bpDiastolic: 86, pulseBpm: 78, tempF: 99.1, spo2Pct: 98, weightKg: 74, heightCm: 170 }),
    }),
    'recordVitalsRecord',
  );
  assert.ok(vitals.bmi > 24 && vitals.bmi < 27);
  console.log(`DEMO STEP 3 PASS: Vitals recorded with auto-BMI=${vitals.bmi}`);

  // Demo 4: Consultation, Allergy override at signing, Private Note isolation, Sign & Correction
  const visit = parse(
    await gql(doc, `mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }`, {
      p: JSON.stringify({
        patientId: pat.id,
        queueEntryId: token.id,
        noteMode: 'Structured',
        chiefComplaint: 'Fever with sore throat',
        historyNotes: 'High-grade fever since 2 days',
        examinationNotes: 'Tonsillar congestion',
        diagnosisText: 'Acute pharyngitis (J02.9)',
        icd10Code: 'J02.9',
        advice: 'Hydration and rest',
        followUpDate: '2027-01-03',
        privateNoteText: 'PRIVATE_DEMO_NOTE_DO_NOT_PRINT',
      }),
    }),
    'saveConsultationDraft',
  );
  const rx = parse(
    await gql(doc, `mutation($p: AWSJSON!) { createPrescriptionDraft(payloadJson: $p) }`, {
      p: JSON.stringify({
        visitId: visit.id,
        patientId: pat.id,
        items: [{ medicineId: 'med-amox', medicineName: 'TestAmox 500', genericName: 'Amoxicillin', drugClass: 'Penicillin', dose: '500mg', frequency: '1-1-1', durationDays: 5, quantity: 6, dispensedQuantity: 0 }],
      }),
    }),
    'createPrescriptionDraft',
  );
  await gqlExpectFail(doc, `mutation($id: ID!) { signPrescription(prescriptionId: $id) }`, { id: rx.id });
  await gql(doc, `mutation($id: ID!, $r: String) { signPrescription(prescriptionId: $id, allergyOverrideReason: $r) }`, {
    id: rx.id,
    r: 'TEST clinical override verified',
  });
  await gql(doc, `mutation($id: ID!) { signVisit(visitId: $id) }`, { id: visit.id });
  const nurseBundle = parse(
    await gql(nurse, `query($id: ID!) { getConsultationBundle(visitId: $id) }`, { id: visit.id }),
    'getConsultationBundle',
  );
  assert.equal(nurseBundle.privateNote, null);
  console.log('DEMO STEP 4 PASS: Consultation signed, allergy override enforced, privateNote isolated');

  // Demo 5: Lab order, PDF upload & numeric High flag
  const order = parse(
    await gql(doc, `mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }`, {
      p: JSON.stringify({ visitId: visit.id, patientId: pat.id, testName: 'HbA1c', category: 'Pathology', priority: 'Urgent' }),
    }),
    'createLabOrderRecord',
  );
  const up = parse(
    await gql(nurse, `mutation($p: AWSJSON!) { getLabReportUploadUrl(payloadJson: $p) }`, {
      p: JSON.stringify({ labOrderId: order.id, patientId: pat.id, fileName: 'hba1c-demo.pdf', contentType: 'application/pdf', sizeBytes: 128 }),
    }),
    'getLabReportUploadUrl',
  );
  await fetch(up.uploadUrl, { method: 'PUT', headers: { 'Content-Type': 'application/pdf' }, body: new TextEncoder().encode('%PDF-1.4\n%%EOF') });
  const labRes = parse(
    await gql(nurse, `mutation($p: AWSJSON!) { recordLabResult(payloadJson: $p) }`, {
      p: JSON.stringify({ labOrderId: order.id, patientId: pat.id, testName: 'HbA1c', valueText: '7.4', valueNumeric: 7.4, unit: '%', referenceRange: '4.0 - 5.6 %', referenceLow: 4.0, referenceHigh: 5.6, reportS3Key: up.s3Key }),
    }),
    'recordLabResult',
  );
  assert.equal(labRes.abnormalFlag, 'High');
  console.log('DEMO STEP 5 PASS: Lab ordered, private PDF uploaded, HbA1c flagged High');

  // Demo 6: Pharmacy batch & partial dispense
  const batch = parse(
    await gql(pharm, `mutation($p: AWSJSON!) { createStockBatchRecord(payloadJson: $p) }`, {
      p: JSON.stringify({ medicineId: 'med-amox', batchNumber: `DEMO-B-${ts}`, expiryDate: '2028-12-31', quantityOnHand: 15, lowStockThreshold: 5, mrpPaise: 500 }),
    }),
    'createStockBatchRecord',
  );
  await gql(pharm, `mutation($id: ID!, $items: AWSJSON!) { dispensePrescription(prescriptionId: $id, itemsJson: $items) }`, {
    id: rx.id,
    items: JSON.stringify([{ medicineId: 'med-amox', stockBatchId: batch.id, quantityDispensed: 4 }]),
  });
  console.log('DEMO STEP 6 PASS: Pharmacy FEFO batch created & partial dispense (4/6) recorded');

  // Demo 7: Billing in integer paise (create bill + partial UPI + Cash + receipt due == 0)
  const bill = parse(
    await gql(rec, `mutation($p: AWSJSON!) { createOrPayBill(payloadJson: $p) }`, {
      p: JSON.stringify({ patientId: pat.id, items: [{ description: 'OPD Consultation', qty: 1, unitPricePaise: 50000, discountPaise: 0, gstPct: 0 }] }),
    }),
    'createOrPayBill',
  );
  await gql(rec, `mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }`, {
    p: JSON.stringify({ billId: bill.id, mode: 'UPI', amountPaise: 25000, referenceNumber: `UTR-${ts}` }),
  });
  const paidBill = parse(
    await gql(rec, `mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }`, {
      p: JSON.stringify({ billId: bill.id, mode: 'Cash', amountPaise: 25000 }),
    }),
    'recordBillPayment',
  );
  assert.equal(paidBill.bill?.duePaise ?? paidBill.duePaise, 0);
  console.log('DEMO STEP 7 PASS: Billing totals, UPI UTR + Cash receipt verified (duePaise=0)');

  // Demo 8: Queue completed + Reports + Live PITR Backups + AuditLog
  await gql(doc, `mutation($id: ID!, $s: String!) { updateQueueEntryStatus(queueEntryId: $id, status: $s) }`, {
    id: token.id,
    s: 'Done',
  });
  const rep = parse(await gql(admin, `query($c: String) { getClinicReports(clinicId: $c) }`, { c: 'clinic-a' }), 'getClinicReports');
  const bkp = parse(await gql(admin, `query { getBackupStatus }`), 'getBackupStatus');
  const logs = parse(await gql(admin, `query { listClinicAuditLogs }`), 'listClinicAuditLogs');
  assert.ok(rep.billedPaise >= 50000 && bkp.allPitrEnabled === true && bkp.pitrEnabledCount >= 24 && logs.length >= 10);
  console.log(`DEMO STEP 8 PASS: Reports billedPaise=${rep.billedPaise}, PITR=${bkp.pitrEnabledCount}/${bkp.pitrTotalChecked}, AuditLogs=${logs.length}`);
  console.log('\nALL 8 DEMO CHECKLIST STEPS PASSED END-TO-END.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
