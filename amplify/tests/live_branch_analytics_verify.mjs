// File: amplify/tests/live_branch_analytics_verify.mjs
// Purpose: Live Cognito + AppSync + DynamoDB verification for Branches, PlatformAdmin vs Doctor Clinic Admin, CrossBranchDoctorRead audit, Doctor-only diagnoses, and refund due parity.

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
  console.error('Set TEST_USER_PASSWORD env var before running live_branch_analytics_verify.mjs.');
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
  record(
    name,
    allowed,
    allowed ? 'Allowed' : `UNEXPECTED DENY: ${JSON.stringify(res.json?.errors ?? res.json)}`,
  );
  return allowed;
}

async function main() {
  const ts = Date.now();
  const platformAdmin = await signIn('admin@veayos.test');
  const docA = await signIn('doctor@clinic-a.veayos.test');
  const docB = await signIn('doctor@clinic-b.veayos.test');
  const recA = await signIn('receptionist@clinic-a.veayos.test');
  const pharmA = await signIn('pharmacist@clinic-a.veayos.test');

  // 1. PlatformAdmin vs Clinic Admin (Doctor) strict separation
  const allClinicsPlat = await gql(platformAdmin, 'query { listAllClinics }');
  expectAllowed('PlatformAdmin: lists all clinics', allClinicsPlat);
  const platClinicIds = (parseField(allClinicsPlat, 'listAllClinics') ?? []).map((c) => c.clinicId);
  record(
    'PlatformAdmin: sees multiple clinics (including non-clinic-a)',
    platClinicIds.includes('clinic-a') &&
      platClinicIds.length >= 2 &&
      platClinicIds.some((c) => c !== 'clinic-a'),
    platClinicIds.join(','),
  );

  const clinicsForDocA = await gql(docA, 'query { listAllClinics }');
  expectAllowed('Doctor Clinic Admin A: listAllClinics returns own clinic only', clinicsForDocA);
  const docAClinics = (parseField(clinicsForDocA, 'listAllClinics') ?? []).map((c) => c.clinicId);
  record(
    'Doctor Clinic Admin A: strictly locked to clinic-a (cannot see clinic-b)',
    docAClinics.length === 1 && docAClinics[0] === 'clinic-a',
    docAClinics.join(','),
  );

  expectDenied(
    'Doctor Clinic Admin A: cannot read clinic-b branches',
    await gql(docA, 'query($c: String) { listClinicBranches(clinicId: $c) }', { c: 'clinic-b' }),
  );
  expectDenied(
    'Doctor Clinic Admin A: cannot read clinic-b staff',
    await gql(docA, 'query($c: String) { listClinicStaff(clinicId: $c) }', { c: 'clinic-b' }),
  );
  expectDenied(
    'Doctor Clinic Admin A: cannot read clinic-b audit logs',
    await gql(docA, 'query($c: String) { listClinicAuditLogs(clinicId: $c) }', { c: 'clinic-b' }),
  );
  expectDenied(
    'Doctor Clinic Admin A: cannot read clinic-b reports',
    await gql(docA, 'query($c: String) { getClinicReports(clinicId: $c) }', { c: 'clinic-b' }),
  );
  expectDenied(
    'Doctor Clinic Admin A: cannot update clinic-b settings',
    await gql(docA, 'mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }', {
      p: JSON.stringify({ clinicId: 'clinic-b', name: 'Hijack', defaultConsultFeePaise: 100 }),
    }),
  );
  expectDenied(
    'Doctor Clinic Admin A: cannot access PlatformAdmin PITR getBackupStatus',
    await gql(docA, 'query { getBackupStatus }'),
  );
  expectDenied(
    'Doctor Clinic Admin B: cannot create PlatformAdmin account',
    await gql(docB, 'mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }', {
      p: JSON.stringify({
        clinicId: 'VEAYOS',
        name: 'Rogue Platform',
        email: `rogue-${ts}@veayos.test`,
        role: 'PlatformAdmin',
        provisionCognito: false,
      }),
    }),
  );

  expectAllowed('PlatformAdmin: reads PITR backup status (includes Branch)', await gql(platformAdmin, 'query { getBackupStatus }'));
  const bkp = parseField(await gql(platformAdmin, 'query { getBackupStatus }'), 'getBackupStatus');
  record(
    'PlatformAdmin: PITR active across all tables (25+)',
    bkp?.allPitrEnabled === true && bkp?.pitrEnabledCount >= 25 && bkp?.pitrEnabledCount === bkp?.pitrTotalChecked,
    `${bkp?.pitrEnabledCount}/${bkp?.pitrTotalChecked}`,
  );

  expectDenied('PlatformAdmin: cannot list clinic patients', await gql(platformAdmin, 'query { listClinicPatients }'));
  expectDenied('PlatformAdmin: cannot read clinic bills', await gql(platformAdmin, 'query { listClinicBills }'));
  expectDenied('PlatformAdmin: cannot read lab orders', await gql(platformAdmin, 'query { listClinicLabOrders }'));

  // 2. Create West Branch under clinic-a and branch-scoped Cognito staff
  const westBranchId = 'clinic-a__west';
  const mainBranchId = 'clinic-a__default';
  const brRes = await gql(docA, 'mutation($p: AWSJSON!) { createOrUpdateBranch(payloadJson: $p) }', {
    p: JSON.stringify({
      id: westBranchId,
      clinicId: 'clinic-a',
      name: 'West Branch',
      code: 'WEST',
      opdTimings: 'Mon-Sat 14:00-20:00',
      isActive: true,
    }),
  });
  expectAllowed('Doctor Clinic Admin A: creates/updates West Branch in own clinic', brRes);

  const westDocEmail = `west-doc-${ts}@clinic-a.veayos.test`;
  const westRecEmail = `west-rec-${ts}@clinic-a.veayos.test`;
  const mainDocEmail = `main-doc-${ts}@clinic-a.veayos.test`;
  const wDocCreate = await gql(docA, 'mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: 'clinic-a',
      name: `Dr West ${ts}`,
      email: westDocEmail,
      role: 'Doctor',
      regNumber: `MP/WEST/${ts}`,
      assignedBranchIds: [westBranchId],
      defaultBranchId: westBranchId,
      tempPassword: PASSWORD,
      provisionCognito: true,
    }),
  });
  const mDocCreate = await gql(docA, 'mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: 'clinic-a',
      name: `Dr Main Only ${ts}`,
      email: mainDocEmail,
      role: 'Doctor',
      regNumber: `MP/MAIN/${ts}`,
      assignedBranchIds: [mainBranchId],
      defaultBranchId: mainBranchId,
      tempPassword: PASSWORD,
      provisionCognito: true,
    }),
  });
  const wRecCreate = await gql(docA, 'mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: 'clinic-a',
      name: `Rec West ${ts}`,
      email: westRecEmail,
      role: 'Receptionist',
      assignedBranchIds: [westBranchId],
      defaultBranchId: westBranchId,
      tempPassword: PASSWORD,
      provisionCognito: true,
    }),
  });
  expectAllowed('Doctor Clinic Admin A: creates Cognito-backed West Branch Doctor', wDocCreate);
  expectAllowed('Doctor Clinic Admin A: creates Cognito-backed Main-Only Doctor', mDocCreate);
  expectAllowed('Doctor Clinic Admin A: creates Cognito-backed West Branch Receptionist', wRecCreate);
  const wDocId = parseField(wDocCreate, 'createClinicStaff')?.id;
  const mDocId = parseField(mDocCreate, 'createClinicStaff')?.id;
  const wRecId = parseField(wRecCreate, 'createClinicStaff')?.id;

  const westDoc = await signIn(westDocEmail);
  const mainOnlyDoc = await signIn(mainDocEmail);
  const westRec = await signIn(westRecEmail);

  // Verify listMyBranches isolates assigned branches
  const wDocBranches = parseField(await gql(westDoc, 'query { listMyBranches }'), 'listMyBranches') ?? [];
  record(
    'Branch scoping: westDoc listMyBranches returns only West Branch',
    wDocBranches.length === 1 && wDocBranches[0].id === westBranchId,
    wDocBranches.map((b) => b.id).join(','),
  );
  const mainDocBranches = parseField(await gql(mainOnlyDoc, 'query { listMyBranches }'), 'listMyBranches') ?? [];
  record(
    'Branch scoping: Main-only Doctor sees Main Branch (not unassigned West Branch)',
    mainDocBranches.length === 1 && mainDocBranches[0].id === mainBranchId && !mainDocBranches.some((b) => b.id === westBranchId),
    mainDocBranches.map((b) => b.id).join(','),
  );

  // 3. Seed Main Branch operational records & verify clinic-level sharing vs branch isolation
  const secretName = `BranchPat-${ts}`;
  const secretPhone = '9000007777';
  const secretPrivateNote = `PRIVATE_MAIN_BRANCH_${ts}`;
  const patRes = await gql(recA, 'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }', {
    p: JSON.stringify({
      uhid: `BR-${ts}`,
      name: secretName,
      ageYears: 41,
      sex: 'Female',
      phone: secretPhone,
      consentAccepted: true,
    }),
  });
  expectAllowed('Main Branch Receptionist: creates clinic-shared Patient', patRes);
  const patId = parseField(patRes, 'createPatientRecord')?.id;
  assert.ok(patId);

  expectAllowed(
    'Main Branch Doctor: adds clinic-shared Penicillin Allergy',
    await gql(docA, 'mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }', {
      p: JSON.stringify({ patientId: patId, allergen: 'Penicillin', type: 'Drug', severity: 'Severe' }),
    }),
  );

  const mainQueueRes = await gql(recA, 'mutation($p: ID!, $d: String!, $b: String) { createQueueToken(patientId: $p, doctorId: $d, branchId: $b) }', {
    p: patId,
    d: 'doc-main',
    b: mainBranchId,
  });
  expectAllowed('Main Branch Receptionist: creates Main Branch queue token', mainQueueRes);
  const mainQueueId = parseField(mainQueueRes, 'createQueueToken')?.id;

  const mainDraftRes = await gql(docA, 'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: patId,
      branchId: mainBranchId,
      queueEntryId: mainQueueId,
      chiefComplaint: 'Main branch sore throat',
      diagnosisText: 'Acute tonsillitis',
      icd10Code: 'J03.9',
      privateNoteText: secretPrivateNote,
    }),
  });
  expectAllowed('Main Branch Doctor: creates Main Branch visit with J03.9 & privateNote', mainDraftRes);
  const mainVisitId = parseField(mainDraftRes, 'saveConsultationDraft')?.id;

  const mainLabOrderRes = await gql(docA, 'mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }', {
    p: JSON.stringify({ visitId: mainVisitId, patientId: patId, branchId: mainBranchId, testName: 'CBC', category: 'Pathology', priority: 'Routine' }),
  });
  expectAllowed('Main Branch Doctor: creates Main Branch lab order', mainLabOrderRes);

  // Branch isolation checks on non-Doctor / write paths
  expectDenied(
    'Cross-branch queue: West Receptionist cannot list Main Branch queue',
    await gql(westRec, 'query($b: String) { listClinicQueueEntries(branchId: $b) }', { b: mainBranchId }),
  );
  if (mainQueueId) {
    expectDenied(
      'Cross-branch queue: West Receptionist cannot update Main Branch queue status',
      await gql(westRec, 'mutation($id: ID!, $s: String!) { updateQueueEntryStatus(queueEntryId: $id, status: $s) }', {
        id: mainQueueId,
        s: 'Done',
      }),
    );
  }
  expectDenied(
    'Cross-branch consult write: West Doctor cannot edit Main Branch draft visit',
    await gql(westDoc, 'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }', {
      p: JSON.stringify({ visitId: mainVisitId, patientId: patId, branchId: mainBranchId, chiefComplaint: 'Tamper' }),
    }),
  );
  expectDenied(
    'Cross-branch lab write: West Doctor cannot order lab linked to Main Branch visit on Main Branch',
    await gql(westDoc, 'mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }', {
      p: JSON.stringify({ visitId: mainVisitId, patientId: patId, branchId: mainBranchId, testName: 'CRP' }),
    }),
  );

  // Clinic-level sharing + allergy guard on West Branch
  const westPatients = parseField(await gql(westDoc, 'query { listClinicPatients }'), 'listClinicPatients') ?? [];
  record('Clinic-shared Patient visible in West Branch', westPatients.some((p) => p.id === patId));

  const westRxRes = await gql(westDoc, 'mutation($p: AWSJSON!) { createPrescriptionDraft(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: patId,
      branchId: westBranchId,
      items: [{ medicineId: 'med-amox', medicineName: 'TestAmox 500', genericName: 'Amoxicillin', drugClass: 'Penicillin', dose: '500mg', frequency: '1-0-1', durationDays: 5, quantity: 10, dispensedQuantity: 0 }],
    }),
  });
  expectAllowed('West Doctor: creates West Branch Rx draft for shared patient', westRxRes);
  const westRxId = parseField(westRxRes, 'createPrescriptionDraft')?.id;
  expectDenied(
    'Clinic-wide Allergy check on West Branch: Penicillin allergy blocks Amoxicillin without override',
    await gql(westDoc, 'mutation($id: ID!) { signPrescription(prescriptionId: $id) }', { id: westRxId }),
  );

  // 4. Doctor Cross-Branch READ + CrossBranchDoctorRead AuditLog (zero PII)
  const crossHist = await gql(westDoc, 'query($p: ID!) { getPatientClinicalHistory(patientId: $p) }', { p: patId });
  expectAllowed('Cross-branch Doctor READ: West Doctor reads shared clinical history + Main visits', crossHist);
  const crossBundle = await gql(westDoc, 'query($id: ID!) { getConsultationBundle(visitId: $id) }', { id: mainVisitId });
  expectAllowed('Cross-branch Doctor READ: West Doctor reads Main Branch consultation bundle', crossBundle);
  const crossLabs = await gql(westDoc, 'query($p: ID) { listClinicLabOrders(patientId: $p) }', { p: patId });
  expectAllowed('Cross-branch Doctor READ: West Doctor reads Main Branch lab orders', crossLabs);
  const crossLabRes = await gql(westDoc, 'query($p: ID) { listPatientLabResults(patientId: $p) }', { p: patId });
  expectAllowed('Cross-branch Doctor READ: West Doctor reads Main Branch lab results', crossLabRes);
  expectDenied(
    'Cross-clinic READ still blocked: Clinic B Doctor cannot read Clinic A clinical history',
    await gql(docB, 'query($p: ID!) { getPatientClinicalHistory(patientId: $p) }', { p: patId }),
  );

  const audits = parseField(await gql(docA, 'query { listClinicAuditLogs }'), 'listClinicAuditLogs') ?? [];
  const crossAudits = audits.filter((a) => a.action === 'CrossBranchDoctorRead');
  const rawAudits = JSON.stringify(crossAudits);
  record(
    'CrossBranchDoctorRead AuditLog written without patient PII or private note',
    crossAudits.length >= 2 &&
      !rawAudits.includes(secretName) &&
      !rawAudits.includes(secretPhone) &&
      !rawAudits.includes(secretPrivateNote),
    `count=${crossAudits.length}`,
  );

  // 5. Doctor-only commonDiagnoses & Branch Analytics + zero PII
  const westVisitRes = await gql(westDoc, 'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: patId,
      branchId: westBranchId,
      chiefComplaint: 'West branch fever',
      diagnosisText: 'West Fever Diagnosis',
      icd10Code: 'R50.9',
    }),
  });
  expectAllowed('West Doctor: creates West Branch consultation', westVisitRes);
  const westVisitId = parseField(westVisitRes, 'saveConsultationDraft')?.id;
  expectAllowed('West Doctor: signs West Branch visit', await gql(westDoc, 'mutation($id: ID!) { signVisit(visitId: $id) }', { id: westVisitId }));

  const westDocRepRes = await gql(westDoc, 'query { getClinicReports }');
  expectAllowed('Doctor Analytics: West Doctor reads West Branch analytics', westDocRepRes);
  const westDocRep = parseField(westDocRepRes, 'getClinicReports');
  const westDiags = westDocRep?.commonDiagnoses ?? [];
  const repStr = JSON.stringify(westDocRep);
  record(
    'Doctor Analytics: returns West commonDiagnoses (R50.9), excludes Main J03.9, and hides PII',
    westDiags.some((d) => d.icd10Code === 'R50.9') &&
      !westDiags.some((d) => d.icd10Code === 'J03.9') &&
      !repStr.includes(secretName) &&
      !repStr.includes(secretPhone) &&
      !repStr.includes(patId),
    `diags=${westDiags.length}, netCollected=${westDocRep?.netCollectedPaise}`,
  );

  expectDenied(
    'Doctor Analytics: Main-only Doctor cannot query West Branch reports',
    await gql(mainOnlyDoc, 'query($b: String) { getClinicReports(branchId: $b) }', { b: westBranchId }),
  );

  const docMainRepRes = await gql(docA, 'query { getClinicReports }');
  const platRepRes = await gql(platformAdmin, 'query($c: String) { getClinicReports(clinicId: $c) }', { c: 'clinic-a' });
  expectAllowed('Doctor Analytics: Main Doctor reads zero-PII clinic report', docMainRepRes);
  expectAllowed('PlatformAdmin Analytics: reads zero-PII clinic-a report', platRepRes);
  record(
    'commonDiagnoses strictly excluded from PlatformAdmin (and included only for Doctors)',
    (parseField(platRepRes, 'getClinicReports')?.commonDiagnoses ?? []).length === 0,
  );

  for (const [label, tok] of [
    ['Receptionist', recA],
    ['Pharmacist', pharmA],
  ]) {
    expectDenied(`Analytics RBAC: ${label} denied getClinicReports`, await gql(tok, 'query { getClinicReports }'));
  }

  // 6. Refund + Due + Branch billing isolation live check
  await gql(docA, 'mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }', {
    p: JSON.stringify({ clinicId: 'clinic-a', name: 'Test Clinic A', defaultConsultFeePaise: 50000, gstRatePct: 5, gstin: '27TESTG1234F1Z5' }),
  });
  const gstBillRes = await gql(recA, 'mutation($p: AWSJSON!) { createOrPayBill(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: patId,
      branchId: mainBranchId,
      items: [{ description: 'Main Consult Refund Check', qty: 1, unitPricePaise: 50000, discountPaise: 0, gstPct: 0 }],
    }),
  });
  expectAllowed('Billing Main Branch: creates GST bill (52500 paise)', gstBillRes);
  const bill = parseField(gstBillRes, 'createOrPayBill');
  expectDenied(
    'Cross-branch Billing: West Receptionist cannot list Main Branch bill or pay it',
    await gql(westRec, 'mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }', {
      p: JSON.stringify({ billId: bill.id, mode: 'Cash', amountPaise: 1000 }),
    }),
  );
  expectAllowed(
    'Billing: pays full 52500 (UPI 20000 + Cash 32500) -> due=0',
    await gql(recA, 'mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }', {
      p: JSON.stringify({ billId: bill.id, mode: 'UPI', amountPaise: 20000, referenceNumber: `UTR-${ts}` }),
    }),
  );
  const fullPaid = await gql(recA, 'mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }', {
    p: JSON.stringify({ billId: bill.id, mode: 'Cash', amountPaise: 32500 }),
  });
  assert.equal(parseField(fullPaid, 'recordBillPayment')?.bill?.duePaise, 0);

  const refRes = await gql(recA, 'mutation($p: AWSJSON!) { recordBillRefund(payloadJson: $p) }', {
    p: JSON.stringify({ billId: bill.id, mode: 'Cash', amountPaise: 5000, reason: 'Live refund parity test' }),
  });
  expectAllowed('Billing: Cash refund (5000 paise) succeeds', refRes);
  const afterRefBill = parseField(refRes, 'recordBillRefund')?.bill;
  record(
    'Billing Refund Math: billed=52500, paid(gross)=52500, refunded=5000, due=0 (adjustment refund does not re-open debt)',
    afterRefBill?.totalPaise === 52500 &&
      afterRefBill?.paidPaise === 52500 &&
      afterRefBill?.refundedPaise === 5000 &&
      afterRefBill?.duePaise === 0,
    `bill=${afterRefBill?.billNumber}, paid=${afterRefBill?.paidPaise}, ref=${afterRefBill?.refundedPaise}, due=${afterRefBill?.duePaise}`,
  );

  // Concurrent double-refund guard: remaining refundable = 47500; two 30000 concurrent refunds -> only 1 succeeds
  const [rc1, rc2] = await Promise.all([
    gql(recA, 'mutation($p: AWSJSON!) { recordBillRefund(payloadJson: $p) }', {
      p: JSON.stringify({ billId: bill.id, mode: 'Cash', amountPaise: 30000, reason: 'Concurrent 1' }),
    }),
    gql(recA, 'mutation($p: AWSJSON!) { recordBillRefund(payloadJson: $p) }', {
      p: JSON.stringify({ billId: bill.id, mode: 'Cash', amountPaise: 30000, reason: 'Concurrent 2' }),
    }),
  ]);
  const refundOk = [rc1, rc2].filter((r) => r.ok && !r.json?.errors?.length).length;
  record('Billing Refund Concurrency: only 1 of 2 simultaneous over-limit refunds succeeds', refundOk === 1, `ok=${refundOk}`);

  await gql(docA, 'mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }', {
    p: JSON.stringify({ clinicId: 'clinic-a', name: 'Test Clinic A', defaultConsultFeePaise: 50000, gstRatePct: 0 }),
  });

  // Edit Cognito-backed Doctor (update name, regNumber & multi-branch assignment with Cognito sync)
  if (wDocId) {
    const editDocRes = await gql(
      docA,
      'mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }',
      {
        id: wDocId,
        p: JSON.stringify({
          clinicId: 'clinic-a',
          name: `Dr West Multi ${ts}`,
          role: 'Doctor',
          regNumber: `MP/WEST/UPD/${ts}`,
          assignedBranchIds: [mainBranchId, westBranchId],
          defaultBranchId: mainBranchId,
          syncCognito: true,
        }),
      },
    );
    expectAllowed('Staff Edit: Doctor Clinic Admin updates Cognito Doctor name/reg/branches without immutable clinicId error', editDocRes);
    const updatedDoc = parseField(editDocRes, 'updateClinicStaff');
    record(
      'Staff Edit: multi-branch assignment persisted on Doctor',
      Array.isArray(updatedDoc?.assignedBranchIds) &&
        updatedDoc.assignedBranchIds.includes(mainBranchId) &&
        updatedDoc.assignedBranchIds.includes(westBranchId),
      updatedDoc?.assignedBranchIds?.join(','),
    );
  }

  // Disable temporary West test Cognito accounts via Doctor Clinic Admin (keeping audit history intact)
  if (wDocId) {
    expectAllowed(
      'Staff Disable: temp West Doctor disabled in Cognito + Staff',
      await gql(docA, 'mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }', {
        id: wDocId,
        p: JSON.stringify({ isActive: false, syncCognito: true }),
      }),
    );
  }
  if (wRecId) {
    expectAllowed(
      'Staff Disable: temp West Receptionist disabled in Cognito + Staff',
      await gql(docA, 'mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }', {
        id: wRecId,
        p: JSON.stringify({ isActive: false, syncCognito: true }),
      }),
    );
  }
  if (mDocId) {
    expectAllowed(
      'Staff Disable: temp Main-only Doctor disabled in Cognito + Staff',
      await gql(docA, 'mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }', {
        id: mDocId,
        p: JSON.stringify({ isActive: false, syncCognito: true }),
      }),
    );
  }

  const failed = results.filter((r) => !r.passed).length;
  console.log(`\nSummary: ${results.length - failed}/${results.length} passed, ${failed} failed.`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
