// File: amplify/scripts/bootstrap_platform_admin.mjs
// Purpose: Idempotent one-time CLI bootstrap for the initial VEAYOS PlatformAdmin account (zero passwords in code or Git).

import { randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import {
  AdminAddUserToGroupCommand,
  AdminCreateUserCommand,
  AdminDeleteUserCommand,
  CognitoIdentityProviderClient,
  ListUsersInGroupCommand,
} from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { ListFunctionsCommand, LambdaClient } from '@aws-sdk/client-lambda';
import {
  DynamoDBDocumentClient,
  PutCommand,
  ScanCommand,
} from '@aws-sdk/lib-dynamodb';

const args = process.argv.slice(2);
const apply = args.includes('--apply');
const resend = args.includes('--resend');
const emailIdx = args.indexOf('--email');
const emailArg = emailIdx >= 0 && args[emailIdx + 1] ? args[emailIdx + 1].trim().toLowerCase() : '';
const nameIdx = args.indexOf('--name');
const nameArg = nameIdx >= 0 && args[nameIdx + 1] ? args[nameIdx + 1].trim() : 'VEAYOS Platform Admin';
const profIdx = args.indexOf('--profile');
const profile = profIdx >= 0 && args[profIdx + 1] ? args[profIdx + 1] : 'veayos-allopathy';
const regIdx = args.indexOf('--region');
const region = regIdx >= 0 && args[regIdx + 1] ? args[regIdx + 1] : 'ap-south-1';

process.env.AWS_PROFILE = profile;
process.env.AWS_SDK_LOAD_CONFIG = '1';
process.env.AWS_REGION = region;

function maskEmail(email) {
  const at = email.indexOf('@');
  if (at <= 1) return '***';
  return `${email.slice(0, 2)}***${email.slice(at)}`;
}

async function main() {
  const lambda = new LambdaClient({ region });
  let fns = [];
  try {
    fns = (await lambda.send(new ListFunctionsCommand({}))).Functions ?? [];
  } catch {
    fns = JSON.parse(
      execFileSync('aws', ['lambda', 'list-functions', '--region', region, '--profile', profile, '--output', 'json'], {
        encoding: 'utf8',
      }),
    ).Functions ?? [];
  }
  const fn = fns.find((f) => String(f.FunctionName || '').includes('clinicalopshandler') || Boolean(f.Environment?.Variables?.TABLE_STAFF));
  if (!fn) throw new Error('clinicalOpsHandler Lambda not found.');

  const envVars = fn.Environment?.Variables ?? {};
  const userPoolId = envVars.USER_POOL_ID;
  const staffTable = fn.Environment.Variables.TABLE_STAFF;
  if (!userPoolId || !staffTable) throw new Error('Missing USER_POOL_ID or TABLE_STAFF env.');

  const cognito = new CognitoIdentityProviderClient({ region });
  const doc = DynamoDBDocumentClient.from(new DynamoDBClient({ region }));

  const existingCognito = await cognito.send(
    new ListUsersInGroupCommand({ UserPoolId: userPoolId, GroupName: 'PlatformAdmin' }),
  );
  const activePlatformAdmins = (existingCognito.Users ?? []).filter((u) => {
    const attrs = Object.fromEntries((u.Attributes ?? []).map((a) => [a.Name, a.Value]));
    return u.Enabled !== false && attrs['custom:clinicId'] === 'VEAYOS';
  });

  const staffRes = await doc.send(
    new ScanCommand({
      TableName: staffTable,
      FilterExpression: 'clinicId = :c',
      ExpressionAttributeValues: { ':c': 'VEAYOS' },
    }),
  );
  const existingStaff = staffRes.Items ?? [];

  if (activePlatformAdmins.length > 0) {
    console.log(`PlatformAdmin already exists in Cognito (${activePlatformAdmins.length} active account(s)).`);
    for (const u of activePlatformAdmins) {
      const attrs = Object.fromEntries((u.Attributes ?? []).map((a) => [a.Name, a.Value]));
      const email = String(attrs.email ?? '').toLowerCase();
      console.log(`- Existing: ${maskEmail(email)} status=${u.UserStatus}`);
      if (apply && email && !existingStaff.some((s) => String(s.email ?? '').toLowerCase() === email)) {
        const now = new Date().toISOString();
        await doc.send(
          new PutCommand({
            TableName: staffTable,
            Item: {
              id: attrs['custom:staffId'] || randomUUID(),
              clinicId: 'VEAYOS',
              authUserId: u.Username ?? attrs.sub ?? email,
              name: nameArg,
              email,
              role: 'PlatformAdmin',
              isActive: true,
              createdAt: now,
              updatedAt: now,
            },
          }),
        );
        console.log(`Backfilled missing TABLE_STAFF row for ${maskEmail(email)}.`);
      }
      if (apply && resend && email === emailArg && u.UserStatus === 'FORCE_CHANGE_PASSWORD') {
        await cognito.send(
          new AdminCreateUserCommand({
            UserPoolId: userPoolId,
            Username: email,
            MessageAction: 'RESEND',
            DesiredDeliveryMediums: ['EMAIL'],
          }),
        );
        console.log(`Resent Cognito invitation email to ${maskEmail(email)}.`);
      }
    }
    return;
  }

  if (!emailArg || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(emailArg)) {
    throw new Error('Pass --email <admin-email> when creating the initial PlatformAdmin.');
  }

  console.log(`${apply ? 'CREATE' : 'WOULD CREATE'} initial VEAYOS PlatformAdmin: ${maskEmail(emailArg)} (Cognito invitation email, no password stored in code/logs)`);
  if (!apply) {
    console.log('Dry-run complete. Re-run with --apply to provision in Cognito & Staff.');
    return;
  }

  const staffId = randomUUID();
  const now = new Date().toISOString();
  const created = await cognito.send(
    new AdminCreateUserCommand({
      UserPoolId: userPoolId,
      Username: emailArg,
      DesiredDeliveryMediums: ['EMAIL'],
      UserAttributes: [
        { Name: 'email', Value: emailArg },
        { Name: 'email_verified', Value: 'true' },
        { Name: 'custom:clinicId', Value: 'VEAYOS' },
        { Name: 'custom:staffId', Value: staffId },
      ],
    }),
  );
  const username = created.User?.Username ?? emailArg;
  try {
    await cognito.send(
      new AdminAddUserToGroupCommand({
        UserPoolId: userPoolId,
        Username: username,
        GroupName: 'PlatformAdmin',
      }),
    );
    await doc.send(
      new PutCommand({
        TableName: staffTable,
        Item: {
          id: staffId,
          clinicId: 'VEAYOS',
          authUserId: username,
          name: nameArg,
          email: emailArg,
          role: 'PlatformAdmin',
          isActive: true,
          createdAt: now,
          updatedAt: now,
        },
      }),
    );
  } catch (err) {
    // Compensating rollback leaves nothing half-created.
    try {
      await cognito.send(new AdminDeleteUserCommand({ UserPoolId: userPoolId, Username: username }));
    } catch {
      // Preserve root error
    }
    throw err;
  }
  console.log(`PASS | Initial VEAYOS PlatformAdmin provisioned and emailed via Cognito (${maskEmail(emailArg)}).`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
