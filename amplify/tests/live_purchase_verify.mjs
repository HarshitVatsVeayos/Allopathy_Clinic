// File: amplify/tests/live_purchase_verify.mjs
// Purpose: Live Cognito + AppSync + DynamoDB verification for Suppliers, Purchase Entries, Purchase Returns, Concurrency & AuditLog.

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
  throw new Error('Set TEST_USER_PASSWORD before running live_purchase_verify.mjs.');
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
  const roles = ['Doctor', 'Receptionist', 'Pharmacist'];
  const tokens = { 'clinic-a': {}, 'clinic-b': {} };
  for (const clinic of ['clinic-a', 'clinic-b']) {
    for (const role of roles) {
      tokens[clinic][role] = await signIn(`${role.toLowerCase()}@${clinic}.veayos.test`);
    }
  }
  const veayosAdmin = await signIn('admin@veayos.test');
  const ts = Date.now();
  const batchNo = `PUR-${ts}`;

  // 1. Signed-out & RBAC on Suppliers
  const supMut = `mutation($p: AWSJSON!) { createOrUpdateSupplier(payloadJson: $p) }`;
  const supListQ = `query { listClinicSuppliers }`;
  expectDenied('Supplier: Signed-out list rejected', await gql(null, supListQ));
  expectDenied('Supplier: Signed-out create rejected', await gql(null, supMut, { p: JSON.stringify({ name: `S-${ts}` }) }));
  for (const r of ['Doctor', 'Receptionist']) {
    expectDenied(`Supplier: ${r} cannot createOrUpdateSupplier`, await gql(tokens['clinic-a'][r], supMut, { p: JSON.stringify({ name: `Denied-${r}-${ts}` }) }));
  }
  expectDenied('Supplier: PlatformAdmin cannot createOrUpdateSupplier', await gql(veayosAdmin, supMut, { p: JSON.stringify({ name: `Denied-Plat-${ts}` }) }));
  for (const r of ['Receptionist']) {
    expectDenied(`Supplier: ${r} cannot listClinicSuppliers`, await gql(tokens['clinic-a'][r], supListQ));
  }
  expectDenied('Supplier: PlatformAdmin cannot listClinicSuppliers', await gql(veayosAdmin, supListQ));

  const supRes = await gql(tokens['clinic-a'].Pharmacist, supMut, {
    p: JSON.stringify({ name: `Live Med Supply ${ts}`, gstin: '27AABCV1234F1Z5', drugLicenseNo: 'DL-20B-TEST', phone: '9000000801' }),
  });
  expectAllowed('Supplier: Pharmacist creates supplier', supRes);
  const supA = parseField(supRes, 'createOrUpdateSupplier');
  expectAllowed('Supplier: Doctor reads supplier directory', await gql(tokens['clinic-a'].Doctor, supListQ));

  // 2. Purchase Entry: creates batch, then second purchase adds to same batch atomically
  const purMut = `mutation($p: AWSJSON!) { recordPurchaseEntry(payloadJson: $p) }`;
  const purListQ = `query { listClinicPurchases }`;
  expectDenied('Purchase: Signed-out rejected', await gql(null, purMut, { p: '{}' }));
  for (const r of ['Doctor', 'Receptionist']) {
    expectDenied(`Purchase: ${r} cannot recordPurchaseEntry`, await gql(tokens['clinic-a'][r], purMut, { p: JSON.stringify({ supplierId: supA.id, invoiceNumber: `D-${r}`, invoiceDate: '2026-12-30', items: [{ medicineId: 'med-amox', batchNumber: batchNo, expiryDate: '2028-12-31', quantityPurchased: 2, purchasePricePaise: 100, mrpPaise: 200 }] }) }));
  }
  expectDenied('Purchase: PlatformAdmin cannot recordPurchaseEntry', await gql(veayosAdmin, purMut, { p: JSON.stringify({ supplierId: supA.id, invoiceNumber: `D-Plat`, invoiceDate: '2026-12-30', items: [{ medicineId: 'med-amox', batchNumber: batchNo, expiryDate: '2028-12-31', quantityPurchased: 2, purchasePricePaise: 100, mrpPaise: 200 }] }) }));
  expectDenied(
    'Purchase: Cross-clinic Pharmacist B rejected against Clinic A supplier',
    await gql(tokens['clinic-b'].Pharmacist, purMut, { p: JSON.stringify({ supplierId: supA.id, invoiceNumber: `XB-${ts}`, invoiceDate: '2026-12-30', items: [{ medicineId: 'med-amox', batchNumber: batchNo, expiryDate: '2028-12-31', quantityPurchased: 2, purchasePricePaise: 100, mrpPaise: 200 }] }) }),
  );
  expectDenied(
    'Purchase: Expired batch rejected',
    await gql(tokens['clinic-a'].Pharmacist, purMut, { p: JSON.stringify({ supplierId: supA.id, invoiceNumber: `EXP-${ts}`, invoiceDate: '2026-12-30', items: [{ medicineId: 'med-amox', batchNumber: `${batchNo}-E`, expiryDate: '2022-01-01', quantityPurchased: 2, purchasePricePaise: 100, mrpPaise: 200 }] }) }),
  );

  const pe1Res = await gql(tokens['clinic-a'].Pharmacist, purMut, {
    p: JSON.stringify({
      supplierId: supA.id,
      invoiceNumber: `INV-A1-${ts}`,
      invoiceDate: '2026-12-30',
      items: [{ medicineId: 'med-amox', medicineName: 'TestAmox 500', batchNumber: batchNo, expiryDate: '2028-12-31', quantityPurchased: 5, freeQuantity: 1, purchasePricePaise: 300, mrpPaise: 500, gstPct: 12 }],
    }),
  });
  expectAllowed('Purchase #1: creates batch (5 + 1 free = 6)', pe1Res);
  const pe1 = parseField(pe1Res, 'recordPurchaseEntry');
  const stockBatchId = pe1?.items?.[0]?.stockBatchId;

  const pe2Res = await gql(tokens['clinic-a'].Pharmacist, purMut, {
    p: JSON.stringify({
      supplierId: supA.id,
      invoiceNumber: `INV-A2-${ts}`,
      invoiceDate: '2026-12-30',
      items: [{ medicineId: 'med-amox', medicineName: 'TestAmox 500', batchNumber: batchNo, expiryDate: '2028-12-31', quantityPurchased: 4, freeQuantity: 0, purchasePricePaise: 320, mrpPaise: 520, gstPct: 12 }],
    }),
  });
  expectAllowed('Purchase #2: adds 4 units to same batch -> 10 on hand', pe2Res);
  expectAllowed('Purchase: Doctor reads Clinic A purchases', await gql(tokens['clinic-a'].Doctor, purListQ));

  const batchesA = parseField(await gql(tokens['clinic-a'].Pharmacist, `query { listClinicStockBatches }`), 'listClinicStockBatches') ?? [];
  const targetBatch = batchesA.find((b) => b.id === stockBatchId);
  record('StockBatch: created then incremented to 10 with updated cost 320p', targetBatch?.quantityOnHand === 10 && targetBatch?.purchasePricePaise === 320, `qty=${targetBatch?.quantityOnHand}, cost=${targetBatch?.purchasePricePaise}`);

  // 3. Purchase Returns + Concurrency guard
  const retMut = `mutation($p: AWSJSON!) { recordPurchaseReturn(payloadJson: $p) }`;
  const retListQ = `query { listClinicPurchaseReturns }`;
  expectDenied('Return: Signed-out rejected', await gql(null, retMut, { p: '{}' }));
  for (const r of ['Doctor', 'Receptionist']) {
    expectDenied(`Return: ${r} cannot recordPurchaseReturn`, await gql(tokens['clinic-a'][r], retMut, { p: JSON.stringify({ supplierId: supA.id, returnDate: '2026-12-30', reason: 'Denied test', items: [{ stockBatchId, quantityReturned: 1 }] }) }));
  }
  expectDenied('Return: PlatformAdmin cannot recordPurchaseReturn', await gql(veayosAdmin, retMut, { p: JSON.stringify({ supplierId: supA.id, returnDate: '2026-12-30', reason: 'Denied test', items: [{ stockBatchId, quantityReturned: 1 }] }) }));
  expectDenied('Return: Cross-clinic Pharmacist B rejected', await gql(tokens['clinic-b'].Pharmacist, retMut, { p: JSON.stringify({ supplierId: supA.id, returnDate: '2026-12-30', reason: 'Hack test', items: [{ stockBatchId, quantityReturned: 1 }] }) }));

  // Concurrent returns of 6 each against 10 on hand -> only ONE can succeed
  const [c1, c2] = await Promise.all([
    gql(tokens['clinic-a'].Pharmacist, retMut, { p: JSON.stringify({ supplierId: supA.id, purchaseEntryId: pe1.id, returnDate: '2026-12-30', reason: 'Concurrent return 1', items: [{ stockBatchId, quantityReturned: 6, gstPct: 12 }] }) }),
    gql(tokens['clinic-a'].Pharmacist, retMut, { p: JSON.stringify({ supplierId: supA.id, purchaseEntryId: pe1.id, returnDate: '2026-12-30', reason: 'Concurrent return 2', items: [{ stockBatchId, quantityReturned: 6, gstPct: 12 }] }) }),
  ]);
  const okCount = [c1, c2].filter((r) => r.ok && !r.json?.errors?.length).length;
  record('Return concurrency: 2 concurrent returns of 6 against 10 -> 1 succeeds, 1 rejected', okCount === 1, `okCount=${okCount}`);

  const batchesAfterRet = parseField(await gql(tokens['clinic-a'].Pharmacist, `query { listClinicStockBatches }`), 'listClinicStockBatches') ?? [];
  const afterBatch = batchesAfterRet.find((b) => b.id === stockBatchId);
  record('StockBatch: remaining quantityOnHand == 4 after atomic return', afterBatch?.quantityOnHand === 4, `qty=${afterBatch?.quantityOnHand}`);
  expectAllowed('Return: Doctor reads Clinic A returns', await gql(tokens['clinic-a'].Doctor, retListQ));

  // 4. AuditLog records every change without leaking supplier phone/email
  const audits = parseField(await gql(veayosAdmin, `query($c: String) { listClinicAuditLogs(clinicId: $c) }`, { c: 'clinic-a' }), 'listClinicAuditLogs') ?? [];
  const hasPurAudit = audits.some((a) => a.action === 'recordPurchaseEntry' && a.resourceId === pe1.id);
  const hasRetAudit = audits.some((a) => a.action === 'recordPurchaseReturn');
  const hasSupAudit = audits.some((a) => a.action === 'createOrUpdateSupplier' && a.resourceId === supA.id);
  const logLeak = JSON.stringify(audits).includes('9000000801');
  record('AuditLog: Supplier, PurchaseEntry, and PurchaseReturn logged with zero phone/PII', hasPurAudit && hasRetAudit && hasSupAudit && !logLeak, `sup=${hasSupAudit}, pur=${hasPurAudit}, ret=${hasRetAudit}`);

  const failed = results.filter((r) => !r.passed).length;
  console.log(`\nSummary: ${results.length - failed}/${results.length} passed, ${failed} failed.`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
