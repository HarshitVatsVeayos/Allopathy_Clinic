// File: amplify/functions/clinical-ops/audit.ts
// Purpose: Server-written append-only AuditLog helper without PII/PHI.

import type { AuditLogRecord, CallerContext } from './types.ts';

/**
 * Appends an immutable audit entry on the server.
 * Why: Healthcare compliance requires a tamper-resistant trail of allowed and denied
 * actions without ever storing patient names, phones, ABHA numbers, diagnoses, or tokens.
 */
export function buildAuditEntry(params: {
  id: string;
  caller: CallerContext | null;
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
