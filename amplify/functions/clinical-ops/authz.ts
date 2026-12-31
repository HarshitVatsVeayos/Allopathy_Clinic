// File: amplify/functions/clinical-ops/authz.ts
// Purpose: Server-side role permissions, PlatformAdmin vs ClinicAdmin isolation, branch guards, and DPDP masking.

import {
  type CallerContext,
  ForbiddenError,
  type PatientRecord,
  type Role,
  ValidationError,
} from './types.ts';

/** Deterministic ID of the migrated default branch for a clinic. */
export function defaultBranchIdForClinic(clinicId: string): string {
  return `${clinicId}__default`;
}

/** Resolves a record's effective branchId (defaulting legacy un-migrated records cleanly when checked). */
export function effectiveBranchId(
  recordBranchId: unknown,
  clinicId: string,
): string {
  if (typeof recordBranchId === 'string' && recordBranchId.trim()) {
    return recordBranchId.trim();
  }
  return defaultBranchIdForClinic(clinicId);
}

/** Resolves caller's assigned branches cleanly (backward-safe default for unit test mocks without array). */
export function callerAssignedBranches(caller: CallerContext): string[] {
  if (Array.isArray(caller.assignedBranchIds)) {
    return caller.assignedBranchIds;
  }
  if (caller.clinicId && caller.clinicId !== 'VEAYOS') {
    return [caller.defaultBranchId || defaultBranchIdForClinic(caller.clinicId)];
  }
  return [];
}

/**
 * Ensures a caller is authenticated with a valid clinicId.
 * Why: Signed-out callers must never read or mutate any clinic resource.
 */
export function requireAuth(caller: CallerContext | null | undefined): CallerContext {
  if (!caller || !caller.userId || !caller.clinicId) {
    throw new ForbiddenError('Authentication with a valid clinicId is required.');
  }
  return caller;
}

/**
 * Ensures the caller holds one of the allowed roles.
 * Why: UI hiding is never sufficient; every role boundary is enforced on the server.
 */
export function requireRole(
  caller: CallerContext,
  allowedRoles: readonly Role[],
  actionLabel: string,
): void {
  if (!allowedRoles.includes(caller.role)) {
    throw new ForbiddenError(
      `Role ${caller.role} is not permitted to ${actionLabel}.`,
    );
  }
}

/**
 * Ensures caller is a global VEAYOS platform admin (`PlatformAdmin`).
 * Why: Clinic Admins must never view or administer other clinics or global AWS metadata.
 */
export function requirePlatformAdmin(
  caller: CallerContext,
  actionLabel: string,
): void {
  if (caller.role !== 'PlatformAdmin' || caller.clinicId !== 'VEAYOS') {
    throw new ForbiddenError(
      `PlatformAdmin access is required to ${actionLabel}.`,
    );
  }
}

/**
 * Enforces clinic ownership for platform/clinic administration operations.
 * Why: Doctors hold clinic-admin scope strictly for their own clinicId; PlatformAdmin manages all clinics.
 */
export function requireAdminClinicScope(
  caller: CallerContext,
  targetClinicId: string,
): void {
  if (caller.role === 'PlatformAdmin' && caller.clinicId === 'VEAYOS') return;
  if (caller.role === 'Doctor' && caller.clinicId !== 'VEAYOS') {
    if (!targetClinicId || targetClinicId !== caller.clinicId) {
      throw new ForbiddenError('Cross-clinic access is forbidden.');
    }
    return;
  }
  throw new ForbiddenError('PlatformAdmin or Clinic Doctor permission is required.');
}

/**
 * Verifies a target record belongs to the caller's Cognito clinicId.
 * Why: Prevents cross-tenant data access between clinics (e.g. Clinic A vs Clinic B).
 */
export function requireSameClinic(
  caller: CallerContext,
  recordClinicId: string,
): void {
  if (caller.clinicId !== recordClinicId) {
    throw new ForbiddenError('Cross-clinic access is forbidden.');
  }
}

/**
 * Verifies that a caller holds assignment to [recordBranchId] within their clinic.
 * Why: Staff see and act only on their assigned branches; cross-branch access is denied unless explicitly audited for Doctor reads.
 */
export function requireAllowedBranch(
  caller: CallerContext,
  recordBranchId: unknown,
): string {
  const targetBranch = effectiveBranchId(recordBranchId, caller.clinicId);
  const assigned = callerAssignedBranches(caller);
  if (!assigned.includes(targetBranch)) {
    throw new ForbiddenError('Cross-branch access is forbidden.');
  }
  return targetBranch;
}

/**
 * Resolves the target branchId for a write operation, rejecting unassigned or cross-branch inputs.
 * Why: Server always enforces branch authorization rather than trusting client-supplied branchId.
 */
export function resolveWriteBranchId(
  caller: CallerContext,
  rawBranchId?: unknown,
): string {
  const assigned = callerAssignedBranches(caller);
  if (assigned.length === 0) {
    throw new ForbiddenError('No active branch assigned to this staff account.');
  }
  const requested =
    typeof rawBranchId === 'string' && rawBranchId.trim()
      ? rawBranchId.trim()
      : '';
  if (requested) {
    if (!assigned.includes(requested)) {
      throw new ForbiddenError('Cross-branch access is forbidden.');
    }
    return requested;
  }
  if (caller.defaultBranchId && assigned.includes(caller.defaultBranchId)) {
    return caller.defaultBranchId;
  }
  if (assigned.length === 1) {
    return assigned[0];
  }
  throw new ValidationError(
    'branchId is required when staff is assigned to multiple branches.',
  );
}

/**
 * Resolves the branch filter set for read/list queries within caller's assigned branches.
 * Why: Prevents staff from querying or enumerating unassigned branches.
 */
export function resolveReadBranchIds(
  caller: CallerContext,
  rawBranchId?: unknown,
): string[] {
  const assigned = callerAssignedBranches(caller);
  if (assigned.length === 0) {
    throw new ForbiddenError('No active branch assigned to this staff account.');
  }
  const requested =
    typeof rawBranchId === 'string' && rawBranchId.trim()
      ? rawBranchId.trim()
      : '';
  if (requested) {
    if (!assigned.includes(requested)) {
      throw new ForbiddenError('Cross-branch access is forbidden.');
    }
    return [requested];
  }
  return assigned;
}

/**
 * Masks sensitive DPDP contact/ID fields for Pharmacist roles.
 * Why: Pharmacists need full name, age, and UHID to avoid wrong-patient errors,
 * while phone, address, and ABHA are masked to minimize PII exposure.
 */
export function maskPatientForRole(
  patient: PatientRecord,
  role: Role,
): PatientRecord {
  if (role !== 'Pharmacist') {
    return patient;
  }
  return {
    ...patient,
    phone: maskTail(patient.phone),
    address: patient.address ? '••••••' : undefined,
    abhaNumber: patient.abhaNumber ? maskTail(patient.abhaNumber) : undefined,
  };
}

function maskTail(value: string): string {
  const clean = value.trim();
  if (clean.length <= 4) return '••••';
  return `••••••${clean.slice(-4)}`;
}
