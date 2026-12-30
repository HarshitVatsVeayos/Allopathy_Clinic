// File: amplify/tests/live_document_verify.mjs
// Purpose: Live Cognito + AppSync + DynamoDB verification for Medical/Fitness/Referral documents & templates.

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
  throw new Error('Set TEST_USER_PASSWORD before running live_document_verify.mjs.');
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
  const secretPrivateNote = `SECRET_DOC_PRIVATE_NOTE_${ts}`;

  // Create patient + visit with diagnosis + Doctor private note
  const patRes = await gql(
    tokens['clinic-a'].Receptionist,
    `mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }`,
    {
      p: JSON.stringify({
        uhid: `DOC-A-${ts}`,
        name: `Doc Live Pat ${ts}`,
        ageYears: 38,
        sex: 'Male',
        phone: '9000000955',
        consentAccepted: true,
      }),
    },
  );
  expectAllowed('Patient: create Clinic A test patient', patRes);
  const patId = parseField(patRes, 'createPatientRecord')?.id;
  assert.ok(patId);

  const visRes = await gql(
    tokens['clinic-a'].Doctor,
    `mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }`,
    {
      p: JSON.stringify({
        patientId: patId,
        chiefComplaint: 'Fever and myalgia',
        diagnosisText: 'Acute febrile illness',
        icd10Code: 'R50.9',
        advice: 'Adequate hydration',
        privateNoteText: secretPrivateNote,
      }),
    },
  );
  expectAllowed('Visit: Doctor saves draft with VisitPrivateNote', visRes);
  const visitId = parseField(visRes, 'saveConsultationDraft')?.id;
  assert.ok(visitId);

  // 1. RBAC negative checks across signed-out, Nurse, Receptionist, Pharmacist, Admin, and Clinic B
  const tplListQ = `query($dt: String) { listClinicDocumentTemplates(docType: $dt) }`;
  const tplSaveMut = `mutation($p: AWSJSON!) { saveClinicDocumentTemplate(payloadJson: $p) }`;
  const prepQ = `query($v: ID!, $dt: String!, $t: ID) { prepareDocumentFromVisit(visitId: $v, docType: $dt, templateId: $t) }`;
  const saveDocMut = `mutation($p: AWSJSON!) { saveClinicalDocumentDraft(payloadJson: $p) }`;
  const signDocMut = `mutation($id: ID!, $s: String) { signClinicalDocument(documentId: $id, signatureText: $s) }`;
  const corrDocMut = `mutation($id: ID!, $r: String!) { createClinicalDocumentCorrection(documentId: $id, reason: $r) }`;
  const listDocsQ = `query($p: ID!) { listPatientClinicalDocuments(patientId: $p) }`;
  const printQ = `query($id: ID!) { getClinicalDocumentPrintBundle(documentId: $id) }`;

  expectDenied('Docs: Signed-out list templates rejected', await gql(null, tplListQ, {}));
  expectDenied('Docs: Signed-out prepare from visit rejected', await gql(null, prepQ, { v: visitId, dt: 'MedicalCertificate' }));
  for (const [label, tok] of [
    ['Admin', veayosAdmin],
    ['Nurse', tokens['clinic-a'].Nurse],
    ['Receptionist', tokens['clinic-a'].Receptionist],
    ['Pharmacist', tokens['clinic-a'].Pharmacist],
    ['Doctor B', tokens['clinic-b'].Doctor],
  ]) {
    expectDenied(`Docs: ${label} cannot prepare from Clinic A visit`, await gql(tok, prepQ, { v: visitId, dt: 'MedicalCertificate' }));
    expectDenied(`Docs: ${label} cannot list Clinic A patient docs`, await gql(tok, listDocsQ, { p: patId }));
    if (label !== 'Doctor B') {
      expectDenied(`Docs: ${label} cannot save document template`, await gql(tok, tplSaveMut, { p: JSON.stringify({ docType: 'MedicalCertificate', name: `D-${label}`, titleText: 'MC', bodyTemplate: 'Hello' }) }));
    }
  }

  // 2. Doctor saves editable template, prefills from visit without private note
  const tplRes = await gql(tokens['clinic-a'].Doctor, tplSaveMut, {
    p: JSON.stringify({
      docType: 'MedicalCertificate',
      name: `Live Leave ${ts}`,
      titleText: 'MEDICAL CERTIFICATE',
      bodyTemplate: 'Certify {{patientName}} ({{uhid}}) seen on {{visitDate}} for {{chiefComplaint}} — Diagnosis: {{diagnosis}}.',
    }),
  });
  expectAllowed('Template: Doctor saves MedicalCertificate template', tplRes);
  const tplId = parseField(tplRes, 'saveClinicDocumentTemplate')?.id;

  const prepRes = await gql(tokens['clinic-a'].Doctor, prepQ, { v: visitId, dt: 'MedicalCertificate', t: tplId });
  expectAllowed('Prefill: Doctor prepares MedicalCertificate from visit', prepRes);
  const prefill = parseField(prepRes, 'prepareDocumentFromVisit');
  record(
    'Prefill: Diagnosis prefilled & private note NEVER present',
    String(prefill?.bodyText ?? '').includes('Acute febrile illness') &&
      !JSON.stringify(prefill).includes(secretPrivateNote),
  );

  // 3. Save draft -> sign -> reject edit -> print bundle (no private note) -> correction v2 -> sign v2
  const draftRes = await gql(tokens['clinic-a'].Doctor, saveDocMut, {
    p: JSON.stringify({
      patientId: patId,
      visitId,
      templateId: tplId,
      docType: 'MedicalCertificate',
      title: prefill.title,
      bodyText: prefill.bodyText,
      diagnosisSummary: prefill.diagnosisSummary,
      restDays: 3,
      unfitFrom: '2026-12-30',
      unfitTo: '2027-01-01',
    }),
  });
  expectAllowed('Document: Doctor saves Draft v1', draftRes);
  const v1 = parseField(draftRes, 'saveClinicalDocumentDraft');
  record('Document: starts Draft v1', v1?.status === 'Draft' && v1?.version === 1);

  expectDenied('Sign: Nurse cannot sign clinical document', await gql(tokens['clinic-a'].Nurse, signDocMut, { id: v1.id, s: 'Nurse sig' }));
  expectDenied('Sign: Doctor B cannot sign Clinic A document', await gql(tokens['clinic-b'].Doctor, signDocMut, { id: v1.id, s: 'Clinic B sig' }));

  const signRes = await gql(tokens['clinic-a'].Doctor, signDocMut, { id: v1.id, s: `Dr. Test Signature ${ts}` });
  expectAllowed('Sign: Doctor signs v1 with signature & regNumber', signRes);
  const signedV1 = parseField(signRes, 'signClinicalDocument');
  record('Sign: status Signed with signatureLabel & doctorRegNumber', signedV1?.status === 'Signed' && Boolean(signedV1?.doctorRegNumber) && Boolean(signedV1?.signatureLabel));

  expectDenied(
    'Immutable: Signed document cannot be edited via saveClinicalDocumentDraft',
    await gql(tokens['clinic-a'].Doctor, saveDocMut, {
      p: JSON.stringify({
        documentId: v1.id,
        patientId: patId,
        visitId,
        docType: 'MedicalCertificate',
        title: 'Tampered Title',
        bodyText: 'Tampered body text',
      }),
    }),
  );

  const printRes = await gql(tokens['clinic-a'].Doctor, printQ, { id: v1.id });
  expectAllowed('Print: Doctor fetches print bundle', printRes);
  const bundleStr = JSON.stringify(parseField(printRes, 'getClinicalDocumentPrintBundle'));
  record('Print: Private note NEVER appears in print bundle', !bundleStr.includes(secretPrivateNote) && !bundleStr.includes('privateNote'));

  const corrRes = await gql(tokens['clinic-a'].Doctor, corrDocMut, { id: v1.id, r: 'Updated rest dates' });
  expectAllowed('Correction: Doctor creates Draft v2 superseding v1', corrRes);
  const v2 = parseField(corrRes, 'createClinicalDocumentCorrection');
  record('Correction: v2 Draft created with parentDocumentId', v2?.version === 2 && v2?.status === 'Draft' && v2?.parentDocumentId === v1.id);

  const signV2Res = await gql(tokens['clinic-a'].Doctor, signDocMut, { id: v2.id, s: `Dr. Test v2 ${ts}` });
  expectAllowed('Correction: Doctor signs v2', signV2Res);

  const auditRes = await gql(veayosAdmin, `query($c: String) { listClinicAuditLogs(clinicId: $c) }`, { c: 'clinic-a' });
  expectAllowed('AuditLog: VEAYOS Admin lists Clinic A logs', auditRes);
  const logs = parseField(auditRes, 'listClinicAuditLogs') ?? [];
  const rawLogs = JSON.stringify(logs);
  record(
    'AuditLog: Document sign & correction logged without private note or PII',
    logs.some((l) => l.action === 'signClinicalDocument') &&
      logs.some((l) => l.action === 'createClinicalDocumentCorrection') &&
      !rawLogs.includes(secretPrivateNote) &&
      !rawLogs.includes('9000000955'),
  );

  const failed = results.filter((r) => !r.passed).length;
  console.log(`\nSummary: ${results.length - failed}/${results.length} passed, ${failed} failed.`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
