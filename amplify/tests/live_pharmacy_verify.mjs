// File: amplify/tests/live_pharmacy_verify.mjs
// Purpose: Live Cognito + AppSync + DynamoDB verification for Stock batches, expiry/low-stock, Superseded guard, and concurrent dispense.

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  AdminInitiateAuthCommand,
  CognitoIdentityProviderClient,
} from '@aws-sdk/client-cognito-identity-provider';
import { fromIni } from '@aws-sdk/credential-providers';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '..', '..');
const outputsDart = fs.readFileSync(path.join(repoRoot, 'lib', 'amplify_outputs.dart'), 'utf8');
const cfg = JSON.parse(
  outputsDart.slice(outputsDart.indexOf('{'), outputsDart.lastIndexOf('}') + 1),
);

const region = cfg.auth.aws_region;
const userPoolId = cfg.auth.user_pool_id;
const clientId = cfg.auth.user_pool_client_id;
const graphqlUrl = cfg.data.url;
const password = process.env.TEST_USER_PASSWORD;
if (!password) {
  throw new Error('Set TEST_USER_PASSWORD before running live_pharmacy_verify.mjs.');
}
const profile = process.env.AWS_PROFILE ?? 'veayos-allopathy';

const cognito = new CognitoIdentityProviderClient({
  region,
  credentials: fromIni({ profile }),
});

async function signIn(email) {
  const res = await cognito.send(
    new AdminInitiateAuthCommand({
      UserPoolId: userPoolId,
      ClientId: clientId,
      AuthFlow: 'ADMIN_USER_PASSWORD_AUTH',
      AuthParameters: { USERNAME: email, PASSWORD: password },
    }),
  );
  return res.AuthenticationResult.AccessToken;
}

async function gql(token, query, variables = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = token;
  const resp = await fetch(graphqlUrl, {
    method: 'POST',
    headers,
    body: JSON.stringify({ query, variables }),
  });
  return resp.json();
}

function parseField(res, field) {
  const raw = res?.data?.[field];
  if (typeof raw === 'string') return JSON.parse(raw);
  return raw;
}

let passed = 0;
async function check(label, fn) {
  await fn();
  passed += 1;
  console.log(`PASS ${passed}: ${label}`);
}

const tokens = {
  adminA: await signIn('admin@clinic-a.veayos.test'),
  docA: await signIn('doctor@clinic-a.veayos.test'),
  nurseA: await signIn('nurse@clinic-a.veayos.test'),
  recA: await signIn('receptionist@clinic-a.veayos.test'),
  pharmA: await signIn('pharmacist@clinic-a.veayos.test'),
  pharmB: await signIn('pharmacist@clinic-b.veayos.test'),
};

// Reuse Clinic A patient or create one.
let patientId;
const existingPatients = parseField(
  await gql(tokens.docA, 'query { listClinicPatients }'),
  'listClinicPatients',
);
if (Array.isArray(existingPatients) && existingPatients.length > 0) {
  patientId = existingPatients[0].id;
} else {
  const createdPat = parseField(
    await gql(tokens.docA, 'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }', {
      p: JSON.stringify({
        uhid: `PHARM-A-${Date.now()}`,
        name: 'Pharmacy Verify Patient',
        ageYears: 38,
        sex: 'Male',
        phone: '9000000077',
        consentAccepted: true,
      }),
    }),
    'createPatientRecord',
  );
  patientId = createdPat.id;
}

let medId;
let validBatchId;
let expiredBatchId;
let visitId;
let rxId;
let supersededRxId;

await check('Role restrictions: Admin/Nurse/Receptionist/signed-out blocked from pharmacy', async () => {
  for (const tok of [null, tokens.adminA, tokens.nurseA, tokens.recA]) {
    const q1 = await gql(tok, 'query { listClinicStockBatches }');
    assert.ok(Array.isArray(q1.errors) && q1.errors.length > 0);
    const q2 = await gql(tok, 'query { listDispenseQueuePrescriptions }');
    assert.ok(Array.isArray(q2.errors) && q2.errors.length > 0);
  }
  const docCreate = await gql(
    tokens.docA,
    'mutation($p: AWSJSON!) { createStockBatchRecord(payloadJson: $p) }',
    {
      p: JSON.stringify({
        medicineId: 'test-med-para',
        batchNumber: 'DOC-BLOCKED',
        expiryDate: '2029-12-31',
        quantityOnHand: 10,
        mrpPaise: 500,
      }),
    },
  );
  assert.ok(Array.isArray(docCreate.errors) && docCreate.errors.length > 0);
});

await check('Pharmacist adds Medicine + FEFO StockBatch + Expired StockBatch', async () => {
  const medRes = await gql(
    tokens.pharmA,
    'mutation($p: AWSJSON!) { createClinicMedicine(payloadJson: $p) }',
    {
      p: JSON.stringify({
        genericName: 'TEST Live Paracetamol',
        brandName: `TEST-Para-${Date.now()}`,
        drugClass: 'Analgesic',
        form: 'Tablet',
        strength: '650 mg',
        unit: 'Tablet',
      }),
    },
  );
  assert.equal(medRes.errors, undefined, JSON.stringify(medRes.errors));
  medId = parseField(medRes, 'createClinicMedicine').id;

  const validRes = await gql(
    tokens.pharmA,
    'mutation($p: AWSJSON!) { createStockBatchRecord(payloadJson: $p) }',
    {
      p: JSON.stringify({
        medicineId: medId,
        batchNumber: `LIVE-V-${Date.now()}`,
        expiryDate: '2029-12-31',
        quantityOnHand: 6,
        lowStockThreshold: 3,
        mrpPaise: 1200,
        purchasePricePaise: 800,
        supplierName: 'TEST Pharma Supplier',
      }),
    },
  );
  assert.equal(validRes.errors, undefined, JSON.stringify(validRes.errors));
  validBatchId = parseField(validRes, 'createStockBatchRecord').id;

  const expRes = await gql(
    tokens.pharmA,
    'mutation($p: AWSJSON!) { createStockBatchRecord(payloadJson: $p) }',
    {
      p: JSON.stringify({
        medicineId: medId,
        batchNumber: `LIVE-E-${Date.now()}`,
        expiryDate: '2024-01-01',
        quantityOnHand: 25,
        lowStockThreshold: 5,
        mrpPaise: 900,
      }),
    },
  );
  assert.equal(expRes.errors, undefined, JSON.stringify(expRes.errors));
  expiredBatchId = parseField(expRes, 'createStockBatchRecord').id;

  const listRes = await gql(
    tokens.pharmA,
    'query($m: ID) { listClinicStockBatches(medicineId: $m) }',
    { m: medId },
  );
  const batches = parseField(listRes, 'listClinicStockBatches');
  assert.ok(batches.find((b) => b.id === expiredBatchId)?.isExpired === true);
  assert.ok(batches.find((b) => b.id === validBatchId)?.isExpired === false);
});

await check('Stock adjustment prevents dropping below zero and Clinic B Pharmacist is blocked', async () => {
  const belowZero = await gql(
    tokens.pharmA,
    'mutation($p: AWSJSON!) { adjustStockBatch(payloadJson: $p) }',
    { p: JSON.stringify({ stockBatchId: validBatchId, delta: -10, reason: 'Over-deduct test' }) },
  );
  assert.ok(Array.isArray(belowZero.errors) && belowZero.errors.length > 0);

  const crossClinic = await gql(
    tokens.pharmB,
    'mutation($p: AWSJSON!) { adjustStockBatch(payloadJson: $p) }',
    { p: JSON.stringify({ stockBatchId: validBatchId, delta: -1, reason: 'Cross-clinic test' }) },
  );
  assert.ok(Array.isArray(crossClinic.errors) && crossClinic.errors.length > 0);
});

await check('Doctor creates & signs Visit + Prescription; Pharmacist reads DPDP-masked queue', async () => {
  const draftVisit = parseField(
    await gql(
      tokens.docA,
      'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }',
      { p: JSON.stringify({ patientId, chiefComplaint: 'Fever live pharmacy test' }) },
    ),
    'saveConsultationDraft',
  );
  visitId = draftVisit.id;
  await gql(tokens.docA, 'mutation($id: ID!) { signVisit(visitId: $id) }', { id: visitId });

  const rxDraft = parseField(
    await gql(
      tokens.docA,
      'mutation($p: AWSJSON!) { createPrescriptionDraft(payloadJson: $p) }',
      {
        p: JSON.stringify({
          visitId,
          patientId,
          items: [
            {
              medicineId: medId,
              medicineName: 'TEST-Para 650',
              genericName: 'TEST Live Paracetamol',
              drugClass: 'Analgesic',
              dose: '650 mg',
              frequency: '1-0-1',
              durationDays: 5,
              quantity: 10,
              dispensedQuantity: 0,
            },
          ],
        }),
      },
    ),
    'createPrescriptionDraft',
  );
  rxId = rxDraft.id;
  const signed = await gql(
    tokens.docA,
    'mutation($id: ID!, $r: String) { signPrescription(prescriptionId: $id, allergyOverrideReason: $r) }',
    { id: rxId, r: 'Live test override' },
  );
  assert.equal(signed.errors, undefined, JSON.stringify(signed.errors));

  const queueRes = await gql(tokens.pharmA, 'query { listDispenseQueuePrescriptions }');
  assert.equal(queueRes.errors, undefined, JSON.stringify(queueRes.errors));
  const row = parseField(queueRes, 'listDispenseQueuePrescriptions').find((x) => x.id === rxId);
  assert.ok(row);
  assert.ok(row.patient.phone.startsWith('••••'));
});

await check('Expired batch dispense rejected; partial dispense recorded & reduces stock atomically', async () => {
  const expAttempt = await gql(
    tokens.pharmA,
    'mutation($p: ID!, $items: AWSJSON!) { dispensePrescription(prescriptionId: $p, itemsJson: $items) }',
    {
      p: rxId,
      items: JSON.stringify([{ medicineId: medId, stockBatchId: expiredBatchId, quantityDispensed: 2 }]),
    },
  );
  assert.ok(Array.isArray(expAttempt.errors) && expAttempt.errors.length > 0);

  const partial = await gql(
    tokens.pharmA,
    'mutation($p: ID!, $items: AWSJSON!) { dispensePrescription(prescriptionId: $p, itemsJson: $items) }',
    {
      p: rxId,
      items: JSON.stringify([{ medicineId: medId, stockBatchId: validBatchId, quantityDispensed: 2 }]),
    },
  );
  assert.equal(partial.errors, undefined, JSON.stringify(partial.errors));
  const disp = parseField(partial, 'dispensePrescription');
  assert.equal(disp.isPartial, true);

  const batches = parseField(
    await gql(tokens.pharmA, 'query($m: ID) { listClinicStockBatches(medicineId: $m) }', { m: medId }),
    'listClinicStockBatches',
  );
  assert.equal(batches.find((b) => b.id === validBatchId).quantityOnHand, 4);
});

await check('Live concurrency: two simultaneous dispenses of 3 units from 4 remaining -> 1 succeeds, 1 rejects cleanly', async () => {
  const [r1, r2] = await Promise.all([
    gql(
      tokens.pharmA,
      'mutation($p: ID!, $items: AWSJSON!) { dispensePrescription(prescriptionId: $p, itemsJson: $items) }',
      {
        p: rxId,
        items: JSON.stringify([{ medicineId: medId, stockBatchId: validBatchId, quantityDispensed: 3 }]),
      },
    ),
    gql(
      tokens.pharmA,
      'mutation($p: ID!, $items: AWSJSON!) { dispensePrescription(prescriptionId: $p, itemsJson: $items) }',
      {
        p: rxId,
        items: JSON.stringify([{ medicineId: medId, stockBatchId: validBatchId, quantityDispensed: 3 }]),
      },
    ),
  ]);

  const okCount = [r1, r2].filter((r) => !r.errors).length;
  const errCount = [r1, r2].filter((r) => Array.isArray(r.errors) && r.errors.length > 0).length;
  assert.equal(okCount, 1);
  assert.equal(errCount, 1);

  const batches = parseField(
    await gql(tokens.pharmA, 'query($m: ID) { listClinicStockBatches(medicineId: $m) }', { m: medId }),
    'listClinicStockBatches',
  );
  const b = batches.find((x) => x.id === validBatchId);
  assert.equal(b.quantityOnHand, 1);
  assert.equal(b.isLowStock, true);
});

await check('Superseded prescription from visit correction cannot be dispensed', async () => {
  supersededRxId = rxId;
  await gql(
    tokens.docA,
    'mutation($v: ID!, $c: AWSJSON!) { createVisitCorrection(visitId: $v, changesJson: $c) }',
    { v: visitId, c: JSON.stringify({ chiefComplaint: 'Corrected complaint' }) },
  );
  const supAttempt = await gql(
    tokens.pharmA,
    'mutation($p: ID!, $items: AWSJSON!) { dispensePrescription(prescriptionId: $p, itemsJson: $items) }',
    {
      p: supersededRxId,
      items: JSON.stringify([{ medicineId: medId, stockBatchId: validBatchId, quantityDispensed: 1 }]),
    },
  );
  assert.ok(Array.isArray(supAttempt.errors) && supAttempt.errors.length > 0);
});

console.log(`ALL ${passed} LIVE PHARMACY CHECKS PASSED.`);
