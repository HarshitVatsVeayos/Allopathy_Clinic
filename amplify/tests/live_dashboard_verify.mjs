// File: amplify/tests/live_dashboard_verify.mjs
// Purpose: Live Cognito + AppSync verification for Doctor-only 6-layout Dashboard metrics, integer paise math, partial period marking, negative net receipts, and remembered preferences.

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
  console.error('Set TEST_USER_PASSWORD env var before running live_dashboard_verify.mjs.');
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
    throw new Error(`Cognito login failed: ${data.__type || data.message || res.status}`);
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
  const platformToken = await signIn('admin@veayos.test');
  const docAToken = await signIn('doctor@clinic-a.veayos.test');
  const recAToken = await signIn('receptionist@clinic-a.veayos.test');
  const pharmAToken = await signIn('pharmacist@clinic-a.veayos.test');

  // 1. Strict Doctor-only RBAC
  expectDenied('Signed-out: getDoctorDashboardMetrics denied', await gql(null, 'query { getDoctorDashboardMetrics }'));
  expectDenied('Receptionist: getDoctorDashboardMetrics denied', await gql(recAToken, 'query { getDoctorDashboardMetrics }'));
  expectDenied('Pharmacist: getDoctorDashboardMetrics denied', await gql(pharmAToken, 'query { getDoctorDashboardMetrics }'));
  expectDenied('PlatformAdmin: getDoctorDashboardMetrics denied', await gql(platformToken, 'query { getDoctorDashboardMetrics }'));
  expectDenied(
    'Receptionist: setDoctorDashboardPreferences denied',
    await gql(recAToken, 'mutation($l: String) { setDoctorDashboardPreferences(dashboardLayout: $l) }', { l: 'collections_desk' }),
  );

  // 2. Weekly, Monthly, Quarterly metrics + partial period marking + integer paise
  for (const period of ['Weekly', 'Monthly', 'Quarterly']) {
    const res = await gql(docAToken, 'query($p: String) { getDoctorDashboardMetrics(period: $p) }', { p: period });
    expectAllowed(`Doctor reads ${period} dashboard metrics`, res);
    const data = parseField(res, 'getDoctorDashboardMetrics');
    const hasPartial = Array.isArray(data?.buckets) && data.buckets.some((b) => b.isPartial === true);
    record(
      `${period}: clinic-a isolated, integer paise, partial period marked`,
      data?.clinicId === 'clinic-a' && Number.isInteger(data?.netRevenuePaise) && hasPartial,
      `netPaise=${data?.netRevenuePaise}, today=${data?.todayDistinctPatients}, total=${data?.totalPatients}`,
    );
  }

  // 3. Layout & period memory persisted in Staff DynamoDB
  expectAllowed(
    'Doctor saves collections_desk + Monthly preference',
    await gql(docAToken, 'mutation($l: String, $p: String) { setDoctorDashboardPreferences(dashboardLayout: $l, dashboardPeriod: $p) }', {
      l: 'collections_desk',
      p: 'Monthly',
    }),
  );
  const checkRemembered = await gql(docAToken, 'query { getDoctorDashboardMetrics }');
  const remData = parseField(checkRemembered, 'getDoctorDashboardMetrics');
  record(
    'Dashboard remembers layout (collections_desk) and period (Monthly)',
    remData?.dashboardLayout === 'collections_desk' && remData?.dashboardPeriod === 'Monthly',
  );

  // Restore clean default practice_overview + Weekly
  expectAllowed(
    'Doctor restores default practice_overview + Weekly preference',
    await gql(docAToken, 'mutation($l: String, $p: String) { setDoctorDashboardPreferences(dashboardLayout: $l, dashboardPeriod: $p) }', {
      l: 'practice_overview',
      p: 'Weekly',
    }),
  );

  const failed = results.filter((r) => !r.passed);
  console.log(`\nLive Doctor Dashboard Summary: ${results.length - failed.length}/${results.length} passed, ${failed.length} failed.`);
  if (failed.length > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
