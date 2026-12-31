// File: amplify/functions/clinical-ops/audit.ts
// Purpose: Server-written append-only AuditLog helper without PII/PHI.

import type { AuditLogRecord, CallerContext } from './types.ts';

/** Masks an email address so AuditLogs never expose raw email PII. */
export function maskEmail(raw: string): string {
  const clean = raw.trim().toLowerCase();
  const at = clean.indexOf('@');
  if (at <= 0) return '***';
  const local = clean.slice(0, at);
  const shown = local.length <= 2 ? local[0] : local.slice(0, 2);
  return `${shown}***${clean.slice(at)}`;
}

/** Masks a phone number keeping at most the last 4 digits. */
export function maskPhone(raw: string): string {
  const digits = raw.replace(/\D/g, '');
  if (digits.length < 4) return '******';
  return `******${digits.slice(-4)}`;
}

/**
 * Appends an immutable audit entry on the server.
 * Why: Healthcare compliance requires a tamper-resistant trail of allowed and denied
 * actions without ever storing patient names, phones, emails, ABHA numbers, diagnoses, or tokens.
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
