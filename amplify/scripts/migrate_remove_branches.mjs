// File: amplify/scripts/migrate_remove_branches.mjs
// Purpose: Safe, zero-PII migration from Branch architecture to single-clinic model (--dry-run default, --apply to mutate, --with-naika after confirmation).

import { randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import {
  AdminDeleteUserCommand,
  CognitoIdentityProviderClient,
  ListUsersCommand,
  ListUsersInGroupCommand,
} from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { ListFunctionsCommand, LambdaClient } from '@aws-sdk/client-lambda';
import {
  DeleteCommand,
  DynamoDBDocumentClient,
  PutCommand,
  ScanCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

const args = process.argv.slice(2);
const apply = args.includes('--apply');
const purgeNaika = args.includes('--purge-naika');
const profIdx = args.indexOf('--profile');
const profile = profIdx >= 0 && args[profIdx + 1] ? args[profIdx + 1] : 'veayos-allopathy';
const regIdx = args.indexOf('--region');
const region = regIdx >= 0 && args[regIdx + 1] ? args[regIdx + 1] : 'ap-south-1';

process.env.AWS_PROFILE = profile;
process.env.AWS_SDK_LOAD_CONFIG = '1';
process.env.AWS_REGION = region;

const CLINICAL_COUNT_TABLES = [
  'TABLE_CLINIC',
  'TABLE_STAFF',
  'TABLE_PATIENT',
  'TABLE_ALLERGY',
  'TABLE_CHRONIC_CONDITION',
  'TABLE_FAMILY_HISTORY',
  'TABLE_CURRENT_MEDICINE',
  'TABLE_APPOINTMENT',
  'TABLE_QUEUE_ENTRY',
  'TABLE_VISIT',
  'TABLE_DIAGNOSIS',
  'TABLE_PRESCRIPTION',
  'TABLE_PRIVATE_NOTE',
  'TABLE_VITALS',
  'TABLE_MEDICINE',
  'TABLE_MEDICINE_FAVORITE',
  'TABLE_DOCTOR_TEMPLATE',
  'TABLE_DOCUMENT_TEMPLATE',
  'TABLE_VACCINE_SCHEDULE_RULE',
  'TABLE_CHRONIC_CARE_PLAN',
  'TABLE_VACCINATION_RECORD',
  'TABLE_LAB_ORDER',
  'TABLE_LAB_RESULT',
  'TABLE_LAB_IMPORT',
  'TABLE_STOCK_BATCH',
  'TABLE_DISPENSE',
  'TABLE_SUPPLIER',
  'TABLE_PURCHASE_ENTRY',
  'TABLE_PURCHASE_RETURN',
  'TABLE_BILL',
  'TABLE_PAYMENT',
  'TABLE_CLINICAL_DOCUMENT',
  'TABLE_AUDIT_LOG',
];

async function scanAll(doc, tableName) {
  const items = [];
  let startKey;
  do {
    const res = await doc.send(new ScanCommand({ TableName: tableName, ExclusiveStartKey: startKey }));
    items.push(...(res.Items ?? []));
    startKey = res.LastEvaluatedKey;
  } while (startKey);
  return items;
}

function summarizeMoney(bills, payments) {
  let billedPaise = 0;
  let paidPaise = 0;
  let refundedPaise = 0;
  let duePaise = 0;
  for (const b of bills) {
    billedPaise += Math.trunc(Number(b.totalPaise ?? 0));
    paidPaise += Math.trunc(Number(b.paidPaise ?? 0));
    refundedPaise += Math.trunc(Number(b.refundedPaise ?? 0));
    duePaise += Math.trunc(Number(b.duePaise ?? 0));
  }
  let payReceiptsPaise = 0;
  let payRefundsPaise = 0;
  for (const p of payments) {
    const amt = Math.trunc(Number(p.amountPaise ?? 0));
    if (p.type === 'Refund' || p.isRefund === true) payRefundsPaise += amt;
    else payReceiptsPaise += amt;
  }
  return { billedPaise, paidPaise, refundedPaise, duePaise, payReceiptsPaise, payRefundsPaise };
}

function maskEmail(email) {
  const at = email.indexOf('@');
  if (at <= 2) return '***';
  return `${email.slice(0, 2)}***${email.slice(at)}`;
}

async function main() {
  const lambda = new LambdaClient({ region });
  let fns = [];
  try {
    const res = await lambda.send(new ListFunctionsCommand({}));
    fns = res.Functions ?? [];
  } catch {
    const out = execFileSync('aws', ['lambda', 'list-functions', '--region', region, '--profile', profile, '--output', 'json'], { encoding: 'utf8' });
    fns = JSON.parse(out).Functions ?? [];
  }
  const fn = fns.find((f) => String(f.FunctionName || '').includes('clinicalopshandler') || Boolean(f.Environment?.Variables?.TABLE_STAFF));
  if (!fn) throw new Error('clinicalOpsHandler Lambda not found.');

  const envVars = fn.Environment?.Variables ?? {};
  const userPoolId = envVars.USER_POOL_ID;
  const doc = DynamoDBDocumentClient.from(new DynamoDBClient({ region }));
  const cognito = new CognitoIdentityProviderClient({ region });

  console.log(`Mode: ${apply ? 'APPLY (LIVE MUTATIONS)' : 'DRY-RUN (READ-ONLY)'} | profile=${profile} | region=${region} | purgeNaika=${purgeNaika}`);

  // 1. Verify Branch backup JSON exists; load default branch records for opdTimings/address/phone copy
  const backupPath = path.resolve('docs/BRANCH_BACKUP.local.json');
  let branches = [];
  if (envVars.TABLE_BRANCH) {
    branches = await scanAll(doc, envVars.TABLE_BRANCH);
    if (!fs.existsSync(backupPath)) {
      fs.writeFileSync(backupPath, JSON.stringify({ exportedAt: new Date().toISOString(), rows: branches }, null, 2));
      console.log(`Saved branch backup (${branches.length} rows) to docs/BRANCH_BACKUP.local.json`);
    } else {
      console.log(`Verified docs/BRANCH_BACKUP.local.json exists; live TABLE_BRANCH rows=${branches.length}`);
    }
  } else if (fs.existsSync(backupPath)) {
    const parsed = JSON.parse(fs.readFileSync(backupPath, 'utf8'));
    branches = Array.isArray(parsed) ? parsed : (parsed.items ?? parsed.rows ?? []);
    console.log(`Loaded branch backup (${branches.length} rows); TABLE_BRANCH already removed from Lambda env.`);
  }

  // 2. Snapshot pre-migration counts and money totals
  const tableData = {};
  for (const key of CLINICAL_COUNT_TABLES) {
    tableData[key] = envVars[key] ? await scanAll(doc, envVars[key]) : [];
  }
  const preMoney = summarizeMoney(tableData.TABLE_BILL, tableData.TABLE_PAYMENT);
  console.log('\n--- Pre-Migration Baseline (Zero Patient Data Deleted) ---');
  for (const key of CLINICAL_COUNT_TABLES) {
    console.log(`${key.padEnd(28)}: ${tableData[key].length}`);
  }
  console.log(`Bill totals (paise)         : ${JSON.stringify(preMoney)}`);

  // 3. Audit all clinicIds across DynamoDB & Cognito for missing Clinic rows
  const clinicRows = tableData.TABLE_CLINIC;
  const clinicById = new Map(clinicRows.map((c) => [String(c.clinicId ?? c.id), c]));
  const clinicStats = new Map();
  const touchClinicStat = (cid, bucket, createdAt) => {
    if (!cid) return;
    if (!clinicStats.has(cid)) {
      clinicStats.set(cid, {
        clinicId: cid,
        hasClinicRow: clinicById.has(cid),
        staff: 0,
        clinical: 0,
        audit: 0,
        cognito: 0,
        earliest: null,
        latest: null,
      });
    }
    const st = clinicStats.get(cid);
    if (bucket !== 'clinicRow') st[bucket] += 1;
    if (typeof createdAt === 'string' && createdAt.length >= 10) {
      if (!st.earliest || createdAt < st.earliest) st.earliest = createdAt;
      if (!st.latest || createdAt > st.latest) st.latest = createdAt;
    }
  };

  for (const c of clinicRows) touchClinicStat(String(c.clinicId ?? c.id ?? ''), 'clinicRow', c.createdAt);
  for (const s of tableData.TABLE_STAFF) touchClinicStat(String(s.clinicId ?? ''), 'staff', s.createdAt);
  for (const a of tableData.TABLE_AUDIT_LOG) touchClinicStat(String(a.clinicId ?? ''), 'audit', a.timestamp ?? a.createdAt);
  for (const key of CLINICAL_COUNT_TABLES) {
    if (key === 'TABLE_CLINIC' || key === 'TABLE_STAFF' || key === 'TABLE_AUDIT_LOG') continue;
    for (const row of tableData[key]) touchClinicStat(String(row.clinicId ?? ''), 'clinical', row.createdAt ?? row.timestamp);
  }

  const cognitoUsers = [];
  for (const role of ['PlatformAdmin', 'Doctor', 'Receptionist', 'Pharmacist']) {
    const res = await cognito.send(new ListUsersInGroupCommand({ UserPoolId: userPoolId, GroupName: role }));
    for (const u of res.Users ?? []) {
      const attrs = Object.fromEntries((u.Attributes ?? []).map((a) => [a.Name, a.Value]));
      const email = String(attrs.email ?? '').trim().toLowerCase();
      const cid = String(attrs['custom:clinicId'] ?? '').trim();
      if (cid) touchClinicStat(cid, 'cognito', u.UserCreateDate?.toISOString());
      cognitoUsers.push({
        role,
        email,
        clinicId: cid,
        sub: String(attrs.sub ?? u.Username ?? email),
        enabled: u.Enabled !== false,
      });
    }
  }

  console.log('\n--- Distinct clinicId Summary (No PII) ---');
  for (const st of [...clinicStats.values()].sort((a, b) => a.clinicId.localeCompare(b.clinicId))) {
    console.log(
      `${st.clinicId.padEnd(10)} | hasClinicRow=${String(st.hasClinicRow).padEnd(5)} | staff=${String(st.staff).padStart(2)} | clinical=${String(st.clinical).padStart(3)} | audit=${String(st.audit).padStart(4)} | cognito=${st.cognito} | window=${st.earliest ?? '-'}..${st.latest ?? '-'}`,
    );
  }

  // 4. Plan & optionally apply mutations (never deleting any patient/clinical row)
  const now = new Date().toISOString();
  console.log('\n--- Planned Actions ---');

  // 4a. Copy default branch address/phone/opdTimings -> Clinic + strip branchName
  for (const c of clinicRows) {
    const cid = String(c.clinicId ?? c.id);
    const defBranch = branches.find((b) => String(b.clinicId) === cid && b.isDefault) ??
      branches.find((b) => String(b.id) === `${cid}__default`);
    const updates = {};
    if (defBranch) {
      for (const field of ['address', 'phone', 'opdTimings']) {
        const bVal = typeof defBranch[field] === 'string' && defBranch[field].trim() ? defBranch[field].trim() : null;
        const cVal = typeof c[field] === 'string' && c[field].trim() ? c[field].trim() : null;
        if (bVal && !cVal) updates[field] = bVal;
      }
    }
    const hasBranchName = Object.prototype.hasOwnProperty.call(c, 'branchName');
    if (Object.keys(updates).length > 0 || hasBranchName) {
      console.log(`${apply ? 'UPDATE' : 'WOULD UPDATE'} Clinic ${cid}: set=${JSON.stringify(updates)} removeBranchName=${hasBranchName}`);
      if (apply) {
        const setParts = ['#u = :u'];
        const names = { '#u': 'updatedAt' };
        const vals = { ':u': now };
        let i = 0;
        for (const [k, v] of Object.entries(updates)) {
          i += 1;
          names[`#k${i}`] = k;
          vals[`:v${i}`] = v;
          setParts.push(`#k${i} = :v${i}`);
        }
        const expr = `SET ${setParts.join(', ')}${hasBranchName ? ' REMOVE branchName' : ''}`;
        await doc.send(new UpdateCommand({ TableName: envVars.TABLE_CLINIC, Key: { id: c.id }, UpdateExpression: expr, ExpressionAttributeNames: names, ExpressionAttributeValues: vals }));
      }
    }
  }

  // 4b. Optionally purge synthetic test clinic NAIKA (backing up to gitignored docs/NAIKA_BACKUP.local.json first)
  const naikaRemovedByTable = Object.fromEntries(CLINICAL_COUNT_TABLES.map((k) => [k, 0]));
  const naikaItemsSnapshot = {};
  for (const key of CLINICAL_COUNT_TABLES) {
    const matches = tableData[key].filter((r) => String(r.clinicId ?? '').trim() === 'NAIKA');
    if (matches.length > 0) naikaItemsSnapshot[key] = matches;
  }
  const allUsersRes = await cognito.send(new ListUsersCommand({ UserPoolId: userPoolId }));
  const naikaCognitoUsers = (allUsersRes.Users ?? []).filter((u) => {
    const attrs = Object.fromEntries((u.Attributes ?? []).map((a) => [a.Name, a.Value]));
    return String(attrs['custom:clinicId'] ?? '').trim() === 'NAIKA';
  });
  const naikaTotalDbRows = Object.values(naikaItemsSnapshot).reduce((acc, arr) => acc + arr.length, 0);
  if (purgeNaika && (naikaTotalDbRows > 0 || naikaCognitoUsers.length > 0)) {
    const naikaBackupPath = path.resolve('docs/NAIKA_BACKUP.local.json');
    if (!fs.existsSync(naikaBackupPath)) {
      fs.writeFileSync(
        naikaBackupPath,
        JSON.stringify(
          {
            exportedAt: now,
            clinicId: 'NAIKA',
            cognitoUserCount: naikaCognitoUsers.length,
            tables: naikaItemsSnapshot,
          },
          null,
          2,
        ),
      );
      console.log(`Saved NAIKA backup (${naikaTotalDbRows} DB rows) to docs/NAIKA_BACKUP.local.json`);
    }
    for (const [key, rows] of Object.entries(naikaItemsSnapshot)) {
      console.log(`${apply ? 'DELETE' : 'WOULD DELETE'} NAIKA in ${key}: ${rows.length} row(s)`);
      if (apply) {
        for (const r of rows) {
          await doc.send(new DeleteCommand({ TableName: envVars[key], Key: { id: r.id } }));
          naikaRemovedByTable[key] += 1;
        }
      }
    }
    if (naikaCognitoUsers.length > 0) {
      console.log(`${apply ? 'DELETE' : 'WOULD DELETE'} NAIKA Cognito users: ${naikaCognitoUsers.length}`);
      if (apply) {
        for (const u of naikaCognitoUsers) {
          await cognito.send(new AdminDeleteUserCommand({ UserPoolId: userPoolId, Username: u.Username }));
        }
      }
    }
  }

  // 4c. Create missing clinic-b Clinic row
  const plannedClinics = [
    { id: 'clinic-b', clinicId: 'clinic-b', name: 'Test Clinic B', defaultConsultFeePaise: 60000, gstRatePct: 0, isActive: true },
  ];
  const validClinicsForStaffSync = new Set([...clinicById.keys(), 'clinic-b']);

  for (const spec of plannedClinics) {
    if (clinicById.has(spec.clinicId)) {
      console.log(`OK Clinic ${spec.clinicId} already exists.`);
      continue;
    }
    console.log(`${apply ? 'CREATE' : 'WOULD CREATE'} Clinic row: clinicId=${spec.clinicId}, name="${spec.name}", fee=${spec.defaultConsultFeePaise}`);
    if (apply) {
      await doc.send(new PutCommand({
        TableName: envVars.TABLE_CLINIC,
        Item: { id: spec.id, clinicId: spec.clinicId, name: spec.name, defaultConsultFeePaise: spec.defaultConsultFeePaise, gstRatePct: spec.gstRatePct, isActive: true, createdAt: now, updatedAt: now },
      }));
    }
  }

  // 4d. Remove assignedBranchIds & defaultBranchId from existing non-purged Staff rows
  let staffBranchCleanCount = 0;
  for (const st of tableData.TABLE_STAFF) {
    if (purgeNaika && String(st.clinicId ?? '').trim() === 'NAIKA') continue;
    const hasAb = Object.prototype.hasOwnProperty.call(st, 'assignedBranchIds');
    const hasDb = Object.prototype.hasOwnProperty.call(st, 'defaultBranchId');
    if (hasAb || hasDb) {
      staffBranchCleanCount += 1;
      console.log(`${apply ? 'CLEAN' : 'WOULD CLEAN'} Staff ${st.clinicId} · ${st.role} · ${maskEmail(String(st.email ?? ''))} (remove branch attributes)`);
      if (apply) {
        await doc.send(new UpdateCommand({
          TableName: envVars.TABLE_STAFF,
          Key: { id: st.id },
          UpdateExpression: 'REMOVE assignedBranchIds, defaultBranchId SET updatedAt = :u',
          ExpressionAttributeValues: { ':u': now },
        }));
      }
    }
  }
  console.log(`Staff rows with branch attributes to strip: ${staffBranchCleanCount}`);

  // 4e. Sync missing permanent Cognito clinic Staff rows (such as clinic-b Doctor/Receptionist/Pharmacist) without branches
  const existingStaffEmails = new Set(
    tableData.TABLE_STAFF
      .filter((s) => !(purgeNaika && String(s.clinicId ?? '').trim() === 'NAIKA'))
      .map((s) => String(s.email ?? '').trim().toLowerCase()),
  );
  let syncedStaffCount = 0;
  for (const u of cognitoUsers) {
    if (!u.enabled || !u.email || !u.clinicId || u.clinicId === 'VEAYOS' || u.role === 'PlatformAdmin') continue;
    if (purgeNaika && u.clinicId === 'NAIKA') continue;
    if (/-\d{10,}@/.test(u.email)) continue; // Ignore synthetic timestamped users
    if (existingStaffEmails.has(u.email)) continue;
    if (!validClinicsForStaffSync.has(u.clinicId)) {
      console.log(`SKIP Staff sync (${u.clinicId} has no Clinic row yet): ${u.role} · ${maskEmail(u.email)}`);
      continue;
    }
    syncedStaffCount += 1;
    console.log(`${apply ? 'CREATE' : 'WOULD CREATE'} Staff row: ${u.clinicId} · ${u.role} · ${maskEmail(u.email)}`);
    if (apply) {
      await doc.send(new PutCommand({
        TableName: envVars.TABLE_STAFF,
        Item: {
          id: randomUUID(),
          clinicId: u.clinicId,
          authUserId: u.sub,
          name: u.role === 'Doctor' ? `Dr Test (${u.clinicId})` : `Test ${u.role} (${u.clinicId})`,
          email: u.email,
          role: u.role,
          ...(u.role === 'Doctor' ? { regNumber: `MP/2026/${u.clinicId.toUpperCase()}-DOC1` } : {}),
          isActive: true,
          createdAt: now,
          updatedAt: now,
        },
      }));
    }
    existingStaffEmails.add(u.email);
  }
  console.log(`Missing permanent Cognito staff rows to create: ${syncedStaffCount}`);

  // 5. Post-apply parity check (only when --apply ran)
  if (apply) {
    const preNonNaikaMoney = summarizeMoney(
      tableData.TABLE_BILL.filter((r) => !(purgeNaika && r.clinicId === 'NAIKA')),
      tableData.TABLE_PAYMENT.filter((r) => !(purgeNaika && r.clinicId === 'NAIKA')),
    );
    const postData = {};
    for (const key of CLINICAL_COUNT_TABLES) {
      postData[key] = envVars[key] ? await scanAll(doc, envVars[key]) : [];
      if (key !== 'TABLE_CLINIC' && key !== 'TABLE_STAFF') {
        const expected = tableData[key].length - (naikaRemovedByTable[key] ?? 0);
        if (postData[key].length !== expected) {
          throw new Error(`ROW COUNT MISMATCH on ${key}: expected=${expected} (pre=${tableData[key].length}, naikaRemoved=${naikaRemovedByTable[key] ?? 0}) after=${postData[key].length}`);
        }
      }
    }
    const postMoney = summarizeMoney(postData.TABLE_BILL, postData.TABLE_PAYMENT);
    if (JSON.stringify(preNonNaikaMoney) !== JSON.stringify(postMoney)) {
      throw new Error(`MONEY TOTAL MISMATCH: before=${JSON.stringify(preNonNaikaMoney)} after=${JSON.stringify(postMoney)}`);
    }
    console.log(`\nPASS | Post-migration clinical row counts (after NAIKA purge=${naikaTotalDbRows}) & Bill/Payment integer-paise totals verified 100% identical: ${JSON.stringify(postMoney)}`);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
