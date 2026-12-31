// File: amplify/functions/clinical-ops/authz.ts
// Purpose: Server-side role permissions, PlatformAdmin vs ClinicAdmin isolation, strict clinicId guards, and DPDP masking.

import {
  type CallerContext,
  ForbiddenError,
  type PatientRecord,
  type Role,
} from './types.ts';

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
