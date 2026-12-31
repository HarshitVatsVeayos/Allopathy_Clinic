// File: amplify/tests/live_security_penetration.mjs
// Purpose: Adversarial security verification against deployed AWS sandbox testing every role, removed Nurse/Branch boundaries, __ServerOnly__ lockouts, and cross-clinic IDOR probes.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  CognitoIdentityProviderClient,
  ListGroupsCommand,
} from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient, ListTablesCommand } from '@aws-sdk/client-dynamodb';
import { fromIni } from '@aws-sdk/credential-providers';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '../..');
const rawDart = fs.readFileSync(path.join(rootDir, 'lib', 'amplify_outputs.dart'), 'utf8');
const config = JSON.parse(rawDart.match(/r'''([\s\S]*?)'''/)[1]);

const REGION = config.auth.aws_region;
const USER_POOL_ID = config.auth.user_pool_id;
const CLIENT_ID = config.auth.user_pool_client_id;
const APPSYNC_URL = config.data.url;
const PASSWORD = process.env.TEST_USER_PASSWORD;
const AWS_PROFILE = process.env.AWS_PROFILE || 'veayos-allopathy';

if (!PASSWORD) {
  console.error('Set TEST_USER_PASSWORD env var before running live_security_penetration.mjs.');
  process.exit(1);
}

const awsCreds = fromIni({ profile: AWS_PROFILE });
const cognito = new CognitoIdentityProviderClient({ region: REGION, credentials: awsCreds });
const ddb = new DynamoDBClient({ region: REGION, credentials: awsCreds });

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
  record(name, denied, denied ? 'Blocked' : 'BREACH: Unexpectedly allowed');
}

function expectAllowed(name, res) {
  const ok = res.ok && !res.json?.errors?.length;
  record(name, ok, ok ? 'Allowed' : `DENIED: ${JSON.stringify(res.json?.errors)}`);
  return ok;
}

async function main() {
  const ts = Date.now();
  const [platform, docA, recA, pharmA, docB, recB, pharmB] = await Promise.all([
    signIn('admin@veayos.test'),
    signIn('doctor@clinic-a.veayos.test'),
    signIn('receptionist@clinic-a.veayos.test'),
    signIn('pharmacist@clinic-a.veayos.test'),
    signIn('doctor@clinic-b.veayos.test'),
    signIn('receptionist@clinic-b.veayos.test'),
    signIn('pharmacist@clinic-b.veayos.test'),
  ]);

  // A. Removed Nurse role & removed Branch infrastructure
  const groupsRes = await cognito.send(new ListGroupsCommand({ UserPoolId: USER_POOL_ID }));
  const groupNames = (groupsRes.Groups ?? []).map((g) => g.GroupName).sort();
  record(
    'Cognito UserPool contains strictly 4 roles and zero Nurse group',
    !groupNames.includes('Nurse') &&
      ['Doctor', 'Pharmacist', 'PlatformAdmin', 'Receptionist'].every((r) => groupNames.includes(r)),
    groupNames.join(','),
  );

  const tablesRes = await ddb.send(new ListTablesCommand({}));
  const branchTables = (tablesRes.TableNames ?? []).filter((t) => t.startsWith('Branch-'));
  record('Zero Branch DynamoDB tables exist in sandbox', branchTables.length === 0, `${branchTables.length} found`);

  expectDenied('Legacy listClinicBranches query blocked', await gql(docA, 'query { listClinicBranches }'));
  expectDenied(
    'Attempting to create removed Nurse staff rejected',
    await gql(docA, 'mutation($c: String!, $n: String!, $e: String!, $r: String!) { createStaffMember(clinicId: $c, name: $n, email: $e, role: $r) }', {
      c: 'clinic-a',
      n: 'Fake Nurse',
      e: `nurse-${ts}@clinic-a.veayos.test`,
      r: 'Nurse',
    }),
  );

  // B. Create fresh target fixtures in Clinic A & Clinic B for cross-clinic probes
  const patARes = await gql(recA, 'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }', {
    p: JSON.stringify({
      uhid: `PEN-A-${ts}`,
      name: `PenPat A ${ts}`,
      ageYears: 35,
      sex: 'Male',
      phone: '9800011001',
      address: 'Clinic A Street',
      abhaNumber: '91-0000-0000-0001',
      dpdpConsentAt: new Date().toISOString(),
    }),
  });
  const patBRes = await gql(recB, 'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }', {
    p: JSON.stringify({
      uhid: `PEN-B-${ts}`,
      name: `PenPat B ${ts}`,
      ageYears: 42,
      sex: 'Female',
      phone: '9800022002',
      dpdpConsentAt: new Date().toISOString(),
    }),
  });
  expectAllowed('Setup Clinic A patient', patARes);
  expectAllowed('Setup Clinic B patient', patBRes);
  const patA = parseField(patARes, 'createPatientRecord');
  const patB = parseField(patBRes, 'createPatientRecord');

  const draftARes = await gql(docA, 'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: patA.id,
      chiefComplaint: 'Chest discomfort',
      diagnosisText: 'Reflux',
      privateNoteText: 'TOP SECRET PRIVATE NOTE SHOULD NEVER LEAK',
      advice: 'Hydrate',
    }),
  });
  expectAllowed('Doctor A creates draft visit with private note', draftARes);
  const visitA = parseField(draftARes, 'saveConsultationDraft');

  const orderARes = await gql(docA, 'mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }', {
    p: JSON.stringify({ patientId: patA.id, visitId: visitA.id, testName: 'CBC', category: 'Pathology' }),
  });
  expectAllowed('Doctor A creates lab order', orderARes);
  const orderA = parseField(orderARes, 'createLabOrderRecord');

  const docDraftRes = await gql(docA, 'mutation($p: AWSJSON!) { saveClinicalDocumentDraft(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: patA.id,
      visitId: visitA.id,
      docType: 'MedicalCertificate',
      title: 'Medical Certificate',
      diagnosisSummary: 'Reflux',
      bodyText: 'Rest 2 days.',
      doctorSignatureLine: 'Dr Test A',
    }),
  });
  expectAllowed('Doctor A saves ClinicalDocument draft', docDraftRes);
  const clinDocA = parseField(docDraftRes, 'saveClinicalDocumentDraft');

  // C. __ServerOnly__ Raw Model Lockout across EVERY role + signed-out
  const rawQueries = [
    'query { listPatients { items { id } } }',
    'query { listVisits { items { id } } }',
    'query { listPrescriptions { items { id } } }',
    'query { listVisitPrivateNotes { items { id } } }',
    'query { listBills { items { id } } }',
    'query { listAuditLogs { items { id } } }',
  ];
  for (const [roleName, tok] of [
    ['Signed-out', null],
    ['PlatformAdmin', platform],
    ['Doctor', docA],
    ['Receptionist', recA],
    ['Pharmacist', pharmA],
  ]) {
    for (const q of rawQueries) {
      expectDenied(`${roleName} blocked from raw AppSync model (${q.split(' ')[2].split('(')[0]})`, await gql(tok, q));
    }
  }

  // D. Cross-clinic Isolation Probes (Clinic A <-> Clinic B across all roles)
  expectDenied('Clinic B Doctor blocked reading Clinic A patient', await gql(docB, 'query($id: ID!) { getPatientRecord(patientId: $id) }', { id: patA.id }));
  expectDenied('Clinic A Doctor blocked reading Clinic B patient', await gql(docA, 'query($id: ID!) { getPatientRecord(patientId: $id) }', { id: patB.id }));
  expectDenied('Clinic B Receptionist blocked updating Clinic A patient', await gql(recB, 'mutation($id: ID!, $p: AWSJSON!) { updatePatientRecord(patientId: $id, payloadJson: $p) }', { id: patA.id, p: JSON.stringify({ name: 'Hacked' }) }));
  expectDenied('Clinic B Doctor blocked adding Allergy to Clinic A patient', await gql(docB, 'mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }', { p: JSON.stringify({ patientId: patA.id, allergen: 'Sulfa' }) }));
  expectDenied('Clinic B Doctor blocked reading Clinic A visit bundle', await gql(docB, 'query($id: ID!) { getConsultationBundle(visitId: $id) }', { id: visitA.id }));
  expectDenied('Clinic B Doctor blocked signing Clinic A visit', await gql(docB, 'mutation($id: ID!) { signVisit(visitId: $id) }', { id: visitA.id }));
  expectDenied('Clinic B Doctor blocked signing Clinic A document', await gql(docB, 'mutation($id: ID!) { signClinicalDocument(documentId: $id) }', { id: clinDocA.id }));
  expectDenied('Clinic B Receptionist blocked creating queue token for Clinic A patient', await gql(recB, 'mutation($p: ID!, $d: String!) { createQueueToken(patientId: $p, doctorId: $d) }', { p: patA.id, d: 'doc-b' }));
  expectDenied('Clinic B Doctor blocked setting Clinic A queue mode', await gql(docB, 'mutation($m: String!, $c: String) { setClinicQueueMode(queueOwnershipMode: $m, clinicId: $c) }', { m: 'DoctorLed', c: 'clinic-a' }));
  expectDenied('Clinic B Doctor blocked reading Clinic A analytics', await gql(docB, 'query($c: String) { getClinicReports(clinicId: $c) }', { c: 'clinic-a' }));
  expectDenied('Clinic B Doctor blocked reading Clinic A staff', await gql(docB, 'query($c: String) { listClinicStaff(clinicId: $c) }', { c: 'clinic-a' }));
  expectDenied('Clinic B Doctor blocked listing Clinic A audit logs', await gql(docB, 'query($c: String) { listClinicAuditLogs(clinicId: $c) }', { c: 'clinic-a' }));
  expectDenied('Clinic A Pharmacist blocked reading Clinic B patient', await gql(pharmA, 'query($id: ID!) { getPatientRecord(patientId: $id) }', { id: patB.id }));

  // E. PlatformAdmin Zero-Clinical-Data Isolation
  for (const [label, q, vars] of [
    ['listClinicPatients', 'query { listClinicPatients }', {}],
    ['getPatientRecord', 'query($id: ID!) { getPatientRecord(patientId: $id) }', { id: patA.id }],
    ['getPatientClinicalHistory', 'query($id: ID!) { getPatientClinicalHistory(patientId: $id) }', { id: patA.id }],
    ['getConsultationBundle', 'query($id: ID!) { getConsultationBundle(visitId: $id) }', { id: visitA.id }],
    ['listClinicLabOrders', 'query { listClinicLabOrders }', {}],
    ['listClinicStockBatches', 'query { listClinicStockBatches }', {}],
    ['listClinicBills', 'query { listClinicBills }', {}],
    ['listPrintableFinalisedItems', 'query { listPrintableFinalisedItems }', {}],
    ['getDoctorDashboardMetrics', 'query { getDoctorDashboardMetrics }', {}],
  ]) {
    expectDenied(`PlatformAdmin blocked from ${label}`, await gql(platform, q, vars));
  }
  const repPaRes = await gql(platform, 'query { getClinicReports }');
  expectAllowed('PlatformAdmin reads aggregate zero-PII totals', repPaRes);
  const repPa = parseField(repPaRes, 'getClinicReports');
  record(
    'PlatformAdmin reports omit commonDiagnoses',
    Array.isArray(repPa?.commonDiagnoses) && repPa.commonDiagnoses.length === 0,
    `commonDiagnoses=${repPa?.commonDiagnoses?.length ?? 'missing'}`,
  );

  // F. Receptionist Privilege Escalation Probes & Diagnosis Stripping
  for (const [label, q, vars] of [
    ['addAllergyRecord', 'mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }', { p: JSON.stringify({ patientId: patA.id, allergen: 'Ibuprofen' }) }],
    ['getPatientClinicalHistory', 'query($id: ID!) { getPatientClinicalHistory(patientId: $id) }', { id: patA.id }],
    ['getConsultationBundle', 'query($id: ID!) { getConsultationBundle(visitId: $id) }', { id: visitA.id }],
    ['saveConsultationDraft', 'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }', { p: JSON.stringify({ patientId: patA.id, diagnosisText: 'Hack' }) }],
    ['signVisit', 'mutation($id: ID!) { signVisit(visitId: $id) }', { id: visitA.id }],
    ['recordLabResult', 'mutation($p: AWSJSON!) { recordLabResult(payloadJson: $p) }', { p: JSON.stringify({ labOrderId: orderA.id, valueText: '99' }) }],
    ['importLabPartnerResults', 'mutation($f: String!, $r: String!) { importLabPartnerResults(format: $f, rawPayload: $r) }', { f: 'TEST_CSV_V1', r: 'bad' }],
    ['listClinicStockBatches', 'query { listClinicStockBatches }', {}],
    ['saveClinicalDocumentDraft', 'mutation($p: AWSJSON!) { saveClinicalDocumentDraft(payloadJson: $p) }', { p: JSON.stringify({ patientId: patA.id, docType: 'MedicalCertificate', title: 'Bad', bodyText: 'Bad' }) }],
    ['approveLetterheadVersion', 'mutation($id: ID!) { approveLetterheadVersion(letterheadId: $id) }', { id: 'fake-id' }],
    ['manageClinicPermit', 'mutation($p: AWSJSON!) { manageClinicPermit(payloadJson: $p) }', { p: JSON.stringify({ action: 'add', permitName: 'Bad', permitNumber: '1' }) }],
    ['saveDoctorProfileAndClinic', 'mutation($p: AWSJSON!) { saveDoctorProfileAndClinic(payloadJson: $p) }', { p: JSON.stringify({ doctorName: 'Bad', clinicName: 'Bad' }) }],
    ['listClinicAuditLogs', 'query { listClinicAuditLogs }', {}],
    ['getBackupStatus', 'query { getBackupStatus }', {}],
    ['setClinicInventoryAccess', 'mutation($c: String!, $e: Boolean!) { setClinicInventoryAccess(clinicId: $c, inventoryEnabled: $e) }', { c: 'clinic-a', e: false }],
  ]) {
    expectDenied(`Receptionist blocked from ${label}`, await gql(recA, q, vars));
  }

  // Sign visitA cleanly as Doctor A and verify Receptionist gets NO diagnosisText or private note in Print Rx
  expectAllowed('Doctor A signs visitA', await gql(docA, 'mutation($id: ID!) { signVisit(visitId: $id) }', { id: visitA.id }));
  const recPrintRes = await gql(recA, 'query { listPrintableFinalisedItems }');
  expectAllowed('Receptionist reads listPrintableFinalisedItems', recPrintRes);
  const recItems = parseField(recPrintRes, 'listPrintableFinalisedItems')?.prescriptions ?? [];
  const recVisit = recItems.find((x) => x.visitId === visitA.id);
  record(
    'Receptionist Print Rx strips diagnosisText and excludes TOP SECRET private note',
    Boolean(recVisit) && !recVisit.diagnosisText && !JSON.stringify(recPrintRes.json).includes('TOP SECRET PRIVATE NOTE'),
    `diagnosisText="${recVisit?.diagnosisText ?? ''}"`,
  );

  // G. Pharmacist Privilege Escalation Probes & DPDP Masking
  const pharmPatRes = await gql(pharmA, 'query($id: ID!) { getPatientRecord(patientId: $id) }', { id: patA.id });
  expectAllowed('Pharmacist reads Patient A via getPatientRecord', pharmPatRes);
  const pharmPat = parseField(pharmPatRes, 'getPatientRecord');
  record(
    'Pharmacist DPDP masking hides phone, address & ABHA while showing name & UHID',
    pharmPat?.name === `PenPat A ${ts}` &&
      String(pharmPat?.phone ?? '').includes('•') &&
      !String(pharmPat?.address ?? '').includes('Clinic A Street') &&
      !String(pharmPat?.abhaNumber ?? '').includes('91-0000'),
    `phone=${pharmPat?.phone}, address=${pharmPat?.address}`,
  );

  for (const [label, q, vars] of [
    ['createPatientRecord', 'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }', { p: JSON.stringify({ uhid: `BH-${ts}`, name: 'Hack', ageYears: 20, sex: 'Male', phone: '9999999999', consentAccepted: true }) }],
    ['createQueueToken', 'mutation($p: ID!, $d: String!) { createQueueToken(patientId: $p, doctorId: $d) }', { p: patA.id, d: 'doc-a' }],
    ['recordVitalsRecord', 'mutation($p: ID!, $pl: AWSJSON!) { recordVitalsRecord(patientId: $p, payloadJson: $pl) }', { p: patA.id, pl: JSON.stringify({ pulseBpm: 72 }) }],
    ['getConsultationBundle', 'query($id: ID!) { getConsultationBundle(visitId: $id) }', { id: visitA.id }],
    ['createLabOrderRecord', 'mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }', { p: JSON.stringify({ patientId: patA.id, testName: 'Bad' }) }],
    ['saveClinicalDocumentDraft', 'mutation($p: AWSJSON!) { saveClinicalDocumentDraft(payloadJson: $p) }', { p: JSON.stringify({ patientId: patA.id, docType: 'MedicalCertificate', title: 'Bad', bodyText: 'Bad' }) }],
    ['listClinicAuditLogs', 'query { listClinicAuditLogs }', {}],
    ['getBackupStatus', 'query { getBackupStatus }', {}],
    ['setClinicQueueMode', 'mutation($m: String!) { setClinicQueueMode(queueOwnershipMode: $m) }', { m: 'DoctorLed' }],
  ]) {
    expectDenied(`Pharmacist blocked from ${label}`, await gql(pharmA, q, vars));
  }

  // H. Doctor Blocked from PlatformAdmin & Pharmacist-Only Ops
  for (const [label, q, vars] of [
    ['getBackupStatus', 'query { getBackupStatus }', {}],
    ['suggestClinicId', 'query { suggestClinicId }', {}],
    ['listProvisionedWorkspaces', 'query { listProvisionedWorkspaces }', {}],
    ['setClinicInventoryAccess', 'mutation($c: String!, $e: Boolean!) { setClinicInventoryAccess(clinicId: $c, inventoryEnabled: $e) }', { c: 'clinic-a', e: false }],
    ['createStockBatchRecord', 'mutation($p: AWSJSON!) { createStockBatchRecord(payloadJson: $p) }', { p: JSON.stringify({ medicineId: 'm1', batchNumber: 'B1', expiryDate: '2029-01-01', quantityOnHand: 5, lowStockThreshold: 1, mrpPaise: 100 }) }],
    ['recordPurchaseEntry', 'mutation($p: AWSJSON!) { recordPurchaseEntry(payloadJson: $p) }', { p: JSON.stringify({ supplierId: 's1', invoiceNumber: 'I1', invoiceDate: '2026-12-31', items: [] }) }],
  ]) {
    expectDenied(`Doctor blocked from ${label}`, await gql(docA, q, vars));
  }

  const failed = results.filter((r) => !r.passed);
  console.log(`\nPENETRATION SUMMARY: ${results.length - failed.length}/${results.length} passed, ${failed.length} failed.`);
  if (failed.length > 0) process.exit(1);
}

main().catch((err) => {
  console.error('Fatal error:', err);
  process.exit(1);
});
