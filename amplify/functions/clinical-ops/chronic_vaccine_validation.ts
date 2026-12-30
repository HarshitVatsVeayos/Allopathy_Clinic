// File: amplify/functions/clinical-ops/chronic_vaccine_validation.ts
// Purpose: Server-side validation and date math for Diabetes/BP follow-ups and clinic vaccine schedules.

import { parseIsoDateOnly } from './pharmacy_validation.ts';
import { ForbiddenError, type Role, ValidationError } from './types.ts';

export type ChronicProgram = 'Diabetes' | 'BP' | 'Both';
export type ChronicPlanStatus = 'Active' | 'Paused' | 'Completed';
export type VaccineScheduleStatus = 'Draft' | 'Approved' | 'Archived';

export interface ValidatedFollowUpInput {
  planId?: string;
  patientId: string;
  program: ChronicProgram;
  nextReviewDate: string;
  lastReviewedAt?: string;
  targetNote?: string;
  hasTargetNote: boolean;
  notes?: string;
  status: ChronicPlanStatus;
}

export interface ValidatedVaccineScheduleInput {
  scheduleId?: string;
  vaccineName: string;
  doseLabel: string;
  scheduleNote?: string;
  sortOrder: number;
}

export interface ValidatedPatientVaccinationInput {
  vaccinationId?: string;
  patientId: string;
  scheduleItemId?: string;
  dueDate: string;
  givenDate?: string;
  lotOrBatch?: string;
  notes?: string;
}

const PROGRAMS: readonly ChronicProgram[] = ['Diabetes', 'BP', 'Both'];
const PLAN_STATUSES: readonly ChronicPlanStatus[] = [
  'Active',
  'Paused',
  'Completed',
];

/**
 * Computes signed calendar day difference (`toIso - fromIso`) using UTC midnights.
 * Why: Dates are already normalized to IST YYYY-MM-DD so day differences are exact.
 */
export function diffIsoDays(fromIso: string, toIso: string): number {
  const [fy, fm, fd] = fromIso.split('-').map(Number);
  const [ty, tm, td] = toIso.split('-').map(Number);
  const fromMs = Date.UTC(fy, fm - 1, fd);
  const toMs = Date.UTC(ty, tm - 1, td);
  return Math.round((toMs - fromMs) / 86_400_000);
}

/**
 * Computes follow-up due/overdue timing solely against scheduled nextReviewDate.
 * Why: Never invent clinical target thresholds; overdue tracking compares dates only.
 */
export function computeFollowUpTiming(
  status: ChronicPlanStatus,
  nextReviewDate: string,
  todayIst: string,
): {
  isOverdue: boolean;
  daysOverdue: number;
  dueBucket: 'Overdue' | 'DueToday' | 'DueSoon' | 'Scheduled' | 'Inactive';
} {
  if (status !== 'Active') {
    return { isOverdue: false, daysOverdue: 0, dueBucket: 'Inactive' };
  }
  const daysUntilDue = diffIsoDays(todayIst, nextReviewDate);
  if (daysUntilDue < 0) {
    return {
      isOverdue: true,
      daysOverdue: Math.abs(daysUntilDue),
      dueBucket: 'Overdue',
    };
  }
  if (daysUntilDue === 0) {
    return { isOverdue: false, daysOverdue: 0, dueBucket: 'DueToday' };
  }
  if (daysUntilDue <= 7) {
    return { isOverdue: false, daysOverdue: 0, dueBucket: 'DueSoon' };
  }
  return { isOverdue: false, daysOverdue: 0, dueBucket: 'Scheduled' };
}

/**
 * Validates Diabetes/BP follow-up plan input and enforces Doctor-only clinical target notes.
 * Why: Nurses and Doctors can coordinate follow-up dates, while only a Doctor may set target notes.
 */
export function validateChronicFollowUpInput(
  raw: Record<string, unknown>,
  role: Role,
): ValidatedFollowUpInput {
  const patientId = String(raw.patientId ?? '').trim();
  if (!patientId) throw new ValidationError('patientId is required.');

  const program = String(raw.program ?? '').trim() as ChronicProgram;
  if (!PROGRAMS.includes(program)) {
    throw new ValidationError('program must be Diabetes, BP, or Both.');
  }

  const statusRaw = String(raw.status ?? 'Active').trim() as ChronicPlanStatus;
  if (!PLAN_STATUSES.includes(statusRaw)) {
    throw new ValidationError('status must be Active, Paused, or Completed.');
  }

  const nextReviewDate = parseIsoDateOnly(raw.nextReviewDate, 'nextReviewDate');
  const lastRaw = typeof raw.lastReviewedAt === 'string' ? raw.lastReviewedAt.trim() : '';
  const lastReviewedAt = lastRaw ? parseIsoDateOnly(lastRaw, 'lastReviewedAt') : undefined;

  const targetRaw = typeof raw.targetNote === 'string' ? raw.targetNote.trim() : undefined;
  const hasTargetNote = typeof raw.targetNote === 'string' && targetRaw !== undefined && targetRaw.length > 0;
  // Why: Only Doctor can create or edit individualized clinical target notes.
  if (role !== 'Doctor' && hasTargetNote) {
    throw new ForbiddenError('Only Doctor can set or edit clinical target notes.');
  }
  if (targetRaw && targetRaw.length > 200) {
    throw new ValidationError('targetNote must be 200 characters or fewer.');
  }

  const notes = typeof raw.notes === 'string' && raw.notes.trim() ? raw.notes.trim() : undefined;
  if (notes && notes.length > 400) {
    throw new ValidationError('notes must be 400 characters or fewer.');
  }

  const planId = typeof raw.planId === 'string' && raw.planId.trim() ? raw.planId.trim() : undefined;
  return {
    planId,
    patientId,
    program,
    nextReviewDate,
    lastReviewedAt,
    targetNote: role === 'Doctor' ? targetRaw : undefined,
    hasTargetNote,
    notes,
    status: statusRaw,
  };
}

/**
 * Validates clinic-editable vaccine schedule item fields (never pre-seeded).
 * Why: Every schedule item edit resets status to Draft for Doctor review and approval.
 */
export function validateClinicVaccineScheduleInput(
  raw: Record<string, unknown>,
): ValidatedVaccineScheduleInput {
  const vaccineName = String(raw.vaccineName ?? '').trim();
  const doseLabel = String(raw.doseLabel ?? '').trim();
  if (vaccineName.length < 2 || vaccineName.length > 100) {
    throw new ValidationError('vaccineName must be between 2 and 100 characters.');
  }
  if (doseLabel.length < 1 || doseLabel.length > 60) {
    throw new ValidationError('doseLabel must be between 1 and 60 characters.');
  }

  const scheduleNote =
    typeof raw.scheduleNote === 'string' && raw.scheduleNote.trim()
      ? raw.scheduleNote.trim()
      : undefined;
  if (scheduleNote && scheduleNote.length > 300) {
    throw new ValidationError('scheduleNote must be 300 characters or fewer.');
  }

  const sortNum = raw.sortOrder === undefined || raw.sortOrder === null ? 100 : Number(raw.sortOrder);
  if (!Number.isInteger(sortNum) || sortNum < 0 || sortNum > 1000) {
    throw new ValidationError('sortOrder must be an integer between 0 and 1000.');
  }

  const scheduleId =
    typeof raw.scheduleId === 'string' && raw.scheduleId.trim()
      ? raw.scheduleId.trim()
      : undefined;
  return {
    scheduleId,
    vaccineName,
    doseLabel,
    scheduleNote,
    sortOrder: sortNum,
  };
}

/**
 * Validates patient vaccination schedule assignment and given/due dates.
 * Why: Ensures due dates are valid and a future date is never recorded as already given.
 */
export function validatePatientVaccinationInput(
  raw: Record<string, unknown>,
  todayIst: string,
): ValidatedPatientVaccinationInput {
  const vaccinationId =
    typeof raw.vaccinationId === 'string' && raw.vaccinationId.trim()
      ? raw.vaccinationId.trim()
      : undefined;
  const patientId = String(raw.patientId ?? '').trim();
  if (!patientId) throw new ValidationError('patientId is required.');

  const scheduleItemId =
    typeof raw.scheduleItemId === 'string' && raw.scheduleItemId.trim()
      ? raw.scheduleItemId.trim()
      : undefined;
  if (!vaccinationId && !scheduleItemId) {
    throw new ValidationError('scheduleItemId is required for a new patient vaccination.');
  }

  const dueDate = parseIsoDateOnly(raw.dueDate, 'dueDate');
  const givenRaw = typeof raw.givenDate === 'string' ? raw.givenDate.trim() : '';
  let givenDate: string | undefined;
  if (givenRaw) {
    givenDate = parseIsoDateOnly(givenRaw, 'givenDate');
    if (givenDate > todayIst) {
      throw new ValidationError('givenDate cannot be in the future.');
    }
  }

  const lotOrBatch =
    typeof raw.lotOrBatch === 'string' && raw.lotOrBatch.trim()
      ? raw.lotOrBatch.trim()
      : undefined;
  if (lotOrBatch && lotOrBatch.length > 60) {
    throw new ValidationError('lotOrBatch must be 60 characters or fewer.');
  }

  const notes =
    typeof raw.notes === 'string' && raw.notes.trim() ? raw.notes.trim() : undefined;
  if (notes && notes.length > 300) {
    throw new ValidationError('notes must be 300 characters or fewer.');
  }

  return {
    vaccinationId,
    patientId,
    scheduleItemId,
    dueDate,
    givenDate,
    lotOrBatch,
    notes,
  };
}

/** Computes patient vaccination status from dueDate and optional givenDate vs today IST. */
export function computeVaccinationStatus(
  dueDate: string,
  givenDate: string | undefined,
  todayIst: string,
): { computedStatus: 'Given' | 'Overdue' | 'Due'; daysOverdue: number } {
  if (givenDate && givenDate.trim()) {
    return { computedStatus: 'Given', daysOverdue: 0 };
  }
  if (dueDate < todayIst) {
    return {
      computedStatus: 'Overdue',
      daysOverdue: diffIsoDays(dueDate, todayIst),
    };
  }
  return { computedStatus: 'Due', daysOverdue: 0 };
}
