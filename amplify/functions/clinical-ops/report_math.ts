// File: amplify/functions/clinical-ops/report_math.ts
// Purpose: Pure IST date/branch aggregation for visits, revenue, dues, and Doctor-only common diagnoses without PII.

import { defaultBranchIdForClinic, effectiveBranchId } from './authz.ts';
import { formatIstDate } from './validation.ts';

/** Converts an ISO timestamp or YYYY-MM-DD string into an IST YYYY-MM-DD key. */
export function toIstDateKey(value: unknown): string | null {
  if (typeof value !== 'string' || !value.trim()) return null;
  const trimmed = value.trim();
  if (/^\d{4}-\d{2}-\d{2}$/.test(trimmed)) return trimmed;
  const parsed = new Date(trimmed);
  if (Number.isNaN(parsed.getTime())) return null;
  return formatIstDate(parsed);
}

/**
 * Computes zero-PII clinic, branch, and IST-date analytics metrics.
 * Why: Never emit patientId, name, uhid, phone, abhaNumber, or visitId; commonDiagnoses is Doctor-only.
 */
export function aggregateClinicReports(params: {
  clinics: Array<Record<string, unknown>>;
  branches?: Array<Record<string, unknown>>;
  visits: Array<Record<string, unknown>>;
  queueEntries: Array<Record<string, unknown>>;
  bills: Array<Record<string, unknown>>;
  payments: Array<Record<string, unknown>>;
  diagnoses?: Array<Record<string, unknown>>;
  includeCommonDiagnoses?: boolean;
  filterClinicId?: string | null;
  allowedBranchIds?: string[] | null;
  filterBranchId?: string | null;
  fromDate?: string | null;
  toDate?: string | null;
}): Record<string, unknown> {
  const {
    clinics,
    branches = [],
    visits,
    queueEntries,
    bills,
    payments,
    diagnoses = [],
    includeCommonDiagnoses = false,
    filterClinicId,
    allowedBranchIds,
    filterBranchId,
    fromDate,
    toDate,
  } = params;

  const allowedSet = allowedBranchIds ? new Set(allowedBranchIds) : null;
  const inRange = (dateVal: unknown): boolean => {
    const key = toIstDateKey(dateVal);
    if (!key) return !fromDate && !toDate;
    if (fromDate && key < fromDate) return false;
    if (toDate && key > toDate) return false;
    return true;
  };
  const matchScope = (row: Record<string, unknown>): boolean => {
    const cid = String(row.clinicId ?? '').trim();
    if (filterClinicId && cid !== filterClinicId) return false;
    const bid = effectiveBranchId(row.branchId, cid || 'unknown');
    if (filterBranchId && bid !== filterBranchId) return false;
    if (allowedSet && !allowedSet.has(bid)) return false;
    return true;
  };

  const clinicMap = new Map<
    string,
    {
      clinicId: string;
      clinicName: string;
      visitsTotal: number;
      visitsSigned: number;
      queueTotal: number;
      billsCount: number;
      billedPaise: number;
      collectedPaise: number;
      refundedPaise: number;
      duePaise: number;
    }
  >();
  for (const c of clinics) {
    const cid = String(c.clinicId ?? '').trim();
    if (!cid || (filterClinicId && cid !== filterClinicId)) continue;
    clinicMap.set(cid, {
      clinicId: cid,
      clinicName: String(c.name ?? cid),
      visitsTotal: 0,
      visitsSigned: 0,
      queueTotal: 0,
      billsCount: 0,
      billedPaise: 0,
      collectedPaise: 0,
      refundedPaise: 0,
      duePaise: 0,
    });
  }
  const ensureClinic = (cid: string) => {
    let b = clinicMap.get(cid);
    if (!b) {
      b = {
        clinicId: cid,
        clinicName: cid,
        visitsTotal: 0,
        visitsSigned: 0,
        queueTotal: 0,
        billsCount: 0,
        billedPaise: 0,
        collectedPaise: 0,
        refundedPaise: 0,
        duePaise: 0,
      };
      clinicMap.set(cid, b);
    }
    return b;
  };

  const branchNameMap = new Map<string, string>();
  const branchMap = new Map<
    string,
    {
      clinicId: string;
      branchId: string;
      branchName: string;
      visitsTotal: number;
      visitsSigned: number;
      queueTotal: number;
      billsCount: number;
      billedPaise: number;
      collectedPaise: number;
      refundedPaise: number;
      duePaise: number;
    }
  >();
  for (const br of branches) {
    const bid = String(br.id ?? '').trim();
    const cid = String(br.clinicId ?? '').trim();
    if (!bid || !cid) continue;
    branchNameMap.set(bid, String(br.name ?? bid));
    if (filterClinicId && cid !== filterClinicId) continue;
    if (filterBranchId && bid !== filterBranchId) continue;
    if (allowedSet && !allowedSet.has(bid)) continue;
    branchMap.set(bid, {
      clinicId: cid,
      branchId: bid,
      branchName: String(br.name ?? bid),
      visitsTotal: 0,
      visitsSigned: 0,
      queueTotal: 0,
      billsCount: 0,
      billedPaise: 0,
      collectedPaise: 0,
      refundedPaise: 0,
      duePaise: 0,
    });
  }
  const ensureBranch = (cid: string, rawBranchId: unknown) => {
    const bid = effectiveBranchId(rawBranchId, cid || 'unknown');
    let b = branchMap.get(bid);
    if (!b) {
      b = {
        clinicId: cid,
        branchId: bid,
        branchName:
          branchNameMap.get(bid) ??
          (bid === defaultBranchIdForClinic(cid) ? 'Main Branch' : bid),
        visitsTotal: 0,
        visitsSigned: 0,
        queueTotal: 0,
        billsCount: 0,
        billedPaise: 0,
        collectedPaise: 0,
        refundedPaise: 0,
        duePaise: 0,
      };
      branchMap.set(bid, b);
    }
    return b;
  };

  const dateMap = new Map<
    string,
    {
      date: string;
      visitsTotal: number;
      visitsSigned: number;
      billedPaise: number;
      collectedPaise: number;
      duePaise: number;
    }
  >();
  const ensureDate = (dateKey: string | null) => {
    const k = dateKey ?? 'unknown';
    let row = dateMap.get(k);
    if (!row) {
      row = {
        date: k,
        visitsTotal: 0,
        visitsSigned: 0,
        billedPaise: 0,
        collectedPaise: 0,
        duePaise: 0,
      };
      dateMap.set(k, row);
    }
    return row;
  };

  let visitsTotal = 0;
  let visitsSigned = 0;
  let visitsDraft = 0;
  let visitsSuperseded = 0;
  const activeVisitMeta = new Map<string, { clinicId: string; branchId: string; dateKey: string }>();
  for (const v of visits) {
    const dateSrc = v.signedAt ?? v.createdAt;
    if (!matchScope(v) || !inRange(dateSrc)) continue;
    const cid = String(v.clinicId ?? 'unknown');
    const bid = effectiveBranchId(v.branchId, cid);
    visitsTotal += 1;
    const cBucket = ensureClinic(cid);
    const bBucket = ensureBranch(cid, v.branchId);
    const dBucket = ensureDate(toIstDateKey(dateSrc));
    cBucket.visitsTotal += 1;
    bBucket.visitsTotal += 1;
    dBucket.visitsTotal += 1;
    if (v.status === 'Signed') {
      visitsSigned += 1;
      cBucket.visitsSigned += 1;
      bBucket.visitsSigned += 1;
      dBucket.visitsSigned += 1;
    } else if (v.status === 'Superseded') {
      visitsSuperseded += 1;
    } else {
      visitsDraft += 1;
    }
    if (v.status !== 'Superseded' && typeof v.id === 'string') {
      activeVisitMeta.set(v.id, {
        clinicId: cid,
        branchId: bid,
        dateKey: toIstDateKey(dateSrc) ?? 'unknown',
      });
    }
  }

  let queueTotal = 0;
  let queueWaiting = 0;
  let queueInConsult = 0;
  let queueDone = 0;
  let queueNoShow = 0;
  for (const q of queueEntries) {
    if (!matchScope(q) || !inRange(q.queueDate ?? q.createdAt)) continue;
    const cid = String(q.clinicId ?? 'unknown');
    queueTotal += 1;
    ensureClinic(cid).queueTotal += 1;
    ensureBranch(cid, q.branchId).queueTotal += 1;
    if (q.status === 'Waiting') queueWaiting += 1;
    else if (q.status === 'InConsult') queueInConsult += 1;
    else if (q.status === 'Done') queueDone += 1;
    else if (q.status === 'NoShow') queueNoShow += 1;
  }

  let billsCount = 0;
  let billedPaise = 0;
  let gstPaise = 0;
  let collectedPaise = 0;
  let refundedPaise = 0;
  let duePaise = 0;
  for (const bill of bills) {
    if (!matchScope(bill) || !inRange(bill.createdAt)) continue;
    const cid = String(bill.clinicId ?? 'unknown');
    billsCount += 1;
    const total = Math.trunc(Number(bill.totalPaise ?? 0));
    const gst = Math.trunc(Number(bill.gstPaise ?? 0));
    const paid = Math.trunc(Number(bill.paidPaise ?? 0));
    const refunded = Math.trunc(Number(bill.refundedPaise ?? 0));
    const due = Math.trunc(Number(bill.duePaise ?? 0));
    billedPaise += total;
    gstPaise += gst;
    collectedPaise += paid;
    refundedPaise += refunded;
    duePaise += due;
    const cBucket = ensureClinic(cid);
    const bBucket = ensureBranch(cid, bill.branchId);
    const dBucket = ensureDate(toIstDateKey(bill.createdAt));
    cBucket.billsCount += 1;
    cBucket.billedPaise += total;
    cBucket.collectedPaise += paid;
    cBucket.refundedPaise += refunded;
    cBucket.duePaise += due;
    bBucket.billsCount += 1;
    bBucket.billedPaise += total;
    bBucket.collectedPaise += paid;
    bBucket.refundedPaise += refunded;
    bBucket.duePaise += due;
    dBucket.billedPaise += total;
    dBucket.collectedPaise += paid;
    dBucket.duePaise += due;
  }

  let cashCollectedPaise = 0;
  let upiCollectedPaise = 0;
  for (const pay of payments) {
    if (
      !matchScope(pay) ||
      !inRange(pay.recordedAt ?? pay.paidAt ?? pay.createdAt) ||
      pay.type === 'Refund' ||
      pay.isRefund === true
    ) {
      continue;
    }
    const amt = Math.trunc(Number(pay.amountPaise ?? 0));
    if (pay.mode === 'UPI') upiCollectedPaise += amt;
    else cashCollectedPaise += amt;
  }

  const commonDiagnoses: Array<Record<string, unknown>> = [];
  if (includeCommonDiagnoses) {
    const diagCounts = new Map<
      string,
      { branchId: string; branchName: string; icd10Code: string | null; description: string; count: number }
    >();
    for (const d of diagnoses) {
      const visitMeta =
        typeof d.visitId === 'string' ? activeVisitMeta.get(d.visitId) : undefined;
      if (!visitMeta) continue;
      const desc = String(d.description ?? '').trim();
      if (!desc) continue;
      const icd =
        typeof d.icd10Code === 'string' && d.icd10Code.trim()
          ? d.icd10Code.trim().toUpperCase()
          : null;
      const key = `${visitMeta.branchId}::${icd ?? ''}::${desc.toLowerCase()}`;
      const existing = diagCounts.get(key);
      if (existing) {
        existing.count += 1;
      } else {
        diagCounts.set(key, {
          branchId: visitMeta.branchId,
          branchName:
            branchNameMap.get(visitMeta.branchId) ??
            (visitMeta.branchId === defaultBranchIdForClinic(visitMeta.clinicId)
              ? 'Main Branch'
              : visitMeta.branchId),
          icd10Code: icd,
          description: desc,
          count: 1,
        });
      }
    }
    commonDiagnoses.push(
      ...[...diagCounts.values()]
        .sort((a, b) => b.count - a.count || a.description.localeCompare(b.description))
        .slice(0, 20),
    );
  }

  return {
    clinicCount: clinicMap.size,
    visitsTotal,
    visitsSigned,
    visitsDraft,
    visitsSuperseded,
    queueTotal,
    queueWaiting,
    queueInConsult,
    queueDone,
    queueNoShow,
    billsCount,
    billedPaise,
    gstPaise,
    // Why: collectedPaise is gross receipts before refunds; netCollectedPaise is collectedPaise - refundedPaise.
    collectedPaise,
    refundedPaise,
    netCollectedPaise: collectedPaise - refundedPaise,
    duePaise,
    cashCollectedPaise,
    upiCollectedPaise,
    byClinic: [...clinicMap.values()],
    byBranch: [...branchMap.values()].sort((a, b) =>
      a.branchName.localeCompare(b.branchName),
    ),
    byDate: [...dateMap.values()]
      .filter((r) => r.date !== 'unknown')
      .sort((a, b) => b.date.localeCompare(a.date))
      .slice(0, 31),
    commonDiagnoses,
  };
}
