// File: amplify/tests/live_c5_verify.mjs
// Purpose: Live AWS sandbox verification for C5 features: Inventory Add-on server gating, Clinic Permits soft-delete, Profile & Clinic changelog, auto-learned Doctor medicines, and zero-medicine Signed Visit in Print Rx.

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
  console.error('Set TEST_USER_PASSWORD env var before running live_c5_verify.mjs.');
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
    throw new Error(`Cognito login failed for ${email}: ${data.__type || data.message || res.status}`);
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
  const docAToken = await signIn('doctor@clinic-a.veayos.test');
  const recAToken = await signIn('receptionist@clinic-a.veayos.test');
  const pharmAToken = await signIn('pharmacist@clinic-a.veayos.test');
  const docBToken = await signIn('doctor@clinic-b.veayos.test');

  // 1. RBAC on new C5 endpoints (signed-out, Receptionist, Pharmacist, wrong clinic)
  expectDenied(
    'Signed-out blocked from setClinicInventoryAccess',
    await gql(null, 'mutation($c: String!, $e: Boolean!) { setClinicInventoryAccess(clinicId: $c, inventoryEnabled: $e) }', {
      c: 'clinic-a',
      e: false,
    }),
  );
  expectDenied(
    'Doctor blocked from setClinicInventoryAccess',
    await gql(docAToken, 'mutation($c: String!, $e: Boolean!) { setClinicInventoryAccess(clinicId: $c, inventoryEnabled: $e) }', {
      c: 'clinic-a',
      e: false,
    }),
  );
  expectDenied(
    'Receptionist blocked from manageClinicPermit',
    await gql(recAToken, 'mutation($p: AWSJSON!) { manageClinicPermit(payloadJson: $p) }', {
      p: JSON.stringify({ action: 'add', permitName: 'Bad', permitNumber: '1' }),
    }),
  );
  expectDenied(
    'Pharmacist blocked from saveDoctorProfileAndClinic',
    await gql(pharmAToken, 'mutation($p: AWSJSON!) { saveDoctorProfileAndClinic(payloadJson: $p) }', {
      p: JSON.stringify({ doctorName: 'Bad', clinicName: 'Bad' }),
    }),
  );

  // 2. New onboarding defaults inventoryEnabled to false
  const sugRes = await gql(platformToken, 'query { suggestClinicId }');
  const freshClinicId = parseField(sugRes, 'suggestClinicId')?.clinicId || `D-${String(ts).slice(-4)}`;
  const onbRes = await gql(platformToken, 'mutation($p: AWSJSON!) { onboardClinicDoctor(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: freshClinicId,
      doctorName: `Dr C5 Live ${ts}`,
      clinicName: `C5 Live Clinic ${ts}`,
      email: `c5-live-${ts}@veayos-synth.test`,
      phone: '9800099001',
      regNumber: `MH-C5-${ts}`,
      qualification: 'MBBS',
      address: '10 Test Ave',
      module: 'Allopathy',
      queueOwnershipMode: 'ReceptionLed',
      onboardingKey: `c5-live-${ts}`,
    }),
  });
  expectAllowed('Onboard fresh clinic without inventoryEnabled', onbRes);
  const onboardedClinic = parseField(onbRes, 'onboardClinicDoctor')?.clinic;
  record(
    'Newly onboarded clinic defaults inventoryEnabled === false',
    onboardedClinic?.inventoryEnabled === false,
    String(onboardedClinic?.inventoryEnabled),
  );

  // 3. Server-enforced Inventory Add-on toggle on clinic-a (always restored to true in finally)
  try {
    const disRes = await gql(
      platformToken,
      'mutation($c: String!, $e: Boolean!) { setClinicInventoryAccess(clinicId: $c, inventoryEnabled: $e) }',
      { c: 'clinic-a', e: false },
    );
    expectAllowed('PlatformAdmin disables clinic-a Inventory Add-on', disRes);
    const disData = parseField(disRes, 'setClinicInventoryAccess');
    record('Returned inventoryEnabled is false', disData?.inventoryEnabled === false, String(disData?.inventoryEnabled));

    expectDenied(
      'Pharmacy stock query blocked when clinic inventoryEnabled=false (Doctor)',
      await gql(docAToken, 'query { listClinicStockBatches }'),
    );
    expectDenied(
      'Pharmacy stock query blocked when clinic inventoryEnabled=false (Pharmacist)',
      await gql(pharmAToken, 'query { listClinicStockBatches }'),
    );
    expectDenied(
      'Creating Pharmacist staff blocked when clinic inventoryEnabled=false',
      await gql(docAToken, 'mutation($c: String!, $n: String!, $e: String!, $r: String!) { createStaffMember(clinicId: $c, name: $n, email: $e, role: $r) }', {
        c: 'clinic-a',
        n: 'Blocked Pharm',
        e: `blocked-pharm-${ts}@clinic-a.veayos.test`,
        r: 'Pharmacist',
      }),
    );

    const enRes = await gql(
      platformToken,
      'mutation($c: String!, $e: Boolean!) { setClinicInventoryAccess(clinicId: $c, inventoryEnabled: $e) }',
      { c: 'clinic-a', e: true },
    );
    expectAllowed('PlatformAdmin re-enables clinic-a Inventory Add-on', enRes);
    expectAllowed(
      'Pharmacy stock query succeeds after enabling Add-on',
      await gql(docAToken, 'query { listClinicStockBatches }'),
    );
  } finally {
    await gql(
      platformToken,
      'mutation($c: String!, $e: Boolean!) { setClinicInventoryAccess(clinicId: $c, inventoryEnabled: $e) }',
      { c: 'clinic-a', e: true },
    );
  }

  // 4. Doctor Profile & Clinic save with changelog + Regulatory Permits add/soft-remove
  const clinicBeforeRes = await gql(docAToken, 'query { getClinicSettings }');
  const clinicBefore = parseField(clinicBeforeRes, 'getClinicSettings');
  const profRes = await gql(docAToken, 'mutation($p: AWSJSON!) { saveDoctorProfileAndClinic(payloadJson: $p) }', {
    p: JSON.stringify({
      doctorName: clinicBefore?.doctorName || 'Dr Test A',
      clinicName: clinicBefore?.name || 'Test Clinic A',
      qualification: clinicBefore?.doctorQualification || 'MBBS, MD',
      regNumber: clinicBefore?.doctorRegNumber || 'MP/2026/A1',
      address: clinicBefore?.address || '12 OPD Road',
      city: 'Pune',
      state: 'Maharashtra',
      pincode: '411001',
      phone: clinicBefore?.phone || '9000000000',
      whatsapp: '9000000000',
    }),
  });
  expectAllowed('Doctor saves Profile & Clinic details', profRes);
  const profClinic = parseField(profRes, 'saveDoctorProfileAndClinic');
  const clinicAfterRes = await gql(docAToken, 'query { getClinicSettings }');
  const clinicAfter = parseField(clinicAfterRes, 'getClinicSettings');
  record(
    'Clinic profileChangeLogJson records update entry',
    Array.isArray(profClinic?.changeLog) &&
      profClinic.changeLog.length > 0 &&
      typeof clinicAfter?.profileChangeLogJson === 'string' &&
      clinicAfter.profileChangeLogJson.length > 2,
    String(clinicAfter?.city ?? profClinic?.city),
  );

  const addPermitRes = await gql(docAToken, 'mutation($p: AWSJSON!) { manageClinicPermit(payloadJson: $p) }', {
    p: JSON.stringify({
      action: 'add',
      permitName: `Live Permit ${ts}`,
      permitNumber: `PRM-${ts}`,
      expiresOn: '2029-12-31',
    }),
  });
  expectAllowed('Doctor adds regulatory permit', addPermitRes);
  const permitStateAfterAdd = parseField(addPermitRes, 'manageClinicPermit');
  const addedPermit = (permitStateAfterAdd?.permits ?? []).find((x) => x.permitNumber === `PRM-${ts}`);
  record('Permit persisted cleanly', Boolean(addedPermit?.id), addedPermit?.id || '');

  if (addedPermit?.id) {
    const remPermitRes = await gql(docAToken, 'mutation($p: AWSJSON!) { manageClinicPermit(payloadJson: $p) }', {
      p: JSON.stringify({ action: 'remove', permitId: addedPermit.id }),
    });
    expectAllowed('Doctor soft-removes regulatory permit', remPermitRes);
    const permitStateAfterRem = parseField(remPermitRes, 'manageClinicPermit');
    const softRow = (permitStateAfterRem?.permits ?? []).find((x) => x.id === addedPermit.id);
    record(
      'Soft-removed permit kept in record with status=removed and history logged',
      softRow?.status === 'removed' && (permitStateAfterRem?.history ?? []).length > 0,
      softRow?.status || '',
    );
  }

  // 5. Auto-learned medicines + Zero-medicine Signed Visit in Print Rx
  const patRes = await gql(docAToken, 'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }', {
    p: JSON.stringify({
      uhid: `C5LIVE-${ts}`,
      name: `C5 Live Pat ${ts}`,
      ageYears: 33,
      sex: 'Female',
      phone: '9800099111',
      dpdpConsentAt: new Date().toISOString(),
    }),
  });
  expectAllowed('Doctor creates fake patient for C5 verification', patRes);
  const patient = parseField(patRes, 'createPatientRecord');

  const customBrand = `C5AutoMed ${ts}`;
  const draftMedRes = await gql(docAToken, 'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: patient.id,
      chiefComplaint: 'Dry throat',
      advice: 'Warm salt gargles',
      rxLines: [
        {
          medicineName: customBrand,
          genericName: 'TestLozenge',
          strength: '10 mg',
          form: 'Tablet',
          dose: '1 tab',
          route: 'Oral',
          frequency: '1-0-1',
          mealTiming: 'After food',
          durationDays: 3,
          quantity: 6,
        },
      ],
    }),
  });
  expectAllowed('Doctor saves consultation draft with custom medicine', draftMedRes);

  const medsARes = await gql(docAToken, 'query { listClinicMedicines }');
  const medsA = parseField(medsARes, 'listClinicMedicines') ?? [];
  const medsBRes = await gql(docBToken, 'query { listClinicMedicines }');
  const medsB = parseField(medsBRes, 'listClinicMedicines') ?? [];
  record(
    'Custom medicine auto-learned into clinic-a master and isolated from clinic-b',
    medsA.some((m) => m.brandName === customBrand) && !medsB.some((m) => m.brandName === customBrand),
    customBrand,
  );

  // Zero-medicine Signed Visit -> appears in listPrintableFinalisedItems & recordPrintAuditEvent('Visit')
  const zeroDraftRes = await gql(docAToken, 'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }', {
    p: JSON.stringify({
      patientId: patient.id,
      chiefComplaint: 'Routine wellness review',
      advice: 'Drink 3L water daily',
      followUpDate: '2027-01-15',
      rxLines: [],
    }),
  });
  const zeroVisit = parseField(zeroDraftRes, 'saveConsultationDraft');
  expectAllowed('Doctor signs zero-medicine visit', await gql(docAToken, 'mutation($id: ID!) { signVisit(visitId: $id) }', { id: zeroVisit.id }));

  const printDocRes = await gql(docAToken, 'query { listPrintableFinalisedItems }');
  const printRecRes = await gql(recAToken, 'query { listPrintableFinalisedItems }');
  const docItems = parseField(printDocRes, 'listPrintableFinalisedItems')?.prescriptions ?? [];
  const recItems = parseField(printRecRes, 'listPrintableFinalisedItems')?.prescriptions ?? [];
  const foundDoc = docItems.find((x) => x.visitId === zeroVisit.id);
  const foundRec = recItems.find((x) => x.visitId === zeroVisit.id);
  record(
    'Zero-medicine Signed Visit returned by Print Rx for Doctor & Receptionist with resourceType=Visit',
    foundDoc?.resourceType === 'Visit' && foundRec?.resourceType === 'Visit',
    foundDoc?.resourceType || 'missing',
  );

  expectAllowed(
    'Receptionist logs Print audit event for zero-medicine Visit',
    await gql(
      recAToken,
      'mutation($t: String!, $id: ID!, $d: String) { recordPrintAuditEvent(resourceType: $t, resourceId: $id, actionDetail: $d) }',
      { t: 'Visit', id: zeroVisit.id, d: 'C5 Live Zero-Med A4 Print' },
    ),
  );

  const failed = results.filter((r) => !r.passed);
  console.log(`\nSUMMARY: ${results.length - failed.length}/${results.length} passed, ${failed.length} failed.`);
  if (failed.length > 0) process.exit(1);
}

main().catch((err) => {
  console.error('Fatal error:', err);
  process.exit(1);
});
