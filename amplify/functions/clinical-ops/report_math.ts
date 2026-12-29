// File: amplify/functions/clinical-ops/report_math.ts
// Purpose: Pure IST date filtering and integer-paise clinic report aggregation helpers.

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

/** Computes aggregate visit, queue, and integer-paise financial totals with zero PII/PHI. */
export function aggregateClinicReports(params: {
  clinics: Array<Record<string, unknown>>;
  visits: Array<Record<string, unknown>>;
  queueEntries: Array<Record<string, unknown>>;
  bills: Array<Record<string, unknown>>;
  payments: Array<Record<string, unknown>>;
  filterClinicId?: string | null;
  fromDate?: string | null;
  toDate?: string | null;
}): Record<string, unknown> {
  const {
    clinics,
    visits,
    queueEntries,
    bills,
    payments,
    filterClinicId,
    fromDate,
    toDate,
  } = params;
  const inRange = (dateVal: unknown): boolean => {
    const key = toIstDateKey(dateVal);
    if (!key) return !fromDate && !toDate;
    if (fromDate && key < fromDate) return false;
    if (toDate && key > toDate) return false;
    return true;
  };
  const matchClinic = (row: Record<string, unknown>): boolean =>
    !filterClinicId || row.clinicId === filterClinicId;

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
  const ensureBucket = (cid: string) => {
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

  let visitsTotal = 0;
  let visitsSigned = 0;
  let visitsDraft = 0;
  let visitsSuperseded = 0;
  for (const v of visits) {
    if (!matchClinic(v) || !inRange(v.signedAt ?? v.createdAt)) continue;
    visitsTotal += 1;
    const b = ensureBucket(String(v.clinicId ?? 'unknown'));
    b.visitsTotal += 1;
    if (v.status === 'Signed') {
      visitsSigned += 1;
      b.visitsSigned += 1;
    } else if (v.status === 'Superseded') {
      visitsSuperseded += 1;
    } else {
      visitsDraft += 1;
    }
  }

  let queueTotal = 0;
  let queueWaiting = 0;
  let queueInConsult = 0;
  let queueDone = 0;
  let queueNoShow = 0;
  for (const q of queueEntries) {
    if (!matchClinic(q) || !inRange(q.queueDate ?? q.createdAt)) continue;
    queueTotal += 1;
    ensureBucket(String(q.clinicId ?? 'unknown')).queueTotal += 1;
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
    if (!matchClinic(bill) || !inRange(bill.createdAt)) continue;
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
    const b = ensureBucket(String(bill.clinicId ?? 'unknown'));
    b.billsCount += 1;
    b.billedPaise += total;
    b.collectedPaise += paid;
    b.refundedPaise += refunded;
    b.duePaise += due;
  }

  let cashCollectedPaise = 0;
  let upiCollectedPaise = 0;
  for (const pay of payments) {
    if (
      !matchClinic(pay) ||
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
    collectedPaise,
    refundedPaise,
    duePaise,
    cashCollectedPaise,
    upiCollectedPaise,
    byClinic: [...clinicMap.values()],
  };
}
