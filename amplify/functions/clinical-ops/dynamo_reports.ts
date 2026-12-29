// File: amplify/functions/clinical-ops/dynamo_reports.ts
// Purpose: Server-enforced clinic revenue/visit reports and read-only DynamoDB PITR backup status.

import {
  DescribeContinuousBackupsCommand,
  DynamoDBClient,
} from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, ScanCommand } from '@aws-sdk/lib-dynamodb';

import { requireRole } from './authz.ts';
import { aggregateClinicReports } from './report_math.ts';
import { type CallerContext, ForbiddenError, ValidationError } from './types.ts';

const ddb = new DynamoDBClient({});
const doc = DynamoDBDocumentClient.from(ddb);

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function validateDateOpt(raw: unknown, label: string): string | null {
  if (typeof raw !== 'string' || !raw.trim()) return null;
  const trimmed = raw.trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(trimmed)) {
    throw new ValidationError(`${label} must use YYYY-MM-DD format.`);
  }
  return trimmed;
}

/**
 * Handles zero-PII revenue/visit reports and read-only PITR backup verification.
 * Why: Doctors see only their own clinic metrics while VEAYOS Admins oversee clinics and backups
 * without reading any patient PII or clinical notes.
 */
export async function handleReportsOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  switch (field) {
    case 'getClinicReports': {
      requireRole(caller, ['Admin', 'Doctor'], 'view clinic reports');
      const requestedClinic =
        typeof args.clinicId === 'string' && args.clinicId.trim()
          ? args.clinicId.trim()
          : null;
      // Why: Doctors must remain isolated to their own clinic even if a different clinicId is requested.
      if (caller.role === 'Doctor' && requestedClinic && requestedClinic !== caller.clinicId) {
        throw new ForbiddenError('Doctor cannot view another clinic reports.');
      }
      const filterClinicId =
        caller.role === 'Doctor' ? caller.clinicId : requestedClinic;
      const fromDate = validateDateOpt(args.fromDate, 'fromDate');
      const toDate = validateDateOpt(args.toDate, 'toDate');
      if (fromDate && toDate && fromDate > toDate) {
        throw new ValidationError('fromDate cannot be after toDate.');
      }

      const [clinics, visits, queueEntries, bills, payments] = await Promise.all([
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CLINIC') })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_VISIT') })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_QUEUE_ENTRY') })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_BILL') })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_PAYMENT') })),
      ]);

      return {
        fromDate,
        toDate,
        filterClinicId,
        ...aggregateClinicReports({
          clinics: clinics.Items ?? [],
          visits: visits.Items ?? [],
          queueEntries: queueEntries.Items ?? [],
          bills: bills.Items ?? [],
          payments: payments.Items ?? [],
          filterClinicId,
          fromDate,
          toDate,
        }),
      };
    }

    case 'getBackupStatus': {
      requireRole(caller, ['Admin'], 'view backup status');
      // Inspect every TABLE_* DynamoDB model table wired to this handler (all 24 app models).
      const tableKeys = Object.keys(process.env)
        .filter((k) => k.startsWith('TABLE_') && Boolean(process.env[k]))
        .sort();
      const checks = await Promise.all(
        tableKeys.map(async (envKey) => {
          const tableName = process.env[envKey]!;
          const res = await ddb.send(
            new DescribeContinuousBackupsCommand({ TableName: tableName }),
          );
          const pitr =
            res.ContinuousBackupsDescription?.PointInTimeRecoveryDescription;
          return {
            tableKey: envKey,
            tableName,
            continuousBackupsStatus:
              res.ContinuousBackupsDescription?.ContinuousBackupsStatus ?? 'UNKNOWN',
            pointInTimeRecoveryStatus:
              pitr?.PointInTimeRecoveryStatus ?? 'DISABLED',
            earliestRestorableDateTime:
              pitr?.EarliestRestorableDateTime?.toISOString() ?? null,
            latestRestorableDateTime:
              pitr?.LatestRestorableDateTime?.toISOString() ?? null,
          };
        }),
      );
      const pitrEnabledCount = checks.filter(
        (c) => c.pointInTimeRecoveryStatus === 'ENABLED',
      ).length;
      return {
        region: process.env.AWS_REGION ?? 'ap-south-1',
        checkedAt: new Date().toISOString(),
        pitrEnabledCount,
        pitrTotalChecked: checks.length,
        allPitrEnabled: checks.length > 0 && pitrEnabledCount === checks.length,
        s3ObjectVersioningEnabled: false,
        awsBackupVaultConfigured: false,
        tables: checks,
      };
    }

    default:
      return null;
  }
}
