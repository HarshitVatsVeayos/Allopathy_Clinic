// File: amplify/tests/live_lab_verify.mjs
// Purpose: Live Cognito + AppSync + S3 verification for Lab orders, private PDF uploads, flags, and roles.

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
  throw new Error('Set TEST_USER_PASSWORD before running live_lab_verify.mjs.');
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
  docA: await signIn('doctor@clinic-a.veayos.test'),
  nurseA: await signIn('nurse@clinic-a.veayos.test'),
  recA: await signIn('receptionist@clinic-a.veayos.test'),
  pharmA: await signIn('pharmacist@clinic-a.veayos.test'),
  adminA: await signIn('admin@clinic-a.veayos.test'),
  docB: await signIn('doctor@clinic-b.veayos.test'),
};

// Ensure patient exists in clinic-a.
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
        uhid: `LAB-A-${Date.now()}`,
        name: 'Lab Verify Patient',
        ageYears: 32,
        sex: 'Female',
        phone: '9000000099',
        consentAccepted: true,
      }),
    }),
    'createPatientRecord',
  );
  patientId = createdPat.id;
}

let labOrderId;
let labResultId;
let s3Key;
let viewUrl;

await check('Doctor creates lab order in Clinic A', async () => {
  const res = await gql(
    tokens.docA,
    'mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }',
    {
      p: JSON.stringify({
        patientId,
        testName: 'HbA1c (Live Test)',
        category: 'Pathology',
        priority: 'Urgent',
        notes: 'Fasting not required',
      }),
    },
  );
  assert.equal(res.errors, undefined, JSON.stringify(res.errors));
  const order = parseField(res, 'createLabOrderRecord');
  assert.equal(order.status, 'Ordered');
  labOrderId = order.id;
});

await check('Signed-out, Nurse, Receptionist, Pharmacist, Admin cannot create lab order', async () => {
  for (const tok of [null, tokens.nurseA, tokens.recA, tokens.pharmA, tokens.adminA]) {
    const res = await gql(
      tok,
      'mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }',
      { p: JSON.stringify({ patientId, testName: 'Blocked Test' }) },
    );
    assert.ok(Array.isArray(res.errors) && res.errors.length > 0);
  }
});

await check('Receptionist reads Clinic A order status only (notes redacted); Pharmacist & Admin blocked', async () => {
  const recRes = await gql(tokens.recA, 'query($p: ID) { listClinicLabOrders(patientId: $p) }', {
    p: patientId,
  });
  assert.equal(recRes.errors, undefined);
  const rows = parseField(recRes, 'listClinicLabOrders');
  const mine = rows.find((r) => r.id === labOrderId);
  assert.ok(mine);
  assert.equal(mine.notes, undefined);

  for (const tok of [null, tokens.pharmA, tokens.adminA]) {
    const blocked = await gql(tok, 'query { listClinicLabOrders }');
    assert.ok(Array.isArray(blocked.errors) && blocked.errors.length > 0);
  }
});

await check('Nurse marks SampleCollected and Clinic B Doctor cannot access or mutate Clinic A order', async () => {
  const bad = await gql(
    tokens.docB,
    'mutation($id: ID!, $s: String!) { updateLabOrderStatus(labOrderId: $id, status: $s) }',
    { id: labOrderId, s: 'SampleCollected' },
  );
  assert.ok(Array.isArray(bad.errors) && bad.errors.length > 0);

  const ok = await gql(
    tokens.nurseA,
    'mutation($id: ID!, $s: String!) { updateLabOrderStatus(labOrderId: $id, status: $s) }',
    { id: labOrderId, s: 'SampleCollected' },
  );
  assert.equal(ok.errors, undefined);
  assert.equal(parseField(ok, 'updateLabOrderStatus').status, 'SampleCollected');
});

function buildValidTestPdf(label) {
  const stream = `BT /F1 12 Tf 72 720 Td (${label}) Tj ET`;
  const objs = [
    '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n',
    '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n',
    '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>\nendobj\n',
    `4 0 obj\n<< /Length ${Buffer.byteLength(stream, 'utf8')} >>\nstream\n${stream}\nendstream\nendobj\n`,
    '5 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n',
  ];
  let pdf = '%PDF-1.4\n';
  const offsets = [0];
  for (const obj of objs) {
    offsets.push(Buffer.byteLength(pdf, 'utf8'));
    pdf += obj;
  }
  const xrefPos = Buffer.byteLength(pdf, 'utf8');
  pdf += `xref\n0 ${objs.length + 1}\n0000000000 65535 f \n`;
  for (let i = 1; i < offsets.length; i += 1) {
    pdf += `${String(offsets[i]).padStart(10, '0')} 00000 n \n`;
  }
  pdf += `trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n${xrefPos}\n%%EOF\n`;
  return Buffer.from(pdf, 'utf8');
}

await check('Nurse rejects non-PDF/JPEG/PNG upload and uploads real PDF to private S3 pre-signed PUT URL', async () => {
  const badType = await gql(
    tokens.nurseA,
    'mutation($p: AWSJSON!) { getLabReportUploadUrl(payloadJson: $p) }',
    {
      p: JSON.stringify({
        labOrderId,
        fileName: 'bad.txt',
        contentType: 'text/plain',
        byteSize: 20,
      }),
    },
  );
  assert.ok(Array.isArray(badType.errors) && badType.errors.length > 0);

  const pdfBytes = buildValidTestPdf('VEAYOS Live Lab Verification Report');
  const ok = await gql(
    tokens.nurseA,
    'mutation($p: AWSJSON!) { getLabReportUploadUrl(payloadJson: $p) }',
    {
      p: JSON.stringify({
        labOrderId,
        fileName: 'live-report.pdf',
        contentType: 'application/pdf',
        byteSize: pdfBytes.length,
      }),
    },
  );
  assert.equal(ok.errors, undefined, JSON.stringify(ok.errors));
  const ticket = parseField(ok, 'getLabReportUploadUrl');
  assert.ok(ticket.s3Key.startsWith(`lab-reports/clinic-a/${patientId}/${labOrderId}/`));
  s3Key = ticket.s3Key;

  const putResp = await fetch(ticket.uploadUrl, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/pdf' },
    body: pdfBytes,
  });
  assert.equal(putResp.status, 200);

  // Confirm raw unsigned S3 object URL is private (403 Forbidden).
  const unsignedUrl = ticket.uploadUrl.split('?')[0];
  const unauthGet = await fetch(unsignedUrl);
  assert.equal(unauthGet.status, 403);
});

await check('Record result flags NotSpecified when bounds omitted and High when bounds entered', async () => {
  const noBounds = await gql(
    tokens.nurseA,
    'mutation($p: AWSJSON!) { recordLabResult(payloadJson: $p) }',
    {
      p: JSON.stringify({
        labOrderId,
        valueText: '6.8',
        valueNumeric: 6.8,
        unit: '%',
        reportS3Key: s3Key,
      }),
    },
  );
  assert.equal(noBounds.errors, undefined, JSON.stringify(noBounds.errors));
  assert.equal(parseField(noBounds, 'recordLabResult').abnormalFlag, 'NotSpecified');

  const withBounds = await gql(
    tokens.docA,
    'mutation($p: AWSJSON!) { recordLabResult(payloadJson: $p) }',
    {
      p: JSON.stringify({
        labOrderId,
        valueText: '6.8',
        valueNumeric: 6.8,
        unit: '%',
        referenceRange: '4.0 - 5.6 %',
        referenceLow: 4.0,
        referenceHigh: 5.6,
        reportS3Key: s3Key,
      }),
    },
  );
  assert.equal(withBounds.errors, undefined, JSON.stringify(withBounds.errors));
  const saved = parseField(withBounds, 'recordLabResult');
  assert.equal(saved.abnormalFlag, 'High');
  labResultId = saved.id;
});

await check('Receptionist, Pharmacist, Admin, and Clinic B cannot view LabResult or S3 file; Doctor gets signed GET', async () => {
  for (const tok of [null, tokens.recA, tokens.pharmA, tokens.adminA, tokens.docB]) {
    const rList = await gql(tok, 'query($p: ID) { listPatientLabResults(patientId: $p) }', {
      p: patientId,
    });
    assert.ok(Array.isArray(rList.errors) && rList.errors.length > 0);
    const rUrl = await gql(tok, 'query($id: ID!) { getLabReportViewUrl(labResultId: $id) }', {
      id: labResultId,
    });
    assert.ok(Array.isArray(rUrl.errors) && rUrl.errors.length > 0);
  }

  const okUrl = await gql(tokens.docA, 'query($id: ID!) { getLabReportViewUrl(labResultId: $id) }', {
    id: labResultId,
  });
  assert.equal(okUrl.errors, undefined);
  viewUrl = parseField(okUrl, 'getLabReportViewUrl').viewUrl;
  const getResp = await fetch(viewUrl);
  assert.equal(getResp.status, 200);
  const body = await getResp.text();
  assert.ok(body.startsWith('%PDF-1.4'));
});

await check('Clinic A Admin AuditLog records lab activity without leaking result values or URLs', async () => {
  const logsRes = await gql(tokens.adminA, 'query { listClinicAuditLogs }');
  assert.equal(logsRes.errors, undefined);
  const logs = parseField(logsRes, 'listClinicAuditLogs');
  const raw = JSON.stringify(logs);
  assert.ok(logs.some((l) => l.resourceId && l.outcome === 'Allowed'));
  assert.ok(logs.some((l) => l.outcome === 'Denied'));
  assert.equal(raw.includes('Lab Verify Patient'), false);
  assert.equal(raw.includes('Amz-Signature'), false);
});

console.log(`ALL ${passed} LIVE LAB CHECKS PASSED.`);
