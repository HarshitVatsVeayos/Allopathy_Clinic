// File: amplify/scripts/migrate_default_branches.mjs
// Purpose: CLI runner for idempotent default-branch migration (--dry-run default, --apply for live writes) without PII logs.

import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient } from '@aws-sdk/lib-dynamodb';
import { runDefaultBranchMigration } from './migration_core.ts';

function parseArgs(argv) {
  const apply = argv.includes('--apply');
  const dryRun = !apply;
  const getOpt = (flag, fallback) => {
    const idx = argv.indexOf(flag);
    return idx >= 0 && argv[idx + 1] ? argv[idx + 1] : fallback;
  };
  return {
    dryRun,
    profile: getOpt('--profile', process.env.AWS_PROFILE || 'veayos-allopathy'),
    region: getOpt('--region', process.env.AWS_REGION || 'ap-south-1'),
  };
}

function discoverLiveHandlerEnv(profile, region) {
  const rawList = execFileSync(
    'aws',
    ['lambda', 'list-functions', '--region', region, '--profile', profile, '--output', 'json'],
    { encoding: 'utf8' },
  );
  const parsed = JSON.parse(rawList);
  const match = (parsed.Functions ?? []).find((f) =>
    String(f.FunctionName ?? '').includes('clinicalopshandler') ||
    Boolean(f.Environment?.Variables?.TABLE_PATIENT),
  );
  if (!match) {
    throw new Error('Could not locate live clinicalOpsHandler Lambda in ap-south-1.');
  }
  const envVars = match.Environment?.Variables ?? {};
  const tableMap = {};
  for (const [k, v] of Object.entries(envVars)) {
    if (k.startsWith('TABLE_') && v) tableMap[k] = String(v);
  }
  return {
    functionName: match.FunctionName,
    userPoolId: envVars.USER_POOL_ID || undefined,
    tableMap,
  };
}

async function main() {
  const { dryRun, profile, region } = parseArgs(process.argv.slice(2));
  process.env.AWS_PROFILE = profile;
  process.env.AWS_SDK_LOAD_CONFIG = '1';
  process.env.AWS_REGION = region;

  const { functionName, userPoolId, tableMap } = discoverLiveHandlerEnv(profile, region);
  const doc = DynamoDBDocumentClient.from(new DynamoDBClient({ region }));
  const cognito = new CognitoIdentityProviderClient({ region });

  console.log(
    `Mode: ${dryRun ? 'DRY-RUN (read-only)' : 'APPLY (live DynamoDB/Cognito)'} | Region: ${region} | Handler: ${functionName}`,
  );
  const report = await runDefaultBranchMigration({
    doc,
    cognito,
    userPoolId,
    tableMap,
    dryRun,
  });

  console.log('\n--- Organization & Account Migration ---');
  console.log(`Default branches to create: ${report.defaultBranchesToCreate} (already present: ${report.existingDefaultBranches})`);
  console.log(`Staff needing assignedBranchIds/role update: ${report.staffNeedingBranches}`);
  console.log(`VEAYOS Admin -> PlatformAdmin Cognito moves: ${report.platformAdminMovesNeeded}`);

  console.log('\n--- Branch-Level & Metadata Table Row Counts ---');
  for (const row of report.tableCounts) {
    console.log(
      `${row.tableKey.padEnd(26)} | deployed=${row.tableName ? 'yes' : 'no '} | total=${String(row.totalRows).padStart(4)} | missingBranch=${String(row.rowsNeedingBranch).padStart(4)}`,
    );
  }

  console.log('\n--- Clinic-Shared Tables (Preserved Clinic-Wide) ---');
  for (const row of report.clinicSharedCounts) {
    console.log(`${row.tableKey.padEnd(32)} | total=${String(row.totalRows).padStart(4)}`);
  }

  console.log('\n--- Counts & Money Totals (Integer Paise) ---');
  console.log('Before:', JSON.stringify(report.before));
  if (!dryRun) {
    console.log('After: ', JSON.stringify(report.after));
    assert.deepEqual(
      report.after,
      report.before,
      'POST-MIGRATION PARITY FAILURE: Counts or paise totals changed!',
    );
    console.log('PARITY VERIFIED: Zero change in visits, queue, bills, or integer-paise money totals.');
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
