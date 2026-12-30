// File: amplify/functions/clinical-ops/lab_partner_matcher.ts
// Purpose: Pure clinic/branch-scoped order & patient matching logic and record builders for partner lab imports.

import type { NormalizedPartnerResult } from './lab_partner_adapters.ts';
import type {
  LabImportMatchStatus,
  LabImportRowRecord,
  LabOrderRecord,
  LabResultRecord,
  PatientRecord,
} from './types.ts';

export interface MatchDecision {
  status: 'Matched' | 'Unmatched' | 'Ambiguous';
  reason: string;
  order?: LabOrderRecord;
  patient?: PatientRecord;
}

/**
 * Matches one parsed partner lab row against open branch orders without cross-patient guessing.
 * Why: Never match by patientName alone, never cross clinic/branch bounds, and hold duplicates or ambiguity.
 */
export function evaluatePartnerRowMatch(params: {
  row: NormalizedPartnerResult;
  ordersById: Map<string, LabOrderRecord>;
  branchOrders: LabOrderRecord[];
  patientsById: Map<string, PatientRecord>;
  patientsByUhid: Map<string, PatientRecord[]>;
  seenExternalIds: Set<string>;
  consumedOrderIds: Set<string>;
}): MatchDecision {
  const {
    row,
    ordersById,
    branchOrders,
    patientsById,
    patientsByUhid,
    seenExternalIds,
    consumedOrderIds,
  } = params;

  if (row.explicitExternalId && seenExternalIds.has(row.externalResultId)) {
    return {
      status: 'Unmatched',
      reason: `Duplicate externalResultId "${row.externalResultId}" already recorded in this branch.`,
    };
  }

  // Case 1: Partner row specifies an explicit VEAYOS LabOrder ID.
  if (row.labOrderId) {
    const order = ordersById.get(row.labOrderId);
    if (!order) {
      return {
        status: 'Unmatched',
        reason: 'Requested labOrderId does not exist in this clinic/branch.',
      };
    }
    if (
      order.status === 'Cancelled' ||
      order.status === 'Completed' ||
      consumedOrderIds.has(order.id)
    ) {
      return {
        status: 'Unmatched',
        reason: `Order "${order.testName}" is ${order.status} or already fulfilled; held for review.`,
      };
    }
    const patient = patientsById.get(order.patientId);
    if (
      row.uhid &&
      patient &&
      patient.uhid.trim().toUpperCase() !== row.uhid.trim().toUpperCase()
    ) {
      // Why: Hold instead of linking when barcode orderId and UHID disagree on patient identity.
      return {
        status: 'Unmatched',
        reason:
          'UHID in partner row does not match the patient on the referenced LabOrder.',
      };
    }
    return { status: 'Matched', reason: 'Matched by labOrderId.', order, patient };
  }

  // Case 2: No labOrderId; match strictly by exact clinic UHID + single open order for testName.
  if (!row.uhid) {
    return {
      status: 'Unmatched',
      reason: 'Missing labOrderId and UHID; automatic name-only matching is disabled.',
    };
  }
  const matchedPatients = patientsByUhid.get(row.uhid.trim().toUpperCase()) ?? [];
  if (matchedPatients.length === 0) {
    return { status: 'Unmatched', reason: `No patient found with UHID "${row.uhid}".` };
  }
  if (matchedPatients.length > 1) {
    return {
      status: 'Ambiguous',
      reason: `Multiple clinic patients share UHID "${row.uhid}".`,
    };
  }

  const patient = matchedPatients[0];
  const targetTest = row.testName.trim().toLowerCase();
  const candidates = branchOrders.filter(
    (o) =>
      o.patientId === patient.id &&
      !consumedOrderIds.has(o.id) &&
      (o.status === 'Ordered' || o.status === 'SampleCollected') &&
      o.testName.trim().toLowerCase() === targetTest,
  );
  if (candidates.length === 0) {
    return {
      status: 'Unmatched',
      reason: `No open "${row.testName}" order in this branch for UHID ${patient.uhid}.`,
      patient,
    };
  }
  if (candidates.length > 1) {
    return {
      status: 'Ambiguous',
      reason: `Found ${candidates.length} open "${row.testName}" orders for ${patient.uhid}; manual selection required.`,
      patient,
    };
  }
  return {
    status: 'Matched',
    reason: 'Matched by clinic UHID + open branch order.',
    order: candidates[0],
    patient,
  };
}

/** Builds a persisted [LabImportRowRecord] from a parsed partner result and match decision. */
export function buildLabImportRecord(params: {
  id: string;
  clinicId: string;
  branchId: string;
  partnerCode: string;
  importFormat: string;
  row: NormalizedPartnerResult;
  matchStatus: LabImportMatchStatus;
  matchReason: string;
  matchedOrderId?: string;
  matchedPatientId?: string;
  labResultId?: string;
  userId: string;
  now: string;
}): LabImportRowRecord {
  const { row } = params;
  return {
    id: params.id,
    clinicId: params.clinicId,
    branchId: params.branchId,
    partnerCode: params.partnerCode,
    importFormat: params.importFormat,
    externalResultId: row.externalResultId,
    ...(row.uhid ? { patientUhidHint: row.uhid } : {}),
    ...(row.patientName ? { patientNameHint: row.patientName } : {}),
    ...(row.labOrderId ? { requestedOrderId: row.labOrderId } : {}),
    testName: row.testName,
    valueText: row.valueText,
    ...(row.valueNumeric !== undefined ? { valueNumeric: row.valueNumeric } : {}),
    ...(row.unit ? { unit: row.unit } : {}),
    ...(row.referenceRange ? { referenceRange: row.referenceRange } : {}),
    ...(row.referenceLow !== undefined ? { referenceLow: row.referenceLow } : {}),
    ...(row.referenceHigh !== undefined ? { referenceHigh: row.referenceHigh } : {}),
    abnormalFlag: row.abnormalFlag,
    resultDate: row.resultDate,
    matchStatus: params.matchStatus,
    matchReason: params.matchReason,
    ...(params.matchedOrderId ? { matchedOrderId: params.matchedOrderId } : {}),
    ...(params.matchedPatientId ? { matchedPatientId: params.matchedPatientId } : {}),
    ...(params.labResultId ? { labResultId: params.labResultId } : {}),
    importedById: params.userId,
    createdAt: params.now,
    updatedAt: params.now,
  };
}

/** Builds a [LabResultRecord] linked to [order] from a matched partner row without inventing ranges. */
export function buildMatchedLabResult(params: {
  id: string;
  clinicId: string;
  branchId: string;
  order: LabOrderRecord;
  row: NormalizedPartnerResult;
  userId: string;
  now: string;
}): LabResultRecord {
  const { row, order } = params;
  return {
    id: params.id,
    clinicId: params.clinicId,
    branchId: params.branchId,
    labOrderId: order.id,
    patientId: order.patientId,
    testName: order.testName,
    valueText: row.valueText,
    ...(row.valueNumeric !== undefined ? { valueNumeric: row.valueNumeric } : {}),
    ...(row.unit ? { unit: row.unit } : {}),
    ...(row.referenceRange ? { referenceRange: row.referenceRange } : {}),
    ...(row.referenceLow !== undefined ? { referenceLow: row.referenceLow } : {}),
    ...(row.referenceHigh !== undefined ? { referenceHigh: row.referenceHigh } : {}),
    abnormalFlag: row.abnormalFlag,
    resultDate: row.resultDate,
    uploadedById: params.userId,
    createdAt: params.now,
    updatedAt: params.now,
  };
}
