// File: amplify/scripts/migration_core.ts
// Purpose: Idempotent default-branch migration core and pre/post row-count & paise-parity verifier (zero PII).

import {
  AdminAddUserToGroupCommand,
  AdminRemoveUserFromGroupCommand,
  ListUsersInGroupCommand,
} from '@aws-sdk/client-cognito-identity-provider';
import {
  PutCommand,
  ScanCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { defaultBranchIdForClinic } from '../functions/clinical-ops/authz.ts';

/** Branch-level DynamoDB tables whose existing records move under `${clinicId}__default`. */
export const BRANCH_SCOPED_TABLE_KEYS = [
  'TABLE_APPOINTMENT',
  'TABLE_QUEUE_ENTRY',
  'TABLE_VISIT',
  'TABLE_PRIVATE_NOTE',
  'TABLE_DIAGNOSIS',
  'TABLE_PRESCRIPTION',
  'TABLE_LAB_ORDER',
  'TABLE_LAB_RESULT',
  'TABLE_STOCK_BATCH',
  'TABLE_PURCHASE_ENTRY',
  'TABLE_PURCHASE_RETURN',
  'TABLE_DISPENSE',
  'TABLE_BILL',
  'TABLE_PAYMENT',
  'TABLE_CLINICAL_DOCUMENT',
] as const;

/** Clinic-shared tables that receive additive branch provenance tags without cross-branch blocking. */
export const TAGGED_METADATA_TABLE_KEYS = [
  'TABLE_VITALS',
  'TABLE_AUDIT_LOG',
] as const;

/** Clinic-level shared tables that remain scoped by `clinicId` across all clinic branches. */
export const CLINIC_SHARED_TABLE_KEYS = [
  'TABLE_PATIENT',
  'TABLE_ALLERGY',
  'TABLE_CHRONIC_CONDITION',
  'TABLE_FAMILY_HISTORY',
  'TABLE_CURRENT_MEDICINE',
  'TABLE_PAST_HISTORY',
  'TABLE_PATIENT_VACCINATION',
  'TABLE_CHRONIC_FOLLOW_UP',
  'TABLE_MEDICINE',
  'TABLE_SUPPLIER',
  'TABLE_PRESCRIPTION_TEMPLATE',
  'TABLE_DOCUMENT_TEMPLATE',
  'TABLE_CLINIC_VACCINE_SCHEDULE',
] as const;

/** Minimal DocumentClient contract for live AWS and unit-test migration runs. */
export interface MigrationDocClient {
  send(command: unknown): Promise<{
    Items?: Array<Record<string, unknown>>;
    LastEvaluatedKey?: Record<string, unknown>;
  }>;
}

/** Minimal Cognito contract for PlatformAdmin group migration. */
export interface MigrationCognitoClient {
  send(command: unknown): Promise<{
    Users?: Array<{
      Username?: string;
      Attributes?: Array<{ Name?: string; Value?: string }>;
    }>;
  }>;
}

export interface TableMigrationCount {
  tableKey: string;
  tableName: string | null;
  totalRows: number;
  rowsNeedingBranch: number;
}

export interface TotalsSnapshot {
  clinicsCount: number;
  staffCount: number;
  visitsTotal: number;
  visitsSigned: number;
  visitsDraft: number;
  visitsSuperseded: number;
  queueTotal: number;
  billsCount: number;
  billedPaise: number;
  gstPaise: number;
  collectedPaise: number;
  refundedPaise: number;
  duePaise: number;
  paymentsCount: number;
  cashCollectedPaise: number;
  upiCollectedPaise: number;
}

async function scanAllItems(
  doc: MigrationDocClient,
  tableName: string,
): Promise<Array<Record<string, unknown>>> {
  const all: Array<Record<string, unknown>> = [];
  let exclusiveStartKey: Record<string, unknown> | undefined;
  do {
    const res = await doc.send(
      new ScanCommand({
        TableName: tableName,
        ...(exclusiveStartKey ? { ExclusiveStartKey: exclusiveStartKey } : {}),
      }),
    );
    all.push(...(res.Items ?? []));
    exclusiveStartKey = res.LastEvaluatedKey;
  } while (exclusiveStartKey);
  return all;
}

function hasBranch(item: Record<string, unknown>): boolean {
  return typeof item.branchId === 'string' && item.branchId.trim().length > 0;
}

function needsBranchUpdate(
  tableKey: string,
  item: Record<string, unknown>,
): boolean {
  const cid = String(item.clinicId ?? '').trim();
  if (!cid) return false;
  if (tableKey === 'TABLE_AUDIT_LOG' && cid === 'VEAYOS') return false;
  return !hasBranch(item);
}

/**
 * Computes zero-PII row counts and integer-paise money totals across clinic operational tables.
 * Why: Proves pre- and post-migration data continuity with exact paise parity.
 */
export async function computeTotalsSnapshot(
  doc: MigrationDocClient,
  tableMap: Record<string, string>,
): Promise<TotalsSnapshot> {
  const [clinics, staff, visits, queues, bills, payments] = await Promise.all([
    tableMap.TABLE_CLINIC ? scanAllItems(doc, tableMap.TABLE_CLINIC) : [],
    tableMap.TABLE_STAFF ? scanAllItems(doc, tableMap.TABLE_STAFF) : [],
    tableMap.TABLE_VISIT ? scanAllItems(doc, tableMap.TABLE_VISIT) : [],
    tableMap.TABLE_QUEUE_ENTRY ? scanAllItems(doc, tableMap.TABLE_QUEUE_ENTRY) : [],
    tableMap.TABLE_BILL ? scanAllItems(doc, tableMap.TABLE_BILL) : [],
    tableMap.TABLE_PAYMENT ? scanAllItems(doc, tableMap.TABLE_PAYMENT) : [],
  ]);

  let visitsSigned = 0;
  let visitsDraft = 0;
  let visitsSuperseded = 0;
  for (const v of visits) {
    if (v.status === 'Signed') visitsSigned += 1;
    else if (v.status === 'Superseded') visitsSuperseded += 1;
    else visitsDraft += 1;
  }

  let billedPaise = 0;
  let gstPaise = 0;
  let collectedPaise = 0;
  let refundedPaise = 0;
  let duePaise = 0;
  for (const b of bills) {
    billedPaise += Math.trunc(Number(b.totalPaise ?? 0));
    gstPaise += Math.trunc(Number(b.gstPaise ?? 0));
    collectedPaise += Math.trunc(Number(b.paidPaise ?? 0));
    refundedPaise += Math.trunc(Number(b.refundedPaise ?? 0));
    duePaise += Math.trunc(Number(b.duePaise ?? 0));
  }

  let cashCollectedPaise = 0;
  let upiCollectedPaise = 0;
  for (const p of payments) {
    if (p.type === 'Refund' || p.isRefund === true) continue;
    const amt = Math.trunc(Number(p.amountPaise ?? 0));
    if (p.mode === 'UPI') upiCollectedPaise += amt;
    else cashCollectedPaise += amt;
  }

  return {
    clinicsCount: clinics.length,
    staffCount: staff.length,
    visitsTotal: visits.length,
    visitsSigned,
    visitsDraft,
    visitsSuperseded,
    queueTotal: queues.length,
    billsCount: bills.length,
    billedPaise,
    gstPaise,
    collectedPaise,
    refundedPaise,
    duePaise,
    paymentsCount: payments.length,
    cashCollectedPaise,
    upiCollectedPaise,
  };
}

/**
 * Inspects (--dry-run) or applies (--apply) default-branch migration, Staff assignments,
 * and VEAYOS PlatformAdmin group separation without deleting or altering clinical totals.
 */
export async function runDefaultBranchMigration(params: {
  doc: MigrationDocClient;
  cognito?: MigrationCognitoClient | null;
  userPoolId?: string;
  tableMap: Record<string, string>;
  dryRun: boolean;
}): Promise<{
  dryRun: boolean;
  defaultBranchesToCreate: number;
  existingDefaultBranches: number;
  staffNeedingBranches: number;
  platformAdminMovesNeeded: number;
  tableCounts: TableMigrationCount[];
  clinicSharedCounts: Array<{ tableKey: string; totalRows: number }>;
  before: TotalsSnapshot;
  after: TotalsSnapshot;
}> {
  const { doc, cognito, userPoolId, tableMap, dryRun } = params;
  const now = new Date().toISOString();
  const before = await computeTotalsSnapshot(doc, tableMap);

  const clinics = tableMap.TABLE_CLINIC
    ? await scanAllItems(doc, tableMap.TABLE_CLINIC)
    : [];
  const existingBranches = tableMap.TABLE_BRANCH
    ? await scanAllItems(doc, tableMap.TABLE_BRANCH)
    : [];
  const existingBranchIds = new Set(existingBranches.map((b) => String(b.id ?? '')));

  let defaultBranchesToCreate = 0;
  let existingDefaultBranches = 0;
  for (const c of clinics) {
    const cid = String(c.clinicId ?? '').trim();
    if (!cid || cid === 'VEAYOS') continue;
    const defId = defaultBranchIdForClinic(cid);
    if (existingBranchIds.has(defId)) {
      existingDefaultBranches += 1;
      continue;
    }
    defaultBranchesToCreate += 1;
    if (!dryRun && tableMap.TABLE_BRANCH) {
      await doc.send(
        new PutCommand({
          TableName: tableMap.TABLE_BRANCH,
          Item: {
            id: defId,
            clinicId: cid,
            name:
              typeof c.branchName === 'string' && c.branchName.trim()
                ? c.branchName.trim()
                : 'Main Branch',
            code: 'MAIN',
            address: typeof c.address === 'string' ? c.address : null,
            phone: typeof c.phone === 'string' ? c.phone : null,
            opdTimings: typeof c.opdTimings === 'string' ? c.opdTimings : null,
            isDefault: true,
            isActive: c.isActive !== false,
            createdAt: c.createdAt ?? now,
            updatedAt: now,
          },
          ConditionExpression: 'attribute_not_exists(id)',
        }),
      );
    }
  }

  let platformAdminMovesNeeded = 0;
  if (cognito && userPoolId) {
    const adminRes = await cognito.send(
      new ListUsersInGroupCommand({ UserPoolId: userPoolId, GroupName: 'Admin' }),
    );
    for (const u of adminRes.Users ?? []) {
      const clinicAttr = u.Attributes?.find((a) => a.Name === 'custom:clinicId')?.Value;
      if (clinicAttr === 'VEAYOS' && u.Username) {
        platformAdminMovesNeeded += 1;
        if (!dryRun) {
          await cognito.send(
            new AdminAddUserToGroupCommand({
              UserPoolId: userPoolId,
              Username: u.Username,
              GroupName: 'PlatformAdmin',
            }),
          );
          await cognito.send(
            new AdminRemoveUserFromGroupCommand({
              UserPoolId: userPoolId,
              Username: u.Username,
              GroupName: 'Admin',
            }),
          );
        }
      }
    }
  }

  const staffRows = tableMap.TABLE_STAFF
    ? await scanAllItems(doc, tableMap.TABLE_STAFF)
    : [];
  let staffNeedingBranches = 0;
  for (const s of staffRows) {
    const sid = String(s.id ?? '');
    const cid = String(s.clinicId ?? '').trim();
    if (!sid || !cid) continue;
    const isPlatform = cid === 'VEAYOS' || s.role === 'PlatformAdmin';
    if (isPlatform) {
      if (s.role !== 'PlatformAdmin') {
        staffNeedingBranches += 1;
        if (!dryRun && tableMap.TABLE_STAFF) {
          await doc.send(
            new UpdateCommand({
              TableName: tableMap.TABLE_STAFF,
              Key: { id: sid },
              UpdateExpression: 'SET #r = :pa, assignedBranchIds = :empty, updatedAt = :now',
              ExpressionAttributeNames: { '#r': 'role' },
              ExpressionAttributeValues: { ':pa': 'PlatformAdmin', ':empty': [], ':now': now },
            }),
          );
        }
      }
      continue;
    }
    const existingList = Array.isArray(s.assignedBranchIds)
      ? s.assignedBranchIds.map((b) => String(b).trim()).filter(Boolean)
      : [];
    const defBranch = defaultBranchIdForClinic(cid);
    if (existingList.length === 0 || !s.defaultBranchId) {
      staffNeedingBranches += 1;
      if (!dryRun && tableMap.TABLE_STAFF) {
        const nextList = existingList.length > 0 ? existingList : [defBranch];
        const nextDef =
          typeof s.defaultBranchId === 'string' && nextList.includes(s.defaultBranchId)
            ? s.defaultBranchId
            : nextList[0];
        await doc.send(
          new UpdateCommand({
            TableName: tableMap.TABLE_STAFF,
            Key: { id: sid },
            UpdateExpression:
              'SET assignedBranchIds = :ab, defaultBranchId = :db, updatedAt = :now',
            ExpressionAttributeValues: { ':ab': nextList, ':db': nextDef, ':now': now },
          }),
        );
      }
    }
  }

  const allTargetKeys = [...BRANCH_SCOPED_TABLE_KEYS, ...TAGGED_METADATA_TABLE_KEYS];
  const tableCounts: TableMigrationCount[] = [];
  for (const key of allTargetKeys) {
    const tName = tableMap[key] ?? null;
    if (!tName) {
      tableCounts.push({ tableKey: key, tableName: null, totalRows: 0, rowsNeedingBranch: 0 });
      continue;
    }
    const items = await scanAllItems(doc, tName);
    const missing = items.filter((it) => needsBranchUpdate(key, it));
    tableCounts.push({
      tableKey: key,
      tableName: tName,
      totalRows: items.length,
      rowsNeedingBranch: missing.length,
    });
    if (!dryRun) {
      for (const item of missing) {
        const cid = String(item.clinicId ?? '').trim();
        const defBranch = defaultBranchIdForClinic(cid);
        await doc.send(
          new UpdateCommand({
            TableName: tName,
            Key: { id: String(item.id) },
            UpdateExpression: 'SET branchId = :b',
            ConditionExpression: 'attribute_not_exists(branchId) OR branchId = :empty',
            ExpressionAttributeValues: { ':b': defBranch, ':empty': '' },
          }),
        );
      }
    }
  }

  const clinicSharedCounts: Array<{ tableKey: string; totalRows: number }> = [];
  for (const key of CLINIC_SHARED_TABLE_KEYS) {
    const tName = tableMap[key];
    if (!tName) continue;
    const rows = await scanAllItems(doc, tName);
    clinicSharedCounts.push({ tableKey: key, totalRows: rows.length });
  }

  const after = dryRun ? before : await computeTotalsSnapshot(doc, tableMap);
  return {
    dryRun,
    defaultBranchesToCreate,
    existingDefaultBranches,
    staffNeedingBranches,
    platformAdminMovesNeeded,
    tableCounts,
    clinicSharedCounts,
    before,
    after,
  };
}
