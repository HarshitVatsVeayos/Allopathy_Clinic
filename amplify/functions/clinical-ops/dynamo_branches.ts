// File: amplify/functions/clinical-ops/dynamo_branches.ts
// Purpose: Server-enforced Branch CRUD and caller-scoped assigned-branch lookup operations.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
} from '@aws-sdk/lib-dynamodb';

import {
  callerAssignedBranches,
  defaultBranchIdForClinic,
  requireAdminClinicScope,
  requireRole,
} from './authz.ts';
import type { CareDocClient } from './dynamo_chronic.ts';
import {
  type BranchRecord,
  type CallerContext,
  ForbiddenError,
  ValidationError,
} from './types.ts';

const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(
  new DynamoDBClient({}),
);

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function parseJsonObject(raw: unknown): Record<string, unknown> {
  if (typeof raw === 'string') return JSON.parse(raw) as Record<string, unknown>;
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) {
    return raw as Record<string, unknown>;
  }
  return {};
}

/**
 * Verifies every branch ID in [branchIds] exists under [clinicId] and is active.
 * Why: Staff cannot be assigned to another clinic's branches or nonexistent branch IDs.
 */
export async function validateClinicBranchIds(
  doc: CareDocClient,
  clinicId: string,
  branchIds: string[],
): Promise<string[]> {
  const cleaned = [...new Set(branchIds.map((b) => b.trim()).filter(Boolean))];
  if (cleaned.length === 0) {
    throw new ValidationError('At least one assigned branch is required.');
  }
  const branchTable = process.env.TABLE_BRANCH;
  if (!branchTable) return cleaned;

  const res = await doc.send(
    new ScanCommand({
      TableName: branchTable,
      FilterExpression: 'clinicId = :c',
      ExpressionAttributeValues: { ':c': clinicId },
    }),
  );
  const clinicBranches = (res.Items ?? []) as unknown as BranchRecord[];
  const byId = new Map(clinicBranches.map((b) => [b.id, b]));
  for (const id of cleaned) {
    const b = byId.get(id);
    if (!b) {
      throw new ValidationError(
        `Branch "${id}" does not exist under clinic ${clinicId}.`,
      );
    }
    if (b.isActive === false) {
      throw new ValidationError(`Branch "${id}" is inactive.`);
    }
  }
  return cleaned;
}

/**
 * Handles Branch listing and Admin creation/editing with strict clinic/role boundaries.
 * Why: Staff only see their assigned active branches; Clinic Admin sees only own clinic's branches;
 * PlatformAdmin manages branches across clinics.
 */
export async function handleBranchOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
): Promise<unknown> {
  const now = new Date().toISOString();

  switch (field) {
    case 'listMyBranches': {
      requireRole(
        caller,
        ['PlatformAdmin', 'Admin', 'Doctor', 'Receptionist', 'Nurse', 'Pharmacist'],
        'list assigned branches',
      );
      if (caller.role === 'PlatformAdmin') {
        const filterClinic =
          typeof args.clinicId === 'string' && args.clinicId.trim()
            ? args.clinicId.trim()
            : null;
        const res = await doc.send(
          new ScanCommand(
            filterClinic
              ? {
                  TableName: tbl('TABLE_BRANCH'),
                  FilterExpression: 'clinicId = :c',
                  ExpressionAttributeValues: { ':c': filterClinic },
                }
              : { TableName: tbl('TABLE_BRANCH') },
          ),
        );
        return ((res.Items ?? []) as unknown as BranchRecord[]).sort((a, b) =>
          a.name.localeCompare(b.name),
        );
      }

      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_BRANCH'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      let branches = (res.Items ?? []) as unknown as BranchRecord[];
      if (branches.length === 0) {
        // Fallback summary when clinic branch table has not yet been seeded.
        branches = [
          {
            id: defaultBranchIdForClinic(caller.clinicId),
            clinicId: caller.clinicId,
            name: 'Main Branch',
            code: 'MAIN',
            isDefault: true,
            isActive: true,
          },
        ];
      }
      if (caller.role === 'Admin') {
        return branches.sort((a, b) => a.name.localeCompare(b.name));
      }
      // Why: Operational staff only see active branches explicitly assigned to them.
      const allowed = new Set(callerAssignedBranches(caller));
      return branches
        .filter((b) => b.isActive !== false && allowed.has(b.id))
        .sort((a, b) => a.name.localeCompare(b.name));
    }

    case 'listClinicBranches': {
      requireRole(caller, ['PlatformAdmin', 'Admin'], 'list clinic branches');
      const requestedClinic =
        typeof args.clinicId === 'string' && args.clinicId.trim()
          ? args.clinicId.trim()
          : '';
      if (caller.role === 'Admin') {
        if (requestedClinic && requestedClinic !== caller.clinicId) {
          throw new ForbiddenError('Cross-clinic access is forbidden.');
        }
        const res = await doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_BRANCH'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': caller.clinicId },
          }),
        );
        return ((res.Items ?? []) as unknown as BranchRecord[]).sort((a, b) =>
          a.name.localeCompare(b.name),
        );
      }
      const res = await doc.send(
        new ScanCommand(
          requestedClinic
            ? {
                TableName: tbl('TABLE_BRANCH'),
                FilterExpression: 'clinicId = :c',
                ExpressionAttributeValues: { ':c': requestedClinic },
              }
            : { TableName: tbl('TABLE_BRANCH') },
        ),
      );
      return ((res.Items ?? []) as unknown as BranchRecord[]).sort((a, b) =>
        a.name.localeCompare(b.name),
      );
    }

    case 'createOrUpdateBranch': {
      requireRole(caller, ['PlatformAdmin', 'Admin'], 'manage branches');
      const p = parseJsonObject(args.payloadJson);
      const clinicId =
        caller.role === 'Admin'
          ? String(p.clinicId ?? caller.clinicId).trim()
          : String(p.clinicId ?? '').trim();
      requireAdminClinicScope(caller, clinicId);

      const clinicRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_CLINIC'), Key: { id: clinicId } }),
      );
      if (!clinicRes.Item) {
        throw new ValidationError(`Clinic "${clinicId}" must exist before creating a branch.`);
      }

      const name = String(p.name ?? '').trim();
      const code = String(p.code ?? '').trim().toUpperCase();
      if (name.length < 2 || code.length < 2 || code.length > 16) {
        throw new ValidationError('Branch name (>= 2 chars) and code (2-16 chars) are required.');
      }

      const existingId = typeof p.id === 'string' && p.id.trim() ? p.id.trim() : '';
      let existing: BranchRecord | undefined;
      if (existingId) {
        const bRes = await doc.send(
          new GetCommand({ TableName: tbl('TABLE_BRANCH'), Key: { id: existingId } }),
        );
        existing = bRes.Item as BranchRecord | undefined;
        if (existing) requireAdminClinicScope(caller, existing.clinicId);
      }

      const item: BranchRecord = {
        id: existing?.id ?? (existingId || randomUUID()),
        clinicId,
        name,
        code,
        address: typeof p.address === 'string' && p.address.trim() ? p.address.trim() : null,
        phone: typeof p.phone === 'string' && p.phone.trim() ? p.phone.trim() : null,
        opdTimings:
          typeof p.opdTimings === 'string' && p.opdTimings.trim() ? p.opdTimings.trim() : null,
        isDefault: existing?.isDefault ?? Boolean(p.isDefault ?? false),
        isActive: typeof p.isActive === 'boolean' ? p.isActive : true,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_BRANCH'), Item: item }));
      return item;
    }

    default:
      throw new ForbiddenError(`Unsupported branch operation: ${String(field)}`);
  }
}
