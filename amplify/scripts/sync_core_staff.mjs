// File: amplify/scripts/sync_core_staff.mjs
// Purpose: Idempotently creates missing DynamoDB Staff rows for permanent Cognito clinic test users without deleting anything.

import { randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import {
  CognitoIdentityProviderClient,
  ListUsersInGroupCommand,
} from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  PutCommand,
  ScanCommand,
} from '@aws-sdk/lib-dynamodb';

const args = process.argv.slice(2);
const apply = args.includes('--apply');
const profileIdx = args.indexOf('--profile');
const profile = profileIdx >= 0 && args[profileIdx + 1] ? args[profileIdx + 1] : 'veayos-allopathy';
const region = 'ap-south-1';

process.env.AWS_PROFILE = profile;
process.env.AWS_SDK_LOAD_CONFIG = '1';
process.env.AWS_REGION = region;

const fns = JSON.parse(
  execFileSync('aws', ['lambda', 'list-functions', '--region', region, '--profile', profile, '--output', 'json'], {
    encoding: 'utf8',
  }),
).Functions;
const fn = fns.find((f) => String(f.FunctionName || '').includes('clinicalopshandler') || Boolean(f.Environment?.Variables?.TABLE_STAFF));
if (!fn) throw new Error('Could not find clinicalOpsHandler Lambda');

const staffTable = fn.Environment.Variables.TABLE_STAFF;
const branchTable = fn.Environment.Variables.TABLE_BRANCH;
const userPoolId = fn.Environment.Variables.USER_POOL_ID;

const doc = DynamoDBDocumentClient.from(new DynamoDBClient({ region }));
const cognito = new CognitoIdentityProviderClient({ region });

const [staffRes, branchRes] = await Promise.all([
  doc.send(new ScanCommand({ TableName: staffTable })),
  doc.send(new ScanCommand({ TableName: branchTable })),
]);

const existingEmails = new Set((staffRes.Items ?? []).map((s) => String(s.email ?? '').toLowerCase()));
const defaultBranchByClinic = new Map();
for (const b of branchRes.Items ?? []) {
  if (b.isActive !== false && (!defaultBranchByClinic.has(b.clinicId) || b.isDefault)) {
    defaultBranchByClinic.set(String(b.clinicId), String(b.id));
  }
}

const roles = ['Doctor', 'Nurse', 'Receptionist', 'Pharmacist', 'Admin'];
let created = 0;
const now = new Date().toISOString();

for (const role of roles) {
  const res = await cognito.send(new ListUsersInGroupCommand({ UserPoolId: userPoolId, GroupName: role }));
  for (const u of res.Users ?? []) {
    const attrs = Object.fromEntries((u.Attributes ?? []).map((a) => [a.Name, a.Value]));
    const email = String(attrs.email ?? '').trim().toLowerCase();
    const clinicId = String(attrs['custom:clinicId'] ?? '').trim();
    if (!email || !clinicId || clinicId === 'VEAYOS') continue;
    if (/-\d{10,}@/.test(email)) continue; // Skip synthetic timestamped test accounts
    if (existingEmails.has(email)) continue;

    const defaultBranchId = defaultBranchByClinic.get(clinicId);
    if (!defaultBranchId) {
      console.log(`SKIP (no branch row yet for clinic=${clinicId}): ${email} (${role})`);
      continue;
    }

    const item = {
      id: randomUUID(),
      clinicId,
      authUserId: attrs.sub ?? u.Username ?? email,
      name: role === 'Doctor' ? `Dr Test (${clinicId})` : `Test ${role} (${clinicId})`,
      email,
      role,
      ...(role === 'Doctor' ? { regNumber: `MP/2026/${clinicId.toUpperCase()}-DOC1` } : {}),
      assignedBranchIds: [defaultBranchId],
      defaultBranchId,
      isActive: u.Enabled !== false,
      createdAt: now,
      updatedAt: now,
    };
    console.log(`${apply ? 'CREATE' : 'WOULD CREATE'}: ${clinicId} · ${role} · ${email} -> [${defaultBranchId}]`);
    if (apply) {
      await doc.send(new PutCommand({ TableName: staffTable, Item: item }));
      created += 1;
    }
    existingEmails.add(email);
  }
}
console.log(`Done. Mode=${apply ? 'APPLY' : 'DRY-RUN'}, created=${created}`);
