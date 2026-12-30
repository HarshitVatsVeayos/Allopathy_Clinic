// File: amplify/functions/clinical-ops/purchase_validation.ts
// Purpose: Server-side validation and integer-paise math for Suppliers, Purchases, and Purchase Returns.

import { parseIsoDateOnly } from './pharmacy_validation.ts';
import { ValidationError } from './types.ts';

export interface ValidatedSupplierInput {
  supplierId?: string;
  name: string;
  contactPerson?: string;
  phone?: string;
  email?: string;
  gstin?: string;
  drugLicenseNo?: string;
  address?: string;
  isActive: boolean;
}

export interface ValidatedPurchaseLineInput {
  medicineId: string;
  medicineName: string;
  batchNumber: string;
  expiryDate: string;
  quantityPurchased: number;
  freeQuantity: number;
  purchasePricePaise: number;
  mrpPaise: number;
  lowStockThreshold: number;
  gstPct: number;
  lineTotalPaise: number;
}

export interface BatchProcurementGroup {
  key: string;
  medicineId: string;
  batchNumber: string;
  expiryDate: string;
  totalUnitsAdded: number;
  purchasePricePaise: number;
  mrpPaise: number;
  lowStockThreshold: number;
}

export interface ValidatedPurchaseEntryInput {
  supplierId: string;
  invoiceNumber: string;
  invoiceDate: string;
  notes?: string;
  lines: ValidatedPurchaseLineInput[];
  batchGroups: BatchProcurementGroup[];
  subtotalPaise: number;
  gstPaise: number;
  totalPaise: number;
}

export interface ValidatedReturnLineInput {
  stockBatchId: string;
  quantityReturned: number;
  unitCostPaise?: number;
  gstPct: number;
}

export interface ValidatedPurchaseReturnInput {
  supplierId: string;
  purchaseEntryId?: string;
  returnDate: string;
  reason: string;
  lines: ValidatedReturnLineInput[];
}

const GSTIN_RE = /^[0-9]{2}[0-9A-Z]{13}$/;

function optTrim(raw: unknown, maxLen: number, field: string): string | undefined {
  if (typeof raw !== 'string') return undefined;
  const s = raw.trim();
  if (!s) return undefined;
  if (s.length > maxLen) {
    throw new ValidationError(`${field} cannot exceed ${maxLen} characters.`);
  }
  return s;
}

function intInRange(raw: unknown, field: string, min: number, max: number): number {
  const n = Number(raw);
  if (!Number.isInteger(n) || n < min || n > max) {
    throw new ValidationError(`${field} must be an integer between ${min} and ${max}.`);
  }
  return n;
}

/** Validates supplier master creation/update payload. */
export function validateSupplierInput(
  payload: Record<string, unknown>,
): ValidatedSupplierInput {
  const supplierId = optTrim(payload.supplierId, 80, 'supplierId');
  const name = String(payload.name ?? '').trim();
  if (name.length < 2 || name.length > 120) {
    throw new ValidationError('Supplier name must be 2 to 120 characters.');
  }
  const rawGstin = optTrim(payload.gstin, 15, 'gstin')?.toUpperCase();
  // Why: Prevent malformed tax registration strings on supplier ledgers.
  if (rawGstin && !GSTIN_RE.test(rawGstin)) {
    throw new ValidationError('gstin must be a valid 15-character alphanumeric GSTIN.');
  }
  return {
    supplierId,
    name,
    contactPerson: optTrim(payload.contactPerson, 100, 'contactPerson'),
    phone: optTrim(payload.phone, 25, 'phone'),
    email: optTrim(payload.email, 120, 'email'),
    gstin: rawGstin,
    drugLicenseNo: optTrim(payload.drugLicenseNo, 60, 'drugLicenseNo'),
    address: optTrim(payload.address, 240, 'address'),
    isActive: payload.isActive === undefined ? true : Boolean(payload.isActive),
  };
}

/** Validates purchase entry lines, calculates integer paise totals, and groups batches cleanly. */
export function validatePurchaseEntryInput(
  payload: Record<string, unknown>,
  todayIst: string,
): ValidatedPurchaseEntryInput {
  const supplierId = String(payload.supplierId ?? '').trim();
  const invoiceNumber = String(payload.invoiceNumber ?? '').trim();
  if (!supplierId) throw new ValidationError('supplierId is required.');
  if (invoiceNumber.length < 1 || invoiceNumber.length > 60) {
    throw new ValidationError('invoiceNumber must be 1 to 60 characters.');
  }
  const invoiceDate = parseIsoDateOnly(payload.invoiceDate ?? todayIst, 'invoiceDate');
  const notes = optTrim(payload.notes, 240, 'notes');

  if (!Array.isArray(payload.items) || payload.items.length === 0) {
    throw new ValidationError('At least one purchase item line is required.');
  }
  if (payload.items.length > 25) {
    throw new ValidationError('Purchase entry cannot exceed 25 line items per invoice.');
  }

  const lines: ValidatedPurchaseLineInput[] = [];
  const groupMap = new Map<string, BatchProcurementGroup>();
  let subtotalPaise = 0;
  let gstPaise = 0;

  for (const rawItem of payload.items) {
    const item = (rawItem && typeof rawItem === 'object' ? rawItem : {}) as Record<string, unknown>;
    const medicineId = String(item.medicineId ?? '').trim();
    const batchNumber = String(item.batchNumber ?? '').trim();
    if (!medicineId) throw new ValidationError('Each purchase item requires medicineId.');
    if (batchNumber.length < 1 || batchNumber.length > 60) {
      throw new ValidationError('batchNumber must be 1 to 60 characters.');
    }
    const expiryDate = parseIsoDateOnly(item.expiryDate, 'expiryDate');
    // Why: Pharmacy cannot procure already-expired stock into inventory.
    if (expiryDate < todayIst) {
      throw new ValidationError(`Cannot purchase expired batch ${batchNumber} (${expiryDate}).`);
    }
    const quantityPurchased = intInRange(item.quantityPurchased, 'quantityPurchased', 1, 1000000);
    const freeQuantity = intInRange(item.freeQuantity ?? 0, 'freeQuantity', 0, 1000000);
    const purchasePricePaise = intInRange(item.purchasePricePaise ?? 0, 'purchasePricePaise', 0, 100000000);
    const mrpPaise = intInRange(item.mrpPaise, 'mrpPaise', 1, 100000000);
    // Why: Retail MRP must not be less than purchase cost per unit.
    if (mrpPaise < purchasePricePaise) {
      throw new ValidationError(`MRP (${mrpPaise}p) cannot be lower than purchase cost (${purchasePricePaise}p).`);
    }
    const lowStockThreshold = intInRange(item.lowStockThreshold ?? 10, 'lowStockThreshold', 0, 100000);
    const gstPct = intInRange(item.gstPct ?? 0, 'gstPct', 0, 100);

    const lineSub = quantityPurchased * purchasePricePaise;
    const lineGst = Math.round((lineSub * gstPct) / 100);
    const lineTotalPaise = lineSub + lineGst;
    subtotalPaise += lineSub;
    gstPaise += lineGst;

    const medicineName = String(item.medicineName ?? medicineId).trim() || medicineId;
    lines.push({
      medicineId,
      medicineName,
      batchNumber,
      expiryDate,
      quantityPurchased,
      freeQuantity,
      purchasePricePaise,
      mrpPaise,
      lowStockThreshold,
      gstPct,
      lineTotalPaise,
    });

    const key = `${medicineId}::${batchNumber.trim().toUpperCase()}`;
    const existingGroup = groupMap.get(key);
    const units = quantityPurchased + freeQuantity;
    if (existingGroup) {
      if (existingGroup.expiryDate !== expiryDate) {
        throw new ValidationError(`Duplicate batch ${batchNumber} in same purchase has conflicting expiry dates.`);
      }
      existingGroup.totalUnitsAdded += units;
      existingGroup.purchasePricePaise = purchasePricePaise;
      existingGroup.mrpPaise = mrpPaise;
      existingGroup.lowStockThreshold = lowStockThreshold;
    } else {
      groupMap.set(key, {
        key,
        medicineId,
        batchNumber,
        expiryDate,
        totalUnitsAdded: units,
        purchasePricePaise,
        mrpPaise,
        lowStockThreshold,
      });
    }
  }

  return {
    supplierId,
    invoiceNumber,
    invoiceDate,
    notes,
    lines,
    batchGroups: [...groupMap.values()],
    subtotalPaise,
    gstPaise,
    totalPaise: subtotalPaise + gstPaise,
  };
}

/** Validates purchase return lines and mandatory reason. */
export function validatePurchaseReturnInput(
  payload: Record<string, unknown>,
  todayIst: string,
): ValidatedPurchaseReturnInput {
  const supplierId = String(payload.supplierId ?? '').trim();
  const reason = String(payload.reason ?? '').trim();
  if (!supplierId) throw new ValidationError('supplierId is required.');
  if (reason.length < 3 || reason.length > 200) {
    throw new ValidationError('Return reason must be 3 to 200 characters.');
  }
  const purchaseEntryId = optTrim(payload.purchaseEntryId, 80, 'purchaseEntryId');
  const returnDate = parseIsoDateOnly(payload.returnDate ?? todayIst, 'returnDate');

  if (!Array.isArray(payload.items) || payload.items.length === 0) {
    throw new ValidationError('At least one return line is required.');
  }
  if (payload.items.length > 25) {
    throw new ValidationError('Purchase return cannot exceed 25 line items.');
  }

  const lines: ValidatedReturnLineInput[] = [];
  for (const rawItem of payload.items) {
    const item = (rawItem && typeof rawItem === 'object' ? rawItem : {}) as Record<string, unknown>;
    const stockBatchId = String(item.stockBatchId ?? '').trim();
    if (!stockBatchId) throw new ValidationError('Each return line requires stockBatchId.');
    const quantityReturned = intInRange(item.quantityReturned, 'quantityReturned', 1, 1000000);
    const unitCostPaise =
      item.unitCostPaise === undefined || item.unitCostPaise === null
        ? undefined
        : intInRange(item.unitCostPaise, 'unitCostPaise', 0, 100000000);
    const gstPct = intInRange(item.gstPct ?? 0, 'gstPct', 0, 100);
    lines.push({ stockBatchId, quantityReturned, unitCostPaise, gstPct });
  }

  return { supplierId, purchaseEntryId, returnDate, reason, lines };
}
