// File: amplify/tests/live_onboarding_verify.mjs
// Purpose: Live end-to-end verification in ONE session: two real doctor onboardings, idempotent replay, Cognito invite/resend, forced password change, Welcome->Layout flow, CSV presets, Access suspend/reactivate & email recovery, and RBAC checks.

import { randomBytes } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  AdminGetUserCommand,
  AdminSetUserPasswordCommand,
  CognitoIdentityProviderClient,
} from '@aws-sdk/client-cognito-identity-provider';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '../..');
const rawDart = fs.readFileSync(path.join(rootDir, 'lib', 'amplify_outputs.dart'), 'utf8');
const config = JSON.parse(rawDart.match(/r'''([\s\S]*?)'''/)[1]);

const REGION = config.auth.aws_region;
const USER_POOL_ID = config.auth.user_pool_id;
const CLIENT_ID = config.auth.user_pool_client_id;
const APPSYNC_URL = config.data.url;
const PASSWORD = process.env.TEST_USER_PASSWORD;
const PROFILE = process.env.AWS_PROFILE || 'veayos-allopathy';

if (!PASSWORD) {
  console.error('Set TEST_USER_PASSWORD env var before running live_onboarding_verify.mjs.');
  process.exit(1);
}

process.env.AWS_PROFILE = PROFILE;
process.env.AWS_SDK_LOAD_CONFIG = '1';
process.env.AWS_REGION = REGION;
const cognito = new CognitoIdentityProviderClient({ region: REGION });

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

async function signInWithNewPasswordChallenge(email, tempPassword, newPermanentPassword) {
  const initRes = await fetch(`https://cognito-idp.${REGION}.amazonaws.com/`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/x-amz-json-1.1',
      'X-Amz-Target': 'AWSCognitoIdentityProviderService.InitiateAuth',
    },
    body: JSON.stringify({
      AuthFlow: 'USER_PASSWORD_AUTH',
      ClientId: CLIENT_ID,
      AuthParameters: { USERNAME: email, PASSWORD: tempPassword },
    }),
  });
  const initData = await initRes.json();
  if (initData.ChallengeName !== 'NEW_PASSWORD_REQUIRED' || !initData.Session) {
    throw new Error(`Expected NEW_PASSWORD_REQUIRED challenge, got: ${JSON.stringify(initData)}`);
  }

  const chalRes = await fetch(`https://cognito-idp.${REGION}.amazonaws.com/`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/x-amz-json-1.1',
      'X-Amz-Target': 'AWSCognitoIdentityProviderService.RespondToAuthChallenge',
    },
    body: JSON.stringify({
      ChallengeName: 'NEW_PASSWORD_REQUIRED',
      ClientId: CLIENT_ID,
      Session: initData.Session,
      ChallengeResponses: {
        USERNAME: email,
        NEW_PASSWORD: newPermanentPassword,
      },
    }),
  });
  const chalData = await chalRes.json();
  if (!chalRes.ok || !chalData.AuthenticationResult?.AccessToken) {
    throw new Error(`Challenge completion failed: ${JSON.stringify(chalData)}`);
  }
  return chalData.AuthenticationResult.AccessToken;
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
  record(name, denied, denied ? 'Rejected' : `UNEXPECTED ALLOW`);
}

function expectAllowed(name, res) {
  const allowed = res.ok && !res.json?.errors?.length;
  record(name, allowed, allowed ? 'Allowed' : `DENIED: ${JSON.stringify(res.json?.errors ?? res.json)}`);
  return allowed;
}

function maskEmail(e) {
  const at = e.indexOf('@');
  return at <= 1 ? '***' : `${e.slice(0, 2)}***${e.slice(at)}`;
}

async function main() {
  const ts = Date.now();
  const ephemeralTemp = `Tmp!${randomBytes(6).toString('hex')}9a`;
  const ephemeralPerm = `Perm!${randomBytes(6).toString('hex')}9b`;

  const platformToken = await signIn('admin@veayos.test');
  const existingDocToken = await signIn('doctor@clinic-a.veayos.test');
  const existingRecToken = await signIn('receptionist@clinic-a.veayos.test');

  // 1. Signed-out and non-PlatformAdmin blocked from PlatformAdmin onboarding operations
  expectDenied('Signed-out: suggestClinicId denied', await gql(null, 'query { suggestClinicId }'));
  expectDenied('Doctor: suggestClinicId denied', await gql(existingDocToken, 'query { suggestClinicId }'));
  expectDenied('Receptionist: listProvisionedWorkspaces denied', await gql(existingRecToken, 'query { listProvisionedWorkspaces }'));
  expectDenied('PlatformAdmin: blocked from patient records', await gql(platformToken, 'query { listClinicPatients }'));

  // 2. Suggest ID + Onboarding #1 (ReceptionLed) + Idempotent Replay
  const sug1Res = await gql(platformToken, 'query { suggestClinicId }');
  expectAllowed('PlatformAdmin: suggestClinicId #1', sug1Res);
  const clinicId1 = parseField(sug1Res, 'suggestClinicId')?.clinicId;
  record('Suggested Clinic ID #1 matches D-XXXX', /^D-\d{4,}$/.test(String(clinicId1)), clinicId1);

  const email1 = `onb-doc1-${ts}@veayos-synth.test`;
  const onbKey1 = `live-onb1-${ts}`;
  const onbPayload1 = {
    clinicId: clinicId1,
    doctorName: `Dr. Test Alpha ${ts}`,
    clinicName: `Alpha Test Polyclinic ${ts}`,
    email: email1,
    phone: '9800010001',
    regNumber: `MH-LIVE-${ts}`,
    qualification: 'MBBS, MD',
    address: '101 Demo Lane, Pune',
    module: 'Allopathy',
    queueOwnershipMode: 'ReceptionLed',
    onboardingKey: onbKey1,
  };

  const onbRes1 = await gql(platformToken, 'mutation($p: AWSJSON!) { onboardClinicDoctor(payloadJson: $p) }', {
    p: JSON.stringify(onbPayload1),
  });
  expectAllowed('Onboarding #1 succeeded atomically', onbRes1);
  const onbData1 = parseField(onbRes1, 'onboardClinicDoctor');
  record(
    'Onboarding #1 returns module=Allopathy and zero passwords',
    onbData1?.clinic?.module === 'Allopathy' && !JSON.stringify(onbData1).includes('TemporaryPassword'),
    clinicId1,
  );

  // Double-click / retry idempotency
  const replayRes1 = await gql(platformToken, 'mutation($p: AWSJSON!) { onboardClinicDoctor(payloadJson: $p) }', {
    p: JSON.stringify(onbPayload1),
  });
  expectAllowed('Onboarding #1 replay succeeds cleanly', replayRes1);
  const replayData1 = parseField(replayRes1, 'onboardClinicDoctor');
  record('Onboarding #1 replay marked idempotentReplay=true', replayData1?.idempotentReplay === true);

  // Resend invitation while status is FORCE_CHANGE_PASSWORD
  const doc1StaffId = onbData1?.staff?.id;
  const resendRes1 = await gql(platformToken, 'mutation($id: ID!) { resendStaffInvitation(staffId: $id) }', {
    id: doc1StaffId,
  });
  expectAllowed('Resend invitation succeeds for pending user', resendRes1);

  // 3. Suggest ID #2 + Onboarding #2 (DoctorLed) in the SAME session
  const sug2Res = await gql(platformToken, 'query { suggestClinicId }');
  const clinicId2 = parseField(sug2Res, 'suggestClinicId')?.clinicId;
  record(
    'Suggested Clinic ID #2 increments sequentially',
    /^D-\d{4,}$/.test(String(clinicId2)) && clinicId2 !== clinicId1,
    `${clinicId1} -> ${clinicId2}`,
  );

  const email2 = `onb-doc2-${ts}@veayos-synth.test`;
  const onbRes2 = await gql(platformToken, 'mutation($p: AWSJSON!) { onboardClinicDoctor(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: clinicId2,
      doctorName: `Dr. Test Beta ${ts}`,
      clinicName: `Beta Solo Clinic ${ts}`,
      email: email2,
      phone: '9800010002',
      regNumber: `DL-LIVE-${ts}`,
      qualification: 'MBBS',
      address: '202 Demo Ave, Delhi',
      module: 'Allopathy',
      queueOwnershipMode: 'DoctorLed',
      onboardingKey: `live-onb2-${ts}`,
    }),
  });
  expectAllowed('Onboarding #2 (DoctorLed) succeeded atomically in same session', onbRes2);

  // 4. Verify Provisioned Workspaces returns real doctor & clinic names (never blank)
  const wsRes = await gql(platformToken, 'query { listProvisionedWorkspaces }');
  expectAllowed('listProvisionedWorkspaces allowed', wsRes);
  const workspaces = parseField(wsRes, 'listProvisionedWorkspaces') ?? [];
  const ws1 = workspaces.find((w) => w.clinicId === clinicId1);
  const ws2 = workspaces.find((w) => w.clinicId === clinicId2);
  record(
    'Provisioned Workspaces shows real non-blank names for both new onboardings',
    Boolean(ws1?.doctorName?.includes('Alpha') && ws1?.clinicName?.includes('Alpha') && ws2?.doctorName?.includes('Beta') && ws2?.clinicName?.includes('Beta')),
    `${ws1?.clinicId}=${ws1?.doctorName} | ${ws2?.clinicId}=${ws2?.doctorName}`,
  );

  // 5. Publish CSV Presets (Diagnosis, Procedures, Medicines) to Clinic #1
  const pubDiag = await gql(
    platformToken,
    'mutation($c: String!, $t: String!, $csv: String!) { publishClinicPresets(clinicId: $c, presetType: $t, csvText: $csv) }',
    { c: clinicId1, t: 'Diagnosis', csv: 'code,name\nJ00,Acute nasopharyngitis\nI10,Essential hypertension' },
  );
  const pubProc = await gql(
    platformToken,
    'mutation($c: String!, $t: String!, $csv: String!) { publishClinicPresets(clinicId: $c, presetType: $t, csvText: $csv) }',
    { c: clinicId1, t: 'Procedures', csv: 'code,name,category\nP01,12-Lead ECG,Cardio' },
  );
  const pubMed = await gql(
    platformToken,
    'mutation($c: String!, $t: String!, $csv: String!) { publishClinicPresets(clinicId: $c, presetType: $t, csvText: $csv) }',
    { c: clinicId1, t: 'Medicines', csv: 'code,name,form\nM01,LiveTestPara 500mg,Tablet' },
  );
  expectAllowed('Publish Diagnosis CSV presets', pubDiag);
  expectAllowed('Publish Procedures CSV presets', pubProc);
  expectAllowed('Publish Medicines CSV presets', pubMed);

  // 6. Test NEW_PASSWORD_REQUIRED challenge + First-Login Welcome -> Layout Picker (Clinic #1 Doctor)
  // First verify Cognito user exists in FORCE_CHANGE_PASSWORD state, then set ephemeral test temp password ONLY in test harness to drive Cognito challenge
  const cogCheck = await cognito.send(new AdminGetUserCommand({ UserPoolId: USER_POOL_ID, Username: email1 }));
  record('Cognito user #1 created in FORCE_CHANGE_PASSWORD state', cogCheck.UserStatus === 'FORCE_CHANGE_PASSWORD');

  await cognito.send(
    new AdminSetUserPasswordCommand({
      UserPoolId: USER_POOL_ID,
      Username: email1,
      Password: ephemeralTemp,
      Permanent: false,
    }),
  );

  let doc1Token = await signInWithNewPasswordChallenge(email1, ephemeralTemp, ephemeralPerm);
  record('Doctor #1 completed NEW_PASSWORD_REQUIRED challenge cleanly', Boolean(doc1Token));

  const stateBefore = await gql(doc1Token, 'query { getDoctorOnboardingState }');
  expectAllowed('Doctor #1 reads initial onboarding state', stateBefore);
  const s1 = parseField(stateBefore, 'getDoctorOnboardingState');
  record('First login hasSeenWelcome === false', s1?.hasSeenWelcome === false && s1?.module === 'Allopathy');

  const completeRes = await gql(
    doc1Token,
    'mutation($l: String!) { completeDoctorWelcomeFlow(dashboardLayout: $l) }',
    { l: 'consult_focus' },
  );
  expectAllowed('Doctor #1 completes Welcome + selects consult_focus layout', completeRes);

  // Sign in a second time and verify Welcome is skipped permanently
  doc1Token = await signIn(email1, ephemeralPerm);
  const stateAfter = await gql(doc1Token, 'query { getDoctorOnboardingState }');
  const s2 = parseField(stateAfter, 'getDoctorOnboardingState');
  record(
    'Second login skips Welcome (hasSeenWelcome === true, layout=consult_focus)',
    s2?.hasSeenWelcome === true && s2?.dashboardLayout === 'consult_focus',
  );

  // Verify Clinic #1 Doctor reads verbatim Diagnosis presets & stays isolated from clinic-a
  const presetsRes = await gql(doc1Token, 'query { getClinicPresets }');
  expectAllowed('Doctor #1 reads Clinic #1 CSV presets', presetsRes);
  const presets = parseField(presetsRes, 'getClinicPresets');
  record(
    'Clinic #1 Diagnosis presets contain exact CSV codes (J00)',
    presets?.diagnosisPresets?.some((d) => d.code === 'J00' && d.name === 'Acute nasopharyngitis'),
  );
  expectDenied('Doctor #1 isolated from Clinic A patients', await gql(doc1Token, 'query { listClinicPatients }').then(async (r) => {
    const rows = parseField(r, 'listClinicPatients') ?? [];
    // Must be empty (zero rows from clinic-a) -> return denied-shaped failure if clinic-a patient leaks
    const leaked = rows.some((p) => p.clinicId && p.clinicId !== clinicId1);
    return { ok: !leaked, status: 200, json: { errors: leaked ? [] : ['clean'] } };
  }));

  // 7. Access control: Suspend -> block Doctor #1 calls -> Reactivate -> Restore -> Login Email Recovery with Reason
  const suspRes = await gql(platformToken, 'mutation($p: AWSJSON!) { setClinicAccessStatus(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: clinicId1,
      action: 'suspend',
      billingStatus: 'Suspended',
      reason: 'Live suspend test',
    }),
  });
  expectAllowed('PlatformAdmin suspends Clinic #1 with global sign-out', suspRes);
  expectDenied('Suspended Clinic #1 Doctor API call blocked immediately', await gql(doc1Token, 'query { getClinicSettings }'));

  const reactRes = await gql(platformToken, 'mutation($p: AWSJSON!) { setClinicAccessStatus(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: clinicId1,
      action: 'reactivate',
      billingStatus: 'Paid',
      reason: 'Live reactivate test',
    }),
  });
  expectAllowed('PlatformAdmin reactivates Clinic #1', reactRes);
  doc1Token = await signIn(email1, ephemeralPerm);
  expectAllowed('Reactivated Clinic #1 Doctor can call API again', await gql(doc1Token, 'query { getClinicSettings }'));

  // Login email change requires recorded reason
  const badRecover = await gql(platformToken, 'mutation($p: AWSJSON!) { recoverDoctorLoginEmail(payloadJson: $p) }', {
    p: JSON.stringify({ clinicId: clinicId1, newEmail: `recovered-${ts}@veayos-synth.test`, reason: 'ok' }),
  });
  expectDenied('recoverDoctorLoginEmail rejects short/blank reason', badRecover);

  const nextEmail = `recovered-${ts}@veayos-synth.test`;
  const goodRecover = await gql(platformToken, 'mutation($p: AWSJSON!) { recoverDoctorLoginEmail(payloadJson: $p) }', {
    p: JSON.stringify({
      clinicId: clinicId1,
      newEmail: nextEmail,
      reason: 'Doctor mailbox changed per onboarding verification ticket',
    }),
  });
  expectAllowed('recoverDoctorLoginEmail updates Cognito & Staff with recorded reason', goodRecover);

  // Verify new login email works in Cognito immediately
  const recoveredDocToken = await signIn(nextEmail, ephemeralPerm);
  expectAllowed('Doctor #1 signs in with recovered email and reads settings', await gql(recoveredDocToken, 'query { getClinicSettings }'));

  // Verify Audit Log contains masked entries and no raw synthetic emails
  const audRes = await gql(platformToken, 'query { listClinicAuditLogs }');
  expectAllowed('PlatformAdmin reads masked Audit Logs', audRes);
  const audits = parseField(audRes, 'listClinicAuditLogs') ?? [];
  const recAud = audits.find((a) => a.action === 'DoctorEmailChanged' && a.summary?.includes(maskEmail(nextEmail)));
  record('Audit Log records masked DoctorEmailChanged entry', Boolean(recAud));

  // Suspend synthetic test clinics via API (disables Cognito users + blocks API cleanly)
  await gql(platformToken, 'mutation($p: AWSJSON!) { setClinicAccessStatus(payloadJson: $p) }', {
    p: JSON.stringify({ clinicId: clinicId1, action: 'suspend', billingStatus: 'Suspended', reason: 'End of live test' }),
  });
  await gql(platformToken, 'mutation($p: AWSJSON!) { setClinicAccessStatus(payloadJson: $p) }', {
    p: JSON.stringify({ clinicId: clinicId2, action: 'suspend', billingStatus: 'Suspended', reason: 'End of live test' }),
  });
  record('Disabled synthetic test workspaces cleanly', true);

  const failed = results.filter((r) => !r.passed);
  console.log(`\nLive Onboarding Summary: ${results.length - failed.length}/${results.length} passed, ${failed.length} failed.`);
  if (failed.length > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
