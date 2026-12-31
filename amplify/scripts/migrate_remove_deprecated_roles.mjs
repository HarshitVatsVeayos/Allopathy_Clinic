// File: amplify/scripts/migrate_remove_deprecated_roles.mjs
// Purpose: Safely removes users from deprecated Cognito groups (Nurse, Admin) and marks old Staff rows inactive without deleting patient data.

import { execFileSync } from 'node:child_process';
import {
  AdminDisableUserCommand,
  AdminRemoveUserFromGroupCommand,
  CognitoIdentityProviderClient,
  ListUsersInGroupCommand,
} from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  ScanCommand,
  UpdateCommand,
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
const patientTable = fn.Environment.Variables.TABLE_PATIENT;
const userPoolId = fn.Environment.Variables.USER_POOL_ID;

const doc = DynamoDBDocumentClient.from(new DynamoDBClient({ region }));
const cognito = new CognitoIdentityProviderClient({ region });

const beforePatients = (await doc.send(new ScanCommand({ TableName: patientTable, Select: 'COUNT' }))).Count ?? 0;

for (const groupName of ['Admin', 'Nurse']) {
  try {
    const res = await cognito.send(new ListUsersInGroupCommand({ UserPoolId: userPoolId, GroupName: groupName }));
    for (const u of res.Users ?? []) {
      const uname = u.Username;
      if (!uname) continue;
      console.log(`${apply ? 'DETACH+DISABLE' : 'WOULD DETACH+DISABLE'} Cognito user from ${groupName}: ${uname}`);
      if (apply) {
        await cognito.send(new AdminRemoveUserFromGroupCommand({ UserPoolId: userPoolId, Username: uname, GroupName: groupName }));
        if (u.Enabled !== false) {
          await cognito.send(new AdminDisableUserCommand({ UserPoolId: userPoolId, Username: uname }));
        }
      }
    }
  } catch (err) {
    const name = err?.name;
    if (name === 'ResourceNotFoundException') {
      console.log(`Cognito group ${groupName} already absent.`);
    } else {
      throw err;
    }
  }
}

const staffRes = await doc.send(new ScanCommand({ TableName: staffTable }));
const now = new Date().toISOString();
for (const s of staffRes.Items ?? []) {
  const role = String(s.role ?? '');
  if ((role === 'Admin' || role === 'Nurse') && s.isActive !== false) {
    console.log(`${apply ? 'DEACTIVATE' : 'WOULD DEACTIVATE'} Staff record ${s.id} (${role} · ${s.clinicId})`);
    if (apply) {
      await doc.send(
        new UpdateCommand({
          TableName: staffTable,
          Key: { id: s.id },
          UpdateExpression: 'SET isActive = :f, updatedAt = :u',
          ExpressionAttributeValues: { ':f': false, ':u': now },
        }),
      );
    }
  }
}

const afterPatients = (await doc.send(new ScanCommand({ TableName: patientTable, Select: 'COUNT' }))).Count ?? 0;
console.log(`Done. Mode=${apply ? 'APPLY' : 'DRY-RUN'}, PatientCountBefore=${beforePatients}, PatientCountAfter=${afterPatients}`);
