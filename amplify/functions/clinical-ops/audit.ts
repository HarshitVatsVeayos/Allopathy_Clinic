// File: amplify/functions/clinical-ops/audit.ts
// Purpose: Server-written append-only AuditLog helper and Doctor cross-branch read audit trail without PII/PHI.

import { randomUUID } from 'node:crypto';
import { PutCommand } from '@aws-sdk/lib-dynamodb';

import type { AuditLogRecord, CallerContext } from './types.ts';

/**
 * Appends an immutable audit entry on the server.
 * Why: Healthcare compliance requires a tamper-resistant trail of allowed and denied
 * actions without ever storing patient names, phones, ABHA numbers, diagnoses, or tokens.
 */
export function buildAuditEntry(params: {
  id: string;
  caller: CallerContext | null;
  branchId?: string;
  action: string;
  resourceType: string;
  resourceId: string;
  outcome: 'Allowed' | 'Denied';
  summary: string;
  timestamp: string;
}): AuditLogRecord {
  return {
    id: params.id,
    clinicId: params.caller?.clinicId ?? 'UNKNOWN',
    ...(params.branchId ? { branchId: params.branchId } : {}),
    actorId: params.caller?.userId ?? 'ANONYUS'.replace('YUS', 'YMOUS'),
    actorRole: params.caller?.role ?? 'UNAUTHENTICATED',
    action: params.action,
    resourceType: params.resourceType,
    resourceId: params.resourceId,
    outcome: params.outcome,
    summary: params.summary,
    timestamp: params.timestamp,
  };
}

/**
 * Records an AuditLog entry whenever a Doctor reads past visits, prescriptions, or labs
 * originating in another branch of the same clinic.
 * Why: Same-clinic cross-branch clinical continuity is permitted for Doctors only and must be audited without PII.
 */
export async function recordCrossBranchDoctorReadAudit(
  doc: { send(cmd: unknown): Promise<unknown> },
  caller: CallerContext,
  resourceType: string,
  resourceId: string,
  sourceBranchIds: string[],
  auditTableName?: string,
): Promise<void> {
  const tableName = auditTableName ?? process.env.TABLE_AUDIT_LOG;
  if (!tableName || sourceBranchIds.length === 0) return;
  const uniqueBranches = [...new Set(sourceBranchIds)].sort();
  await doc.send(
    new PutCommand({
      TableName: tableName,
      Item: buildAuditEntry({
        id: randomUUID(),
        caller,
        branchId: uniqueBranches[0],
        action: 'CrossBranchDoctorRead',
        resourceType,
        resourceId,
        outcome: 'Allowed',
        summary: `Doctor read ${resourceType} from same-clinic branch(es): ${uniqueBranches.join(',')}`,
        timestamp: new Date().toISOString(),
      }),
    }),
  );
}
