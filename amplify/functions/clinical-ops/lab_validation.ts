// File: amplify/functions/clinical-ops/lab_validation.ts
// Purpose: Server-side validation and reference-range abnormal flagging for lab orders and results.

import { randomUUID } from 'node:crypto';

import { type LabAbnormalFlag, ValidationError } from './types.ts';

export const MAX_LAB_REPORT_BYTES = 10 * 1024 * 1024;

export const ALLOWED_LAB_EXTENSIONS: Record<string, string> = {
  pdf: 'application/pdf',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  png: 'image/png',
};

const VALID_CATEGORIES = new Set(['Pathology', 'Radiology', 'Other']);
const VALID_PRIORITIES = new Set(['Routine', 'Urgent']);
export const VALID_LAB_ORDER_STATUSES = new Set([
  'Ordered',
  'SampleCollected',
  'Completed',
  'Cancelled',
]);

export interface ValidatedLabOrderInput {
  patientId: string;
  visitId: string;
  testName: string;
  category: 'Pathology' | 'Radiology' | 'Other';
  priority: 'Routine' | 'Urgent';
  notes?: string;
}

export interface ValidatedLabResultInput {
  labOrderId: string;
  valueText: string;
  valueNumeric?: number;
  unit?: string;
  referenceRange?: string;
  referenceLow?: number;
  referenceHigh?: number;
  abnormalFlag: LabAbnormalFlag;
  reportS3Key?: string;
  resultDate: string;
}

/** Validates Doctor lab order creation payload. */
export function validateLabOrderInput(
  payload: Record<string, unknown>,
): ValidatedLabOrderInput {
  const patientId = String(payload.patientId ?? '').trim();
  const visitId = String(payload.visitId ?? '').trim() || 'standalone';
  const testName = String(payload.testName ?? '').trim();
  const category = String(payload.category ?? 'Pathology').trim();
  const priority = String(payload.priority ?? 'Routine').trim();
  const rawNotes = typeof payload.notes === 'string' ? payload.notes.trim() : '';

  if (!patientId) throw new ValidationError('patientId is required.');
  if (!testName || testName.length > 160) {
    throw new ValidationError('testName must be 1 to 160 characters.');
  }
  if (!VALID_CATEGORIES.has(category)) {
    throw new ValidationError('Invalid lab category.');
  }
  if (!VALID_PRIORITIES.has(priority)) {
    throw new ValidationError('Invalid lab priority.');
  }
  if (rawNotes.length > 500) {
    throw new ValidationError('notes cannot exceed 500 characters.');
  }

  return {
    patientId,
    visitId,
    testName,
    category: category as ValidatedLabOrderInput['category'],
    priority: priority as ValidatedLabOrderInput['priority'],
    ...(rawNotes ? { notes: rawNotes } : {}),
  };
}

/**
 * Computes abnormal flag strictly against reference bounds entered with the result.
 * Why: Clinical safety forbids inventing reference ranges or assuming an unchecked value is Normal.
 */
export function computeLabAbnormalFlag(params: {
  valueNumeric?: number;
  referenceLow?: number;
  referenceHigh?: number;
  requestedFlag?: unknown;
}): LabAbnormalFlag {
  const { valueNumeric, referenceLow, referenceHigh, requestedFlag } = params;

  if (
    referenceLow !== undefined &&
    referenceHigh !== undefined &&
    referenceLow > referenceHigh
  ) {
    throw new ValidationError('referenceLow cannot exceed referenceHigh.');
  }

  if (requestedFlag === 'Critical') {
    return 'Critical';
  }

  if (
    valueNumeric === undefined ||
    (referenceLow === undefined && referenceHigh === undefined)
  ) {
    return 'NotSpecified';
  }

  if (referenceLow !== undefined && valueNumeric < referenceLow) {
    return 'Low';
  }
  if (referenceHigh !== undefined && valueNumeric > referenceHigh) {
    return 'High';
  }
  return 'Normal';
}

function parseOptionalFiniteNumber(raw: unknown, field: string): number | undefined {
  if (raw === undefined || raw === null || raw === '') return undefined;
  const num = Number(raw);
  if (!Number.isFinite(num)) {
    throw new ValidationError(`${field} must be a finite number.`);
  }
  return num;
}

/** Validates lab report S3 key scoping and allowed file extension. */
export function validateLabReportS3Key(clinicId: string, rawKey: unknown): string | undefined {
  if (rawKey === undefined || rawKey === null || rawKey === '') return undefined;
  const key = String(rawKey).trim();
  const prefix = `lab-reports/${clinicId}/`;
  // Why: Prevent cross-clinic key injection, directory traversal, and disallowed file extensions.
  if (!key.startsWith(prefix) || key.includes('..')) {
    throw new ValidationError('Invalid reportS3Key scope.');
  }
  const lower = key.toLowerCase();
  const okExt = ['.pdf', '.jpg', '.jpeg', '.png'].some((ext) => lower.endsWith(ext));
  if (!okExt) {
    throw new ValidationError('Report file must be PDF, JPEG, or PNG.');
  }
  return key;
}

/** Validates report upload request and generates a clinic-scoped S3 object key. */
export function validateLabUploadRequest(params: {
  clinicId: string;
  patientId: string;
  labOrderId: string;
  fileName: string;
  contentType: string;
  byteSize?: unknown;
}): { s3Key: string; contentType: string } {
  const { clinicId, patientId, labOrderId, fileName, contentType, byteSize } = params;
  const dot = fileName.lastIndexOf('.');
  const ext = dot >= 0 ? fileName.slice(dot + 1).toLowerCase().trim() : '';
  const expectedMime = ALLOWED_LAB_EXTENSIONS[ext];
  // Why: Accept only PDF, JPEG, and PNG uploads and enforce extension/MIME parity.
  if (!expectedMime) {
    throw new ValidationError('Only PDF, JPEG, or PNG lab reports are permitted.');
  }
  const normalizedMime = contentType.toLowerCase().trim();
  if (normalizedMime !== expectedMime) {
    throw new ValidationError(`Content-Type must match ${expectedMime}.`);
  }
  if (byteSize !== undefined && byteSize !== null) {
    const size = Number(byteSize);
    if (!Number.isFinite(size) || size <= 0 || size > MAX_LAB_REPORT_BYTES) {
      throw new ValidationError('File size must be between 1 byte and 10 MB.');
    }
  }
  return {
    s3Key: `lab-reports/${clinicId}/${patientId}/${labOrderId}/${randomUUID()}.${ext}`,
    contentType: expectedMime,
  };
}

/** Validates lab result entry and computes abnormalFlag against entered reference bounds. */
export function validateLabResultInput(
  clinicId: string,
  payload: Record<string, unknown>,
): ValidatedLabResultInput {
  const labOrderId = String(payload.labOrderId ?? '').trim();
  const valueText = String(payload.valueText ?? '').trim();
  const unit = typeof payload.unit === 'string' ? payload.unit.trim() : '';
  const referenceRange =
    typeof payload.referenceRange === 'string' ? payload.referenceRange.trim() : '';

  if (!labOrderId) throw new ValidationError('labOrderId is required.');
  if (!valueText || valueText.length > 500) {
    throw new ValidationError('valueText must be 1 to 500 characters.');
  }
  if (unit.length > 40) throw new ValidationError('unit cannot exceed 40 characters.');
  if (referenceRange.length > 120) {
    throw new ValidationError('referenceRange cannot exceed 120 characters.');
  }

  const valueNumeric = parseOptionalFiniteNumber(payload.valueNumeric, 'valueNumeric');
  const referenceLow = parseOptionalFiniteNumber(payload.referenceLow, 'referenceLow');
  const referenceHigh = parseOptionalFiniteNumber(payload.referenceHigh, 'referenceHigh');

  const abnormalFlag = computeLabAbnormalFlag({
    valueNumeric,
    referenceLow,
    referenceHigh,
    requestedFlag: payload.abnormalFlag,
  });

  const reportS3Key = validateLabReportS3Key(clinicId, payload.reportS3Key);
  const rawDate =
    typeof payload.resultDate === 'string' && payload.resultDate.trim()
      ? payload.resultDate.trim()
      : new Date().toISOString();
  if (Number.isNaN(Date.parse(rawDate))) {
    throw new ValidationError('resultDate must be a valid ISO datetime.');
  }

  return {
    labOrderId,
    valueText,
    ...(valueNumeric !== undefined ? { valueNumeric } : {}),
    ...(unit ? { unit } : {}),
    ...(referenceRange ? { referenceRange } : {}),
    ...(referenceLow !== undefined ? { referenceLow } : {}),
    ...(referenceHigh !== undefined ? { referenceHigh } : {}),
    abnormalFlag,
    ...(reportS3Key ? { reportS3Key } : {}),
    resultDate: rawDate,
  };
}
