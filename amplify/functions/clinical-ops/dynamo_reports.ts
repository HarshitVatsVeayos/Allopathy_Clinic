// File: amplify/functions/clinical-ops/dynamo_reports.ts
// Purpose: Server-enforced zero-PII clinic analytics (Doctor-only diagnoses) and PlatformAdmin backups.

import {
  DescribeContinuousBackupsCommand,
  DynamoDBClient,
} from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, ScanCommand } from '@aws-sdk/lib-dynamodb';

import {
  requirePlatformAdmin,
  requireRole,
} from './authz.ts';
import type { CareDocClient } from './dynamo_chronic.ts';
import { aggregateClinicReports } from './report_math.ts';
import { type CallerContext, ForbiddenError, ValidationError } from './types.ts';

const ddb = new DynamoDBClient({});
const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(ddb);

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
 * Handles zero-PII clinic analytics and PlatformAdmin-only PITR backup verification.
 * Why: PlatformAdmin sees cross-clinic totals and AWS PITR (without commonDiagnoses);
 * clinic Doctors see own clinic totals plus Doctor-only commonDiagnoses without patient identity.
 */
export async function handleReportsOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
): Promise<unknown> {
  switch (field) {
    case 'getClinicReports': {
      requireRole(caller, ['PlatformAdmin', 'Doctor'], 'view clinic analytics');
      const requestedClinic =
        typeof args.clinicId === 'string' && args.clinicId.trim()
          ? args.clinicId.trim()
          : null;

      if (caller.role !== 'PlatformAdmin' && requestedClinic && requestedClinic !== caller.clinicId) {
        throw new ForbiddenError('Cross-clinic analytics access is forbidden.');
      }

      const filterClinicId =
        caller.role === 'PlatformAdmin' ? requestedClinic : caller.clinicId;

      const fromDate = validateDateOpt(args.fromDate, 'fromDate');
      const toDate = validateDateOpt(args.toDate, 'toDate');
      if (fromDate && toDate && fromDate > toDate) {
        throw new ValidationError('fromDate cannot be after toDate.');
      }

      const includeDiagnoses = caller.role === 'Doctor';
      const [clinics, visits, queueEntries, bills, payments, diagnoses] =
        await Promise.all([
          doc.send(new ScanCommand({ TableName: tbl('TABLE_CLINIC') })),
          doc.send(new ScanCommand({ TableName: tbl('TABLE_VISIT') })),
          doc.send(new ScanCommand({ TableName: tbl('TABLE_QUEUE_ENTRY') })),
          doc.send(new ScanCommand({ TableName: tbl('TABLE_BILL') })),
          doc.send(new ScanCommand({ TableName: tbl('TABLE_PAYMENT') })),
          // Why: Only Doctors may read aggregated diagnosis statistics; PlatformAdmin receives empty commonDiagnoses.
          includeDiagnoses
            ? doc.send(new ScanCommand({ TableName: tbl('TABLE_DIAGNOSIS') }))
            : Promise.resolve({ Items: [] }),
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
          diagnoses: diagnoses.Items ?? [],
          includeCommonDiagnoses: includeDiagnoses,
          filterClinicId,
          fromDate,
          toDate,
        }),
      };
    }

    case 'getBackupStatus': {
      // Why: Only PlatformAdmin inspects AWS DynamoDB PITR status across account tables.
      requirePlatformAdmin(caller, 'view backup status');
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
