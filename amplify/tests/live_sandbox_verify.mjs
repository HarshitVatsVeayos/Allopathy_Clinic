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
  return data.AuthenticationResult.IdToken;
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
  for (const clinic of ['clinic-a', 'clinic-b']) {
    tokens[clinic] = {};
    for (const role of ['Admin', 'Doctor', 'Receptionist', 'Nurse', 'Pharmacist']) {
      tokens[clinic][role] = await signIn(`${role.toLowerCase()}@${clinic}.veayos.test`);
    }
  }
  console.log('Signed in all 10 Cognito test users.\n');

  // 1. Signed-out reads nothing
  expectDenied('Signed-out: listPatients rejected', await gql(null, `query { listPatients { items { id } } }`));
  expectDenied('Signed-out: getPatientRecord rejected', await gql(null, `query { getPatientRecord(patientId: "x") }`));

  // 2. Raw auto-generated endpoints blocked (no bypass of clinicId/server rules)
  expectDenied('Auto-generated listPatients blocked for Doctor', await gql(tokens['clinic-a'].Doctor, `query { listPatients { items { id } } }`));
  expectDenied('Auto-generated createBill blocked for Receptionist', await gql(tokens['clinic-a'].Receptionist, `mutation { createBill(input: { clinicId: "clinic-a", patientId: "x", billNumber: "1", itemsJson: "[]", totalPaise: 1, paidPaise: 0, refundedPaise: 0, duePaise: 1, status: Unpaid }) { id } }`));
  expectDenied('Auto-generated createAuditLog blocked for Admin', await gql(tokens['clinic-a'].Admin, `mutation { createAuditLog(input: { clinicId: "clinic-a", actorId: "x", actorRole: "Admin", action: "X", resourceType: "X", resourceId: "X", outcome: Allowed, summary: "X", timestamp: "2026-12-29T00:00:00Z" }) { id } }`));
  expectDenied('Auto-generated updateStockBatch blocked for Pharmacist', await gql(tokens['clinic-a'].Pharmacist, `mutation { updateStockBatch(input: { id: "x", quantityOnHand: 999 }) { id } }`));

  // 3. Cross-clinic isolation
  const patBRes = await gql(
    tokens['clinic-b'].Doctor,
    `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`,
    { p: JSON.stringify({ uhid: 'LIVE-B-1', name: 'Test Pat B', ageYears: 40, sex: 'Male', phone: '9000000002' }) },
  );
  expectAllowed('Clinic B: Doctor B creates Patient', patBRes);
  const patBId = parseField(patBRes, 'createPatientRecord')?.id;

  if (patBId) {
    expectDenied('Cross-clinic: Doctor A cannot getPatientRecord from clinic-b', await gql(tokens['clinic-a'].Doctor, `query($id: ID!) { getPatientRecord(patientId: $id) }`, { id: patBId }));
    expectDenied('Cross-clinic: Doctor A cannot updatePatientRecord in clinic-b', await gql(tokens['clinic-a'].Doctor, `mutation($id: ID!, $p: AWSJSON!) { updatePatientRecord(patientId: $id, payloadJson: $p) }`, { id: patBId, p: JSON.stringify({ name: 'Tamper' }) }));
  }

  // 4. Clinic A Patient + DPDP masking + Role checks
  const patARes = await gql(
    tokens['clinic-a'].Receptionist,
    `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`,
    { p: JSON.stringify({ uhid: 'LIVE-A-1', name: 'Test Pat A', ageYears: 34, sex: 'Female', phone: '9000000001', address: 'Test Street', abhaNumber: '99-0000-0000-0001' }) },
  );
  expectAllowed('Clinic A: Receptionist creates Patient', patARes);
  const patAId = parseField(patARes, 'createPatientRecord')?.id;

  const nursePatRes = await gql(tokens['clinic-a'].Nurse, `query($id: ID!) { getPatientRecord(patientId: $id) }`, { id: patAId });
  expectAllowed('DPDP Masking: Nurse reads Patient A', nursePatRes);
  const nursePat = parseField(nursePatRes, 'getPatientRecord');
  record(
    'DPDP Masking: Nurse sees full name/UHID and masked phone/ABHA',
    nursePat?.name === 'Test Pat A' && nursePat?.uhid === 'LIVE-A-1' && nursePat?.phone === '••••••0001' && nursePat?.abhaNumber === '••••••0001',
    `name=${nursePat?.name}, phone=${nursePat?.phone}`,
  );

  // Role denials
  expectDenied('Admin: cannot addAllergyRecord', await gql(tokens['clinic-a'].Admin, `mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, allergen: 'Penicillin' }) }));
  expectDenied('Admin: cannot createVisitRecord', await gql(tokens['clinic-a'].Admin, `mutation($p: AWSJSON!) { createVisitRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId }) }));
  expectDenied('Receptionist: cannot addAllergyRecord', await gql(tokens['clinic-a'].Receptionist, `mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, allergen: 'Penicillin' }) }));
  expectDenied('Nurse: cannot createPrescriptionDraft', await gql(tokens['clinic-a'].Nurse, `mutation($p: AWSJSON!) { createPrescriptionDraft(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId }) }));
  expectDenied('Doctor: cannot listClinicAuditLogs', await gql(tokens['clinic-a'].Doctor, `query { listClinicAuditLogs }`));

  // 5. Allergy + Visit + PrivateNote + Signed Visit immutability + Correction superseding Rx
  expectAllowed('Nurse: adds Penicillin allergy', await gql(tokens['clinic-a'].Nurse, `mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }`, { p: JSON.stringify({ patientId: patAId, allergen: 'Penicillin', type: 'Drug', severity: 'Severe' }) }));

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
  expectDenied('Nurse: cannot readPrivateNote', await gql(tokens['clinic-a'].Nurse, `query($id: ID!) { readPrivateNote(noteId: $id) }`, { id: pnoteId }));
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

  // 7. Queue + Bill + AuditLog persistence
  expectAllowed('Receptionist: createQueueToken', await gql(tokens['clinic-a'].Receptionist, `mutation($p: ID!, $d: String!) { createQueueToken(patientId: $p, doctorId: $d) }`, { p: patAId, d: 'user-a-doctor' }));
  expectDenied('Queue: duplicate active token same IST day blocked', await gql(tokens['clinic-a'].Receptionist, `mutation($p: ID!, $d: String!) { createQueueToken(patientId: $p, doctorId: $d) }`, { p: patAId, d: 'user-a-doctor' }));

  const billRes = await gql(
    tokens['clinic-a'].Receptionist,
    `mutation($p: AWSJSON!) { createOrPayBill(payloadJson: $p) }`,
    { p: JSON.stringify({ patientId: patAId, items: [{ description: 'Consult', qty: 1, unitPricePaise: 50000, discountPaise: 0, gstPct: 0 }] }) },
  );
  expectAllowed('Receptionist: createOrPayBill', billRes);
  const bill = parseField(billRes, 'createOrPayBill');
  record('Persistence: Bill server-calculated totalPaise == 50000', bill?.totalPaise === 50000, `totalPaise=${bill?.totalPaise}`);

  const auditRes = await gql(tokens['clinic-a'].Admin, `query { listClinicAuditLogs }`);
  expectAllowed('Admin: reads AuditLog from DynamoDB', auditRes);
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
