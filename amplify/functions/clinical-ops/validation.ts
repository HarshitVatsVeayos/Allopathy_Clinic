// File: amplify/functions/clinical-ops/validation.ts
// Purpose: Server-side validation for allergies, IST queue dates, bills, and dispensing.

import {
  type AllergyRecord,
  type BillLineItem,
  type PrescriptionItem,
  type PrescriptionRecord,
  type StockBatchRecord,
  ValidationError,
} from './types.ts';

/**
 * Labelled TEST allergy-to-drugClass mapping used only for dev/test verification.
 * Why: Never invent clinical pharmacology databases; this explicit TEST map ensures
 * Penicillin allergy warns for Amoxicillin until a reviewed clinical DB is licensed.
 */
const TEST_ALLERGY_CLASS_MAP: Record<string, string[]> = {
  penicillin: ['penicillin', 'amoxicillin', 'ampicillin'],
  sulfa: ['sulfonamide', 'sulfamethoxazole', 'cotrimoxazole'],
};

/**
 * Formats an instant into `YYYY-MM-DD` in IST (`Asia/Kolkata`).
 * Why: OPD queue tokens reset at midnight IST, not UTC.
 */
export function formatIstDate(date: Date = new Date()): string {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Kolkata',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(date);
  const year = parts.find((p) => p.type === 'year')?.value ?? '1970';
  const month = parts.find((p) => p.type === 'month')?.value ?? '01';
  const day = parts.find((p) => p.type === 'day')?.value ?? '01';
  return `${year}-${month}-${day}`;
}

/**
 * Checks prescribed items against patient allergies by medicine name, generic, and drugClass.
 * Why: Prevents accidental prescribing of a known allergen unless the Doctor records a reason.
 */
export function findAllergyMatches(
  allergies: readonly AllergyRecord[],
  items: readonly PrescriptionItem[],
): string[] {
  const matches: string[] = [];
  for (const allergy of allergies) {
    const allergenKey = allergy.allergen.trim().toLowerCase();
    const mappedTerms = TEST_ALLERGY_CLASS_MAP[allergenKey] ?? [allergenKey];

    for (const item of items) {
      const medName = item.medicineName.trim().toLowerCase();
      const generic = item.genericName.trim().toLowerCase();
      const drugClass = item.drugClass.trim().toLowerCase();
      const hit =
        mappedTerms.includes(drugClass) ||
        mappedTerms.includes(generic) ||
        mappedTerms.includes(medName) ||
        drugClass === allergenKey ||
        generic.includes(allergenKey) ||
        medName.includes(allergenKey);

      if (hit) {
        matches.push(
          `Allergy "${allergy.allergen}" matches "${item.medicineName}" (${item.drugClass})`,
        );
      }
    }
  }
  return matches;
}

/**
 * Validates that a signed prescription with allergy matches includes an override reason.
 * Why: Enforces clinical safety on the server at the moment of signing.
 */
export function validatePrescriptionSigning(
  prescription: PrescriptionRecord,
  allergies: readonly AllergyRecord[],
  overrideReason?: string,
): void {
  if (prescription.status !== 'Draft') {
    throw new ValidationError('Only Draft prescriptions can be signed.');
  }
  const matches = findAllergyMatches(allergies, prescription.items);
  if (matches.length > 0 && (!overrideReason || !overrideReason.trim())) {
    throw new ValidationError(
      `Allergy warning requires override reason: ${matches.join('; ')}`,
    );
  }
}

/**
 * Calculates bill subtotal, GST, and total in integer paise on the server.
 * Why: Client-submitted totals or tax rates can be tampered with; integer paise avoids floating-point drift.
 */
export function calculateBillBreakdownPaise(
  items: readonly BillLineItem[],
  clinicGstRatePct = 0,
): { subtotalPaise: number; gstPaise: number; totalPaise: number } {
  if (!Number.isInteger(clinicGstRatePct) || clinicGstRatePct < 0 || clinicGstRatePct > 100) {
    throw new ValidationError('Clinic GST rate must be an integer between 0 and 100.');
  }
  let subtotalPaise = 0;
  let gstPaise = 0;
  for (const item of items) {
    if (!Number.isInteger(item.qty) || item.qty <= 0) {
      throw new ValidationError('Line item qty must be a positive integer.');
    }
    if (!Number.isInteger(item.unitPricePaise) || item.unitPricePaise < 0) {
      throw new ValidationError('unitPricePaise must be a non-negative integer.');
    }
    if (!Number.isInteger(item.discountPaise) || item.discountPaise < 0) {
      throw new ValidationError('discountPaise must be a non-negative integer.');
    }
    const lineSub = item.qty * item.unitPricePaise - item.discountPaise;
    if (lineSub < 0) {
      throw new ValidationError('Line item discount cannot exceed subtotal.');
    }
    // Why: Server enforces authoritative GST rate from Clinic settings.
    const rate = clinicGstRatePct;
    const lineGst = Math.round((lineSub * rate) / 100);
    subtotalPaise += lineSub;
    gstPaise += lineGst;
  }
  return { subtotalPaise, gstPaise, totalPaise: subtotalPaise + gstPaise };
}

/**
 * Calculates bill totals in integer paise on the server.
 * Why: Client-submitted totals can be tampered with; integer paise avoids floating-point drift.
 */
export function calculateBillTotalPaise(items: readonly BillLineItem[]): number {
  let total = 0;
  for (const item of items) {
    if (!Number.isInteger(item.qty) || item.qty <= 0) {
      throw new ValidationError('Line item qty must be a positive integer.');
    }
    if (!Number.isInteger(item.unitPricePaise) || item.unitPricePaise < 0) {
      throw new ValidationError('unitPricePaise must be a non-negative integer.');
    }
    if (!Number.isInteger(item.discountPaise) || item.discountPaise < 0) {
      throw new ValidationError('discountPaise must be a non-negative integer.');
    }
    const subtotal = item.qty * item.unitPricePaise - item.discountPaise;
    if (subtotal < 0) {
      throw new ValidationError('Line item discount cannot exceed subtotal.');
    }
    const gst = Math.round((subtotal * item.gstPct) / 100);
    total += subtotal + gst;
  }
  return total;
}

/**
 * Validates a pharmacy dispense line against prescription and batch rules.
 * Why: Prevents dispensing superseded prescriptions, expired batches, negative stock,
 * or quantities exceeding the remaining prescribed amount.
 */
export function validateDispenseRequest(params: {
  prescription: PrescriptionRecord;
  medicineId: string;
  batch: StockBatchRecord;
  quantityToDispense: number;
  todayIst: string;
}): void {
  const { prescription, medicineId, batch, quantityToDispense, todayIst } =
    params;

  if (prescription.status !== 'Signed') {
    throw new ValidationError(
      `Cannot dispense prescription with status ${prescription.status}.`,
    );
  }
  if (!Number.isInteger(quantityToDispense) || quantityToDispense <= 0) {
    throw new ValidationError('quantityToDispense must be a positive integer.');
  }
  if (batch.expiryDate < todayIst) {
    throw new ValidationError(
      `Batch ${batch.batchNumber} is expired (${batch.expiryDate}).`,
    );
  }
  if (batch.quantityOnHand - quantityToDispense < 0) {
    throw new ValidationError(
      `Insufficient stock in batch ${batch.batchNumber}.`,
    );
  }
  const rxItem = prescription.items.find((i) => i.medicineId === medicineId);
  if (!rxItem) {
    throw new ValidationError('Medicine is not part of this prescription.');
  }
  const remaining = rxItem.quantity - rxItem.dispensedQuantity;
  if (quantityToDispense > remaining) {
    throw new ValidationError(
      `Cannot dispense ${quantityToDispense}; only ${remaining} remaining on prescription.`,
    );
  }
}

/** Normalizes UHID text for case-insensitive uniqueness comparisons inside a clinic. */
export function normalizeUhid(uhid: unknown): string {
  return String(uhid ?? '').trim().toUpperCase();
}

/** Validates required patient onboarding fields, unique UHID, and DPDP consent capture. */
export function validatePatientOnboarding(
  payload: Record<string, unknown>,
  existingUhids: string[],
  ignoreSameUhid = false,
): { uhid: string; name: string; phone: string } {
  const uhid = String(payload.uhid ?? '').trim();
  const name = String(payload.name ?? '').trim();
  const phone = String(payload.phone ?? '').trim();
  if (!uhid || !name || !phone) {
    throw new ValidationError('UHID, name, and phone are required.');
  }
  const hasConsent =
    payload.consentAccepted === true ||
    (typeof payload.dpdpConsentAt === 'string' && payload.dpdpConsentAt.trim().length > 0);
  // Why: DPDP Act compliance requires documented patient consent before creating patient records.
  if (!hasConsent) {
    throw new ValidationError('DPDP patient consent confirmation is required.');
  }
  const norm = normalizeUhid(uhid);
  const existingNorms = existingUhids.map((u) => normalizeUhid(u));
  if (!ignoreSameUhid && existingNorms.includes(norm)) {
    throw new ValidationError('UHID already exists in this clinic.');
  }
  return { uhid, name, phone };
}
