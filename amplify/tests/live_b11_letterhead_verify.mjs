// File: amplify/tests/live_b11_letterhead_verify.mjs
// Purpose: Live AWS B11 verification for C4 Letterhead (real private S3 PNG upload/validation, >5MB & spoof reject, 80/28/24/24 defaults, single-approved versioning, signed reprint pinning) + zero Nurse role & zero Branch table checks + ClinicLetterhead PITR.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  CognitoIdentityProviderClient,
  ListGroupsCommand,
} from '@aws-sdk/client-cognito-identity-provider';
import {
  DescribeContinuousBackupsCommand,
  DynamoDBClient,
  ListTablesCommand,
} from '@aws-sdk/client-dynamodb';
import { fromIni } from '@aws-sdk/credential-providers';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '../..');
const rawDart = fs.readFileSync(
  path.join(rootDir, 'lib', 'amplify_outputs.dart'),
  'utf8',
);
const config = JSON.parse(rawDart.match(/r'''([\s\S]*?)'''/)[1]);

const REGION = config.auth.aws_region;
const USER_POOL_ID = config.auth.user_pool_id;
const CLIENT_ID = config.auth.user_pool_client_id;
const APPSYNC_URL = config.data.url;
const PASSWORD = process.env.TEST_USER_PASSWORD;
const AWS_PROFILE = process.env.AWS_PROFILE || 'veayos-allopathy';

if (!PASSWORD) {
  console.error(
    'Set TEST_USER_PASSWORD env var before running live_b11_letterhead_verify.mjs.',
  );
  process.exit(1);
}

// Valid 1x1 red pixel PNG bytes (real PNG signature, IHDR, IDAT, IEND)
const VALID_PNG = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==',
  'base64',
);

const awsCreds = fromIni({ profile: AWS_PROFILE });
const cognitoAdmin = new CognitoIdentityProviderClient({
  region: REGION,
  credentials: awsCreds,
});
const ddb = new DynamoDBClient({ region: REGION, credentials: awsCreds });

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
    throw new Error(
      `Cognito login failed for ${email}: ${data.__type || data.message || res.status}`,
    );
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
  console.log(
    `${passed ? 'PASS' : 'FAIL'} | ${name}${detail ? ` -> ${detail}` : ''}`,
  );
}

function expectDenied(name, res) {
  const denied =
    !res.ok || res.status === 401 || Boolean(res.json?.errors?.length);
  record(name, denied, denied ? 'Rejected' : 'UNEXPECTED ALLOW');
}

function expectAllowed(name, res) {
  const allowed = res.ok && !res.json?.errors?.length;
  record(
    name,
    allowed,
    allowed ? 'Allowed' : `DENIED: ${JSON.stringify(res.json?.errors ?? res.json)}`,
  );
  return allowed;
}

async function main() {
  // 1. Infrastructure invariant checks: NO Nurse group, NO Branch table, ClinicLetterhead has PITR
  const groupsRes = await cognitoAdmin.send(
    new ListGroupsCommand({ UserPoolId: USER_POOL_ID }),
  );
  const groupNames = (groupsRes.Groups ?? []).map((g) => g.GroupName);
  record(
    'Cognito UserPool has zero Nurse group',
    !groupNames.includes('Nurse') &&
      ['PlatformAdmin', 'Doctor', 'Receptionist', 'Pharmacist'].every((r) =>
        groupNames.includes(r),
      ),
    `Groups=${groupNames.join(',')}`,
  );

  const tablesRes = await ddb.send(new ListTablesCommand({}));
  const appTables = (tablesRes.TableNames ?? []).filter((t) =>
    t.includes('-'),
  );
  const hasBranchTable = appTables.some((t) => t.startsWith('Branch-'));
  const letterheadTable = appTables.find((t) =>
    t.startsWith('ClinicLetterhead-'),
  );
  record(
    'DynamoDB has zero Branch table & has ClinicLetterhead table',
    !hasBranchTable && Boolean(letterheadTable),
    `ClinicLetterhead=${letterheadTable ?? 'MISSING'}`,
  );

  if (letterheadTable) {
    const pitr = await ddb.send(
      new DescribeContinuousBackupsCommand({ TableName: letterheadTable }),
    );
    const status =
      pitr.ContinuousBackupsDescription?.PointInTimeRecoveryDescription
        ?.PointInTimeRecoveryStatus;
    record(
      'ClinicLetterhead DynamoDB PITR is ENABLED',
      status === 'ENABLED',
      `PITR=${status}`,
    );
  }

  // 2. Sign in test roles
  const platformToken = await signIn('admin@veayos.test');
  const docAToken = await signIn('doctor@clinic-a.veayos.test');
  const docBToken = await signIn('doctor@clinic-b.veayos.test');
  const recAToken = await signIn('receptionist@clinic-a.veayos.test');
  const pharmAToken = await signIn('pharmacist@clinic-a.veayos.test');

  const uploadUrlMut = `
    mutation CreateLhUrl($payloadJson: AWSJSON!) {
      createLetterheadUploadUrl(payloadJson: $payloadJson)
    }
  `;

  // 3. RBAC: signed-out, Receptionist, Pharmacist, PlatformAdmin cannot upload
  expectDenied(
    'Signed-out: createLetterheadUploadUrl denied',
    await gql(null, uploadUrlMut, {
      payloadJson: JSON.stringify({
        fileName: 'lh.png',
        contentType: 'image/png',
        fileSizeBytes: 1024,
      }),
    }),
  );
  expectDenied(
    'Receptionist: createLetterheadUploadUrl denied',
    await gql(recAToken, uploadUrlMut, {
      payloadJson: JSON.stringify({
        fileName: 'lh.png',
        contentType: 'image/png',
        fileSizeBytes: 1024,
      }),
    }),
  );
  expectDenied(
    'Pharmacist: createLetterheadUploadUrl denied',
    await gql(pharmAToken, uploadUrlMut, {
      payloadJson: JSON.stringify({
        fileName: 'lh.png',
        contentType: 'image/png',
        fileSizeBytes: 1024,
      }),
    }),
  );
  expectDenied(
    'PlatformAdmin: createLetterheadUploadUrl denied',
    await gql(platformToken, uploadUrlMut, {
      payloadJson: JSON.stringify({
        fileName: 'lh.png',
        contentType: 'image/png',
        fileSizeBytes: 1024,
      }),
    }),
  );

  // 4. Server rejects >5 MB and spoofed PDF content uploaded as .png
  expectDenied(
    'Doctor A: >5 MB upload URL rejected',
    await gql(docAToken, uploadUrlMut, {
      payloadJson: JSON.stringify({
        fileName: 'huge.png',
        contentType: 'image/png',
        fileSizeBytes: 5 * 1024 * 1024 + 1,
      }),
    }),
  );

  const spoofReq = await gql(docAToken, uploadUrlMut, {
    payloadJson: JSON.stringify({
      fileName: 'spoof.png',
      contentType: 'image/png',
      fileSizeBytes: 16,
    }),
  });
  const spoofTicket = parseField(spoofReq, 'createLetterheadUploadUrl');
  await fetch(spoofTicket.uploadUrl, {
    method: 'PUT',
    headers: { 'Content-Type': 'image/png' },
    body: Buffer.from('%PDF-1.4 fake payload'),
  });
  expectDenied(
    'Doctor A: saveLetterheadVersion rejects non-PNG magic bytes in S3',
    await gql(
      docAToken,
      `mutation Save($payloadJson: AWSJSON!) { saveLetterheadVersion(payloadJson: $payloadJson) }`,
      {
        payloadJson: JSON.stringify({
          s3Key: spoofTicket.s3Key,
          fileName: 'spoof.png',
          contentType: 'image/png',
          fileSizeBytes: 16,
        }),
      },
    ),
  );

  // 5. Real PNG upload -> private S3 check -> save v1 (default 80,28,24,24) -> adjust margins -> approve v1
  const v1Req = await gql(docAToken, uploadUrlMut, {
    payloadJson: JSON.stringify({
      fileName: 'clinic-a-v1.png',
      contentType: 'image/png',
      fileSizeBytes: VALID_PNG.length,
    }),
  });
  expectAllowed('Doctor A: createLetterheadUploadUrl for real PNG', v1Req);
  const v1Ticket = parseField(v1Req, 'createLetterheadUploadUrl');

  const putV1Res = await fetch(v1Ticket.uploadUrl, {
    method: 'PUT',
    headers: { 'Content-Type': 'image/png' },
    body: VALID_PNG,
  });
  record(
    'Direct S3 pre-signed PUT upload succeeds (200)',
    putV1Res.status === 200,
    `HTTP ${putV1Res.status}`,
  );

  // Private bucket verification: stripping query signature gives 403 Forbidden
  const unsignedUrl = v1Ticket.uploadUrl.split('?')[0];
  const anonS3Get = await fetch(unsignedUrl);
  record(
    'Private S3 blocks unsigned public access (403)',
    anonS3Get.status === 403,
    `HTTP ${anonS3Get.status}`,
  );

  const saveV1Res = await gql(
    docAToken,
    `mutation Save($payloadJson: AWSJSON!) { saveLetterheadVersion(payloadJson: $payloadJson) }`,
    {
      payloadJson: JSON.stringify({
        s3Key: v1Ticket.s3Key,
        fileName: 'clinic-a-v1.png',
        contentType: 'image/png',
        fileSizeBytes: VALID_PNG.length,
      }),
    },
  );
  expectAllowed('Doctor A: saveLetterheadVersion v1 (default 80,28,24,24)', saveV1Res);
  const v1 = parseField(saveV1Res, 'saveLetterheadVersion');
  record(
    'Saved v1 starts Awaiting with default (80,28,24,24) mm margins',
    v1.status === 'Awaiting' &&
      v1.headerMm === 80 &&
      v1.footerMm === 28 &&
      v1.leftMm === 24 &&
      v1.rightMm === 24,
    `v${v1.version} status=${v1.status} H=${v1.headerMm}`,
  );

  // Cross-clinic Doctor B cannot update or approve Clinic A's letterhead
  expectDenied(
    'Cross-clinic Doctor B: updateLetterheadMargins on Clinic A denied',
    await gql(
      docBToken,
      `mutation Upd($payloadJson: AWSJSON!) { updateLetterheadMargins(payloadJson: $payloadJson) }`,
      {
        payloadJson: JSON.stringify({
          letterheadId: v1.id,
          headerMm: 70,
          footerMm: 25,
          leftMm: 20,
          rightMm: 20,
        }),
      },
    ),
  );

  const updV1 = await gql(
    docAToken,
    `mutation Upd($payloadJson: AWSJSON!) { updateLetterheadMargins(payloadJson: $payloadJson) }`,
    {
      payloadJson: JSON.stringify({
        letterheadId: v1.id,
        headerMm: 78,
        footerMm: 30,
        leftMm: 22,
        rightMm: 22,
      }),
    },
  );
  expectAllowed('Doctor A: updateLetterheadMargins on v1', updV1);

  const appV1 = await gql(
    docAToken,
    `mutation App($id: ID!) { approveLetterheadVersion(letterheadId: $id) }`,
    { id: v1.id },
  );
  expectAllowed('Doctor A: approveLetterheadVersion v1', appV1);

  // 6. Create & Sign a ClinicalDocument while v1 is Approved -> pins v1!
  const patsRes = await gql(
    docAToken,
    'query { listClinicPatients }',
  );
  const pats = parseField(patsRes, 'listClinicPatients') ?? [];
  const patId = pats[0]?.id;
  if (!patId) throw new Error('Clinic A needs at least one patient for print test');

  const histRes = await gql(
    docAToken,
    'query Hist($patientId: ID!) { getPatientClinicalHistory(patientId: $patientId) }',
    { patientId: patId },
  );
  const hist = parseField(histRes, 'getPatientClinicalHistory');
  const visitId = hist?.visits?.[0]?.id;
  if (!visitId) throw new Error('Clinic A needs at least one visit for document pinning test');

  const draftRes = await gql(
    docAToken,
    `mutation SaveDoc($payloadJson: AWSJSON!) { saveClinicalDocumentDraft(payloadJson: $payloadJson) }`,
    {
      payloadJson: JSON.stringify({
        patientId: patId,
        visitId,
        docType: 'MedicalCertificate',
        title: 'B11 Live Letterhead Certificate',
        bodyText: 'Patient examined on clinic letterhead v1.\nमराठी व हिन्दी चाचणी.',
      }),
    },
  );
  expectAllowed('Doctor A: saveClinicalDocumentDraft under letterhead v1', draftRes);
  const draftDoc = parseField(draftRes, 'saveClinicalDocumentDraft');

  const signDocRes = await gql(
    docAToken,
    `mutation SignDoc($id: ID!) { signClinicalDocument(documentId: $id) }`,
    { id: draftDoc.id },
  );
  expectAllowed('Doctor A: signClinicalDocument pins active letterhead v1', signDocRes);
  const signedDoc = parseField(signDocRes, 'signClinicalDocument');
  record(
    'Signed document stamped with v1 letterheadId',
    signedDoc.letterheadId === v1.id && signedDoc.letterheadVersion === v1.version,
    `pinnedId=${signedDoc.letterheadId} ver=${signedDoc.letterheadVersion}`,
  );

  // 7. Upload & approve v2 (headerMm: 95) -> v1 becomes Archived!
  const v2Req = await gql(docAToken, uploadUrlMut, {
    payloadJson: JSON.stringify({
      fileName: 'clinic-a-v2.png',
      contentType: 'image/png',
      fileSizeBytes: VALID_PNG.length,
    }),
  });
  const v2Ticket = parseField(v2Req, 'createLetterheadUploadUrl');
  await fetch(v2Ticket.uploadUrl, {
    method: 'PUT',
    headers: { 'Content-Type': 'image/png' },
    body: VALID_PNG,
  });
  const saveV2Res = await gql(
    docAToken,
    `mutation Save($payloadJson: AWSJSON!) { saveLetterheadVersion(payloadJson: $payloadJson) }`,
    {
      payloadJson: JSON.stringify({
        s3Key: v2Ticket.s3Key,
        fileName: 'clinic-a-v2.png',
        contentType: 'image/png',
        fileSizeBytes: VALID_PNG.length,
        headerMm: 95,
        footerMm: 32,
        leftMm: 20,
        rightMm: 20,
      }),
    },
  );
  const v2 = parseField(saveV2Res, 'saveLetterheadVersion');
  const appV2 = await gql(
    docAToken,
    `mutation App($id: ID!) { approveLetterheadVersion(letterheadId: $id) }`,
    { id: v2.id },
  );
  expectAllowed('Doctor A: approveLetterheadVersion v2', appV2);

  const listLhRes = await gql(
    recAToken,
    'query { listClinicLetterheadVersions }',
  );
  expectAllowed('Receptionist A: read-only listClinicLetterheadVersions allowed', listLhRes);
  const listLh = parseField(listLhRes, 'listClinicLetterheadVersions');
  const v1Row = listLh.versions.find((r) => r.id === v1.id);
  const approvedCount = listLh.versions.filter((r) => r.status === 'Approved').length;
  record(
    'Single Approved version enforced; prior v1 became Archived',
    approvedCount === 1 && listLh.approved?.id === v2.id && v1Row?.status === 'Archived',
    `approvedCount=${approvedCount}, v1Status=${v1Row?.status}, activeId=${listLh.approved?.id}`,
  );

  // 8. Reprint signed document -> MUST still resolve pinned v1 (headerMm: 78) + downloadable PNG bytes!
  const bundleRes = await gql(
    docAToken,
    `query Bundle($id: ID!) { getClinicalDocumentPrintBundle(documentId: $id) }`,
    { id: signedDoc.id },
  );
  expectAllowed('Doctor A: getClinicalDocumentPrintBundle for v1-pinned doc', bundleRes);
  const bundle = parseField(bundleRes, 'getClinicalDocumentPrintBundle');
  record(
    'Reprint preserves pinned v1 letterhead (78mm) even after v2 approved',
    bundle.letterhead?.letterheadId === v1.id &&
      bundle.letterhead?.headerMm === 78 &&
      Boolean(bundle.letterhead?.imageUrl),
    `reprintId=${bundle.letterhead?.letterheadId} headerMm=${bundle.letterhead?.headerMm}`,
  );

  if (bundle.letterhead?.imageUrl) {
    const imgResp = await fetch(bundle.letterhead.imageUrl);
    const imgBuf = Buffer.from(await imgResp.arrayBuffer());
    record(
      'Reprint pre-signed S3 imageUrl downloads exact uploaded PNG bytes',
      imgResp.status === 200 && imgBuf.equals(VALID_PNG),
      `HTTP ${imgResp.status}, bytes=${imgBuf.length}`,
    );
  }

  // 9. Receptionist listPrintableFinalisedItems returns signed doc with pinned v1 & zero diagnosis
  const printItemsRes = await gql(
    recAToken,
    'query { listPrintableFinalisedItems }',
  );
  expectAllowed('Receptionist A: listPrintableFinalisedItems allowed', printItemsRes);
  const printItems = parseField(printItemsRes, 'listPrintableFinalisedItems');
  const recDoc = (printItems?.documents ?? []).find((d) => d.id === signedDoc.id);
  record(
    'Receptionist sees finalised doc with pinned v1 letterhead and empty diagnosisSummary',
    Boolean(recDoc) &&
      recDoc.letterhead?.letterheadId === v1.id &&
      recDoc.diagnosisSummary === '',
    `diag='${recDoc?.diagnosisSummary ?? 'missing'}'`,
  );

  const failed = results.filter((r) => !r.passed).length;
  console.log(`\nB11 LIVE SUMMARY: ${results.length - failed}/${results.length} PASSED`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
