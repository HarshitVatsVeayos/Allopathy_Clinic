// File: amplify/functions/clinical-ops/pharmacy_validation.ts
// Purpose: Server-side validation for stock batches, expiry/low-stock alerts, adjustments, and dispensing.

import {
  type PrescriptionRecord,
  type StockBatchRecord,
  ValidationError,
} from './types.ts';

export interface ValidatedStockBatchInput {
  medicineId: string;
  batchNumber: string;
  expiryDate: string;
  quantityOnHand: number;
  lowStockThreshold: number;
  mrpPaise: number;
  purchasePricePaise: number;
  supplierName?: string;
}

export interface ValidatedStockAdjustmentInput {
  stockBatchId: string;
  delta: number;
  reason: string;
}

export interface ValidatedMedicineInput {
  genericName: string;
  brandName: string;
  drugClass: string;
  form: string;
  strength: string;
  unit: string;
}

export interface DispenseLineRequest {
  medicineId: string;
  stockBatchId: string;
  quantityDispensed: number;
}

const ISO_DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

/** Parses and verifies an exact `YYYY-MM-DD` calendar date string. */
export function parseIsoDateOnly(raw: unknown, field: string): string {
  const s = String(raw ?? '').trim();
  if (!ISO_DATE_RE.test(s)) {
    throw new ValidationError(`${field} must use YYYY-MM-DD format.`);
  }
  const [y, m, d] = s.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  if (
    dt.getUTCFullYear() !== y ||
    dt.getUTCMonth() + 1 !== m ||
    dt.getUTCDate() !== d
  ) {
    throw new ValidationError(`${field} is not a valid calendar date.`);
  }
  return s;
}

function parseNonNegInt(raw: unknown, field: string): number {
  const num = Number(raw);
  if (!Number.isInteger(num) || num < 0) {
    throw new ValidationError(`${field} must be a non-negative integer.`);
  }
  return num;
}

/** Computes expiry, expiring-soon (<= 30 days IST), and low-stock flags for a batch. */
export function computeBatchAlerts(
  batch: StockBatchRecord,
  todayIst: string,
  soonDays = 30,
): { isExpired: boolean; isExpiringSoon: boolean; isLowStock: boolean } {
  const isExpired = batch.expiryDate < todayIst;
  let isExpiringSoon = false;
  if (!isExpired && ISO_DATE_RE.test(batch.expiryDate) && ISO_DATE_RE.test(todayIst)) {
    const expMs = Date.parse(`${batch.expiryDate}T00:00:00Z`);
    const todayMs = Date.parse(`${todayIst}T00:00:00Z`);
    const diffDays = Math.floor((expMs - todayMs) / (1000 * 60 * 60 * 24));
    isExpiringSoon = diffDays >= 0 && diffDays <= soonDays;
  }
  const threshold = Number(batch.lowStockThreshold ?? 10);
  const isLowStock = batch.quantityOnHand <= threshold;
  return { isExpired, isExpiringSoon, isLowStock };
}

/** Validates stock batch creation payload (integers only; paise pricing). */
export function validateStockBatchInput(
  payload: Record<string, unknown>,
): ValidatedStockBatchInput {
  const medicineId = String(payload.medicineId ?? '').trim();
  const batchNumber = String(payload.batchNumber ?? '').trim();
  if (!medicineId) throw new ValidationError('medicineId is required.');
  if (!batchNumber || batchNumber.length > 60) {
    throw new ValidationError('batchNumber must be 1 to 60 characters.');
  }
  const expiryDate = parseIsoDateOnly(payload.expiryDate, 'expiryDate');
  const quantityOnHand = parseNonNegInt(payload.quantityOnHand, 'quantityOnHand');
  const lowStockThreshold = parseNonNegInt(
    payload.lowStockThreshold ?? 10,
    'lowStockThreshold',
  );
  const mrpPaise = parseNonNegInt(payload.mrpPaise, 'mrpPaise');
  const purchasePricePaise = parseNonNegInt(
    payload.purchasePricePaise ?? 0,
    'purchasePricePaise',
  );
  const supplierName =
    typeof payload.supplierName === 'string' ? payload.supplierName.trim() : '';
  if (supplierName.length > 120) {
    throw new ValidationError('supplierName cannot exceed 120 characters.');
  }
  return {
    medicineId,
    batchNumber,
    expiryDate,
    quantityOnHand,
    lowStockThreshold,
    mrpPaise,
    purchasePricePaise,
    ...(supplierName ? { supplierName } : {}),
  };
}

/** Validates stock batch manual adjustment payload (`delta` != 0, reason mandatory). */
export function validateStockAdjustmentInput(
  payload: Record<string, unknown>,
): ValidatedStockAdjustmentInput {
  const stockBatchId = String(payload.stockBatchId ?? '').trim();
  const delta = Number(payload.delta);
  const reason = String(payload.reason ?? '').trim();
  if (!stockBatchId) throw new ValidationError('stockBatchId is required.');
  if (!Number.isInteger(delta) || delta === 0) {
    throw new ValidationError('delta must be a non-zero integer.');
  }
  if (reason.length < 3 || reason.length > 200) {
    throw new ValidationError('reason must be 3 to 200 characters.');
  }
  return { stockBatchId, delta, reason };
}

/** Validates clinic Medicine creation input. */
export function validateMedicineInput(
  payload: Record<string, unknown>,
): ValidatedMedicineInput {
  const genericName = String(payload.genericName ?? '').trim();
  const brandName = String(payload.brandName ?? '').trim();
  const drugClass = String(payload.drugClass ?? 'Other').trim();
  const form = String(payload.form ?? 'Tablet').trim();
  const strength = String(payload.strength ?? '').trim();
  const unit = String(payload.unit ?? 'Unit').trim();
  if (!genericName || !brandName || !strength) {
    throw new ValidationError('genericName, brandName, and strength are required.');
  }
  return { genericName, brandName, drugClass, form, strength, unit };
}

/**
 * Aggregates requested dispense lines per batch and per medicine and validates clinical safety.
 * Why: Prevents splitting one medicine across batches to exceed remaining Rx quantity, blocks expired
 * or wrong-medicine batches, and prevents negative stock or dispensing Superseded/Draft prescriptions.
 */
export function aggregateAndValidateDispense(params: {
  prescription: PrescriptionRecord;
  requests: readonly DispenseLineRequest[];
  batchesById: Map<string, StockBatchRecord>;
  todayIst: string;
}): {
  perBatchQty: Map<string, number>;
  perMedicineQty: Map<string, number>;
} {
  const { prescription, requests, batchesById, todayIst } = params;
  if (prescription.status !== 'Signed') {
    throw new ValidationError(
      `Cannot dispense prescription with status ${prescription.status}.`,
    );
  }
  if (!Array.isArray(requests) || requests.length === 0) {
    throw new ValidationError('At least one dispense line item is required.');
  }

  const perBatchQty = new Map<string, number>();
  const perMedicineQty = new Map<string, number>();

  for (const req of requests) {
    if (!Number.isInteger(req.quantityDispensed) || req.quantityDispensed <= 0) {
      throw new ValidationError('quantityDispensed must be a positive integer.');
    }
    const batch = batchesById.get(req.stockBatchId);
    if (!batch) throw new ValidationError('Stock batch not found.');
    // Why: Prevent dispensing a batch belonging to a different medicine than prescribed.
    if (batch.medicineId !== req.medicineId) {
      throw new ValidationError(
        `Batch ${batch.batchNumber} does not match prescribed medicine ${req.medicineId}.`,
      );
    }
    if (batch.expiryDate < todayIst) {
      throw new ValidationError(
        `Batch ${batch.batchNumber} is expired (${batch.expiryDate}).`,
      );
    }
    const nextBatchTotal = (perBatchQty.get(batch.id) ?? 0) + req.quantityDispensed;
    if (batch.quantityOnHand - nextBatchTotal < 0) {
      throw new ValidationError(
        `Insufficient stock in batch ${batch.batchNumber} (available: ${batch.quantityOnHand}).`,
      );
    }
    perBatchQty.set(batch.id, nextBatchTotal);
    perMedicineQty.set(
      req.medicineId,
      (perMedicineQty.get(req.medicineId) ?? 0) + req.quantityDispensed,
    );
  }

  for (const [medicineId, totalForMed] of perMedicineQty.entries()) {
    const rxItem = prescription.items.find((i) => i.medicineId === medicineId);
    if (!rxItem) {
      throw new ValidationError('Medicine is not part of this prescription.');
    }
    const remaining = rxItem.quantity - rxItem.dispensedQuantity;
    if (totalForMed > remaining) {
      throw new ValidationError(
        `Cannot dispense ${totalForMed} of ${rxItem.medicineName}; only ${remaining} remaining on prescription.`,
      );
    }
  }

  return { perBatchQty, perMedicineQty };
}
