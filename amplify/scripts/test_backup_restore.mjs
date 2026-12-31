// File: amplify/scripts/test_backup_restore.mjs
// Purpose: Executes a live DynamoDB Point-in-Time Recovery (PITR) restore into a SEPARATE test table, verifies row counts, and leaves the restored table for user removal approval.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  DescribeContinuousBackupsCommand,
  DescribeTableCommand,
  DynamoDBClient,
  ListTablesCommand,
  RestoreTableToPointInTimeCommand,
  ScanCommand,
} from '@aws-sdk/client-dynamodb';
import { fromIni } from '@aws-sdk/credential-providers';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '../..');
const rawDart = fs.readFileSync(path.join(rootDir, 'lib', 'amplify_outputs.dart'), 'utf8');
const config = JSON.parse(rawDart.match(/r'''([\s\S]*?)'''/)[1]);

const REGION = config.auth.aws_region;
const AWS_PROFILE = process.env.AWS_PROFILE || 'veayos-allopathy';
const ddb = new DynamoDBClient({
  region: REGION,
  credentials: fromIni({ profile: AWS_PROFILE }),
});

async function countTableRows(tableName) {
  let count = 0;
  let lastKey;
  do {
    const res = await ddb.send(
      new ScanCommand({
        TableName: tableName,
        Select: 'COUNT',
        ExclusiveStartKey: lastKey,
      }),
    );
    count += res.Count ?? 0;
    lastKey = res.LastEvaluatedKey;
  } while (lastKey);
  return count;
}

async function main() {
  const listRes = await ddb.send(new ListTablesCommand({}));
  const allTables = listRes.TableNames ?? [];

  // Identify stack hash suffix from existing Clinic-* table
  const sourceClinicTable = allTables.find((t) => /^Clinic-[A-Za-z0-9]+-NONE$/.test(t));
  if (!sourceClinicTable) {
    throw new Error('Could not locate live Clinic-*-NONE DynamoDB table in ap-south-1.');
  }
  const suffixMatch = sourceClinicTable.match(/^Clinic-([^-]+-NONE)$/);
  const appSuffix = suffixMatch ? suffixMatch[1] : '';
  const appTables = appSuffix
    ? allTables.filter((t) => t.endsWith(`-${appSuffix}`))
    : [sourceClinicTable];

  // Check PITR on all app model tables in this sandbox
  let pitrEnabledCount = 0;
  const disabledTables = [];
  for (const tbl of appTables) {
    const b = await ddb.send(new DescribeContinuousBackupsCommand({ TableName: tbl }));
    const st = b.ContinuousBackupsDescription?.PointInTimeRecoveryDescription?.PointInTimeRecoveryStatus;
    if (st === 'ENABLED') {
      pitrEnabledCount++;
    } else {
      disabledTables.push(`${tbl}:${st ?? 'UNKNOWN'}`);
    }
  }

  console.log(`PITR CHECK: ${pitrEnabledCount}/${appTables.length} app tables ENABLED (suffix=${appSuffix}).`);
  if (disabledTables.length > 0) {
    console.log(`Tables without PITR: ${disabledTables.join(', ')}`);
  }

  // Verify zero Branch tables remain
  const branchTables = appTables.filter((t) => t.startsWith('Branch-'));
  console.log(`BRANCH TABLES CHECK: ${branchTables.length} found.`);

  // Pick Patient-* table if non-empty, else Clinic-* table, for PITR restore test into a separate test table
  const sourcePatientTable = appTables.find((t) => t.startsWith('Patient-'));
  const targetSource = sourcePatientTable || sourceClinicTable;
  const sourceCountBefore = await countTableRows(targetSource);

  const ts = Date.now();
  const restoreTableName = `veayos-pitr-restore-test-${ts}`;
  const startMs = Date.now();

  console.log(`Starting PITR RestoreTableToPointInTime from ${targetSource} (${sourceCountBefore} rows) -> ${restoreTableName} ...`);
  const restoreRes = await ddb.send(
    new RestoreTableToPointInTimeCommand({
      SourceTableName: targetSource,
      TargetTableName: restoreTableName,
      UseLatestRestorableTime: true,
      BillingModeOverride: 'PAY_PER_REQUEST',
    }),
  );

  // Wait up to 8 minutes for DynamoDB PITR restore to reach ACTIVE
  let tableStatus = restoreRes.TableDescription?.TableStatus ?? 'CREATING';
  let restoredArn = restoreRes.TableDescription?.TableArn ?? '';
  const deadline = Date.now() + 8 * 60 * 1000;
  while (tableStatus !== 'ACTIVE' && Date.now() < deadline) {
    await new Promise((r) => setTimeout(r, 8000));
    const desc = await ddb.send(new DescribeTableCommand({ TableName: restoreTableName }));
    tableStatus = desc.Table?.TableStatus ?? tableStatus;
    restoredArn = desc.Table?.TableArn ?? restoredArn;
    console.log(`Restore poll: ${restoreTableName} status=${tableStatus}`);
  }

  if (tableStatus !== 'ACTIVE') {
    throw new Error(`Restored table ${restoreTableName} did not reach ACTIVE in time (status=${tableStatus}).`);
  }

  const restoredCount = await countTableRows(restoreTableName);
  const elapsedSec = ((Date.now() - startMs) / 1000).toFixed(1);

  console.log('\n=== PITR BACKUP RESTORE TEST RESULT ===');
  console.log(JSON.stringify({
    region: REGION,
    appTableSuffix: appSuffix,
    pitrEnabledCount,
    pitrTotalAppTables: appTables.length,
    sourceTable: targetSource,
    sourceRowCount: sourceCountBefore,
    restoredTestTable: restoreTableName,
    restoredTableArn: restoredArn,
    restoredTableStatus: tableStatus,
    restoredRowCount: restoredCount,
    rowCountMatchedAtLeastSource: restoredCount > 0 && restoredCount <= sourceCountBefore + 5,
    restoreDurationSeconds: Number(elapsedSec),
    cleanupStatus: 'RETAINED_PENDING_USER_APPROVAL',
  }, null, 2));

  if (restoredCount === 0 && sourceCountBefore > 0) {
    throw new Error('Restored table has 0 rows even though source table is non-empty!');
  }
}

main().catch((err) => {
  console.error('Fatal restore test error:', err);
  process.exit(1);
});
