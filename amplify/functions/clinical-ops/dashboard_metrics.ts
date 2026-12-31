// File: amplify/functions/clinical-ops/dashboard_metrics.ts
// Purpose: Server-authoritative, clinic-scoped Doctor Dashboard metrics (integer paise, partial current period, negative net support) and layout/period persistence.

import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  ScanCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { requireRole } from './authz.ts';
import type { CareDocClient } from './dynamo_chronic.ts';
import { DASHBOARD_LAYOUTS } from './dynamo_onboarding.ts';
import { toIstDateKey } from './report_math.ts';
import { type CallerContext, ForbiddenError, ValidationError } from './types.ts';
import { formatIstDate } from './validation.ts';

const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const VALID_PERIODS = new Set(['Weekly', 'Monthly', 'Quarterly']);

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function addIstDays(istDateStr: string, deltaDays: number): string {
  const [y, m, d] = istDateStr.split('-').map((n) => Number.parseInt(n, 10));
  const dt = new Date(Date.UTC(y, m - 1, d + deltaDays));
  const yy = dt.getUTCFullYear();
  const mm = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(dt.getUTCDate()).padStart(2, '0');
  return `${yy}-${mm}-${dd}`;
}

export interface DashboardBucket {
  label: string;
  fromDate: string;
  toDate: string;
  visitsCount: number;
  collectedPaise: number;
  refundedPaise: number;
  netPaise: number;
  isPartial: boolean;
  isFuture: boolean;
}

function buildBucketsForPeriod(period: string, todayIst: string): DashboardBucket[] {
  const [y, m, d] = todayIst.split('-').map((n) => Number.parseInt(n, 10));
  const utcDate = new Date(Date.UTC(y, m - 1, d));

  if (period === 'Weekly') {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const monOffset = (utcDate.getUTCDay() + 6) % 7; // 0 = Mon .. 6 = Sun
    const mondayStr = addIstDays(todayIst, -monOffset);
    return names.map((label, idx) => {
      const dateStr = addIstDays(mondayStr, idx);
      return {
        label,
        fromDate: dateStr,
        toDate: dateStr,
        visitsCount: 0,
        collectedPaise: 0,
        refundedPaise: 0,
        netPaise: 0,
        isPartial: dateStr === todayIst,
        isFuture: dateStr > todayIst,
      };
    });
  }

  if (period === 'Monthly') {
    const lastDay = new Date(Date.UTC(y, m, 0)).getUTCDate();
    const ranges: Array<[number, number, string]> = [
      [1, 7, 'Wk 1'],
      [8, 14, 'Wk 2'],
      [15, 21, 'Wk 3'],
      [22, 28, 'Wk 4'],
    ];
    if (lastDay > 28) {
      ranges.push([29, lastDay, 'Wk 5']);
    }
    const ym = `${String(y).padStart(4, '0')}-${String(m).padStart(2, '0')}`;
    return ranges.map(([startD, endD, label]) => {
      const fromDate = `${ym}-${String(startD).padStart(2, '0')}`;
      const toDate = `${ym}-${String(endD).padStart(2, '0')}`;
      return {
        label,
        fromDate,
        toDate,
        visitsCount: 0,
        collectedPaise: 0,
        refundedPaise: 0,
        netPaise: 0,
        isPartial: todayIst >= fromDate && todayIst <= toDate,
        isFuture: fromDate > todayIst,
      };
    });
  }

  // Quarterly: rolling 4 calendar quarters ending with the current IST quarter
  const curQ = Math.floor((m - 1) / 3); // 0..3
  const quarters: DashboardBucket[] = [];
  for (let offset = -3; offset <= 0; offset += 1) {
    const totalQ = y * 4 + curQ + offset;
    const qYear = Math.floor(totalQ / 4);
    const qIdx = ((totalQ % 4) + 4) % 4; // 0..3
    const startMonth = qIdx * 3 + 1;
    const endMonth = startMonth + 2;
    const endDay = new Date(Date.UTC(qYear, endMonth, 0)).getUTCDate();
    const fromDate = `${qYear}-${String(startMonth).padStart(2, '0')}-01`;
    const toDate = `${qYear}-${String(endMonth).padStart(2, '0')}-${String(endDay).padStart(2, '0')}`;
    quarters.push({
      label: `Q${qIdx + 1} '${String(qYear).slice(-2)}`,
      fromDate,
      toDate,
      visitsCount: 0,
      collectedPaise: 0,
      refundedPaise: 0,
      netPaise: 0,
      isPartial: offset === 0,
      isFuture: false,
    });
  }
  return quarters;
}

/** Pure, clinic-isolated metrics builder for all 6 Doctor Dashboard layouts. */
export function buildDoctorDashboardMetrics(params: {
  clinicId: string;
  clinic?: Record<string, unknown>;
  staff?: Record<string, unknown>;
  patients: Array<Record<string, unknown>>;
  visits: Array<Record<string, unknown>>;
  queueEntries: Array<Record<string, unknown>>;
  payments: Array<Record<string, unknown>>;
  period?: string;
  now?: Date;
}): Record<string, unknown> {
  const { clinicId, clinic, staff, patients, visits, queueEntries, payments } = params;
  const todayIst = formatIstDate(params.now ?? new Date());
  const requestedPeriod =
    params.period && VALID_PERIODS.has(params.period)
      ? params.period
      : typeof staff?.dashboardPeriod === 'string' && VALID_PERIODS.has(staff.dashboardPeriod)
        ? staff.dashboardPeriod
        : 'Weekly';

  const patientMap = new Map<string, Record<string, unknown>>();
  for (const p of patients) {
    if (String(p.clinicId ?? '') !== clinicId) continue;
    patientMap.set(String(p.id), p);
  }

  const buckets = buildBucketsForPeriod(requestedPeriod, todayIst);
  const findBucket = (dateKey: string | null) =>
    dateKey ? buckets.find((b) => dateKey >= b.fromDate && dateKey <= b.toDate) : undefined;

  const todayPatientIds = new Set<string>();

  for (const v of visits) {
    if (String(v.clinicId ?? '') !== clinicId || v.status === 'Superseded') continue;
    const dateKey = toIstDateKey(v.signedAt ?? v.createdAt);
    if (dateKey === todayIst && typeof v.patientId === 'string' && v.patientId) {
      todayPatientIds.add(v.patientId);
    }
    const bucket = findBucket(dateKey);
    if (bucket && !bucket.isFuture) {
      bucket.visitsCount += 1;
    }
  }

  const todayQueue: Array<Record<string, unknown>> = [];
  for (const q of queueEntries) {
    if (String(q.clinicId ?? '') !== clinicId) continue;
    const qDate =
      typeof q.queueDate === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(q.queueDate)
        ? q.queueDate
        : toIstDateKey(q.createdAt);
    if (qDate !== todayIst) continue;
    const pid = String(q.patientId ?? '');
    if (pid) todayPatientIds.add(pid);
    const pat = patientMap.get(pid);
    todayQueue.push({
      id: String(q.id ?? ''),
      patientId: pid,
      patientName: String(pat?.name ?? 'Patient'),
      patientUhid: String(pat?.uhid ?? ''),
      tokenNumber: String(q.tokenNumber ?? ''),
      status: String(q.status ?? 'Waiting'),
      queueDate: qDate,
      checkedInAt: String(q.checkedInAt ?? q.createdAt ?? ''),
    });
  }
  todayQueue.sort((a, b) => String(a.tokenNumber).localeCompare(String(b.tokenNumber)));

  let collectedPaise = 0;
  let refundedPaise = 0;
  const scopedPayments = payments
    .filter((p) => String(p.clinicId ?? '') === clinicId)
    .sort((a, b) =>
      String(b.recordedAt ?? b.paidAt ?? b.createdAt ?? '').localeCompare(
        String(a.recordedAt ?? a.paidAt ?? a.createdAt ?? ''),
      ),
    );

  for (const pay of scopedPayments) {
    const dateKey = toIstDateKey(pay.recordedAt ?? pay.paidAt ?? pay.createdAt);
    const bucket = findBucket(dateKey);
    if (!bucket || bucket.isFuture) continue;
    const amt = Math.trunc(Number(pay.amountPaise ?? 0));
    const isRefund = pay.type === 'Refund' || pay.isRefund === true;
    if (isRefund) {
      bucket.refundedPaise += amt;
      bucket.netPaise -= amt;
      refundedPaise += amt;
    } else {
      bucket.collectedPaise += amt;
      bucket.netPaise += amt;
      collectedPaise += amt;
    }
  }

  const latestReceipts = scopedPayments.slice(0, 10).map((pay) => {
    const pid = String(pay.patientId ?? '');
    const pat = patientMap.get(pid);
    const amt = Math.trunc(Number(pay.amountPaise ?? 0));
    const isRefund = pay.type === 'Refund' || pay.isRefund === true;
    return {
      id: String(pay.id ?? ''),
      receiptNumber: String(pay.receiptNumber ?? (isRefund ? 'RFND' : 'RCPT')),
      patientName: String(pat?.name ?? 'Patient'),
      mode: String(pay.mode ?? 'Cash'),
      isRefund,
      amountPaise: amt,
      signedAmountPaise: isRefund ? -amt : amt,
      timestamp: String(pay.recordedAt ?? pay.paidAt ?? pay.createdAt ?? ''),
    };
  });

  const savedLayout =
    typeof staff?.dashboardLayout === 'string' && DASHBOARD_LAYOUTS.has(staff.dashboardLayout)
      ? staff.dashboardLayout
      : 'practice_overview';

  return {
    clinicId,
    clinicName: String(clinic?.name ?? clinicId),
    queueOwnershipMode: String(clinic?.queueOwnershipMode ?? 'ReceptionLed'),
    doctorName: String(staff?.name ?? 'Doctor'),
    dashboardLayout: savedLayout,
    dashboardPeriod: requestedPeriod,
    todayIst,
    todayDistinctPatients: todayPatientIds.size,
    totalPatients: patientMap.size,
    period: requestedPeriod,
    collectedPaise,
    refundedPaise,
    netRevenuePaise: collectedPaise - refundedPaise,
    buckets,
    todayQueue,
    latestReceipts,
  };
}

/** Server handler for Doctor Dashboard queries and preference updates (Doctor ONLY). */
export async function handleDoctorDashboardOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
): Promise<unknown> {
  const nowIso = new Date().toISOString();

  switch (field) {
    case 'getDoctorDashboardMetrics': {
      requireRole(caller, ['Doctor'], 'read Doctor Dashboard metrics');
      const requestedPeriod =
        typeof args.period === 'string' && args.period.trim() ? args.period.trim() : undefined;
      if (requestedPeriod && !VALID_PERIODS.has(requestedPeriod)) {
        throw new ValidationError('period must be Weekly, Monthly, or Quarterly.');
      }

      const filter = {
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      };
      const [cRes, sRes, pRes, vRes, qRes, payRes] = await Promise.all([
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CLINIC'), ...filter })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_STAFF'), ...filter })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_PATIENT'), ...filter })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_VISIT'), ...filter })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_QUEUE_ENTRY'), ...filter })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_PAYMENT'), ...filter })),
      ]);

      const staff = (sRes.Items ?? []).find(
        (s) => s.id === caller.staffId || s.authUserId === caller.userId || s.role === 'Doctor',
      );

      return buildDoctorDashboardMetrics({
        clinicId: caller.clinicId,
        clinic: (cRes.Items ?? [])[0],
        staff,
        patients: pRes.Items ?? [],
        visits: vRes.Items ?? [],
        queueEntries: qRes.Items ?? [],
        payments: payRes.Items ?? [],
        period: requestedPeriod,
      });
    }

    case 'setDoctorDashboardPreferences': {
      requireRole(caller, ['Doctor'], 'save Doctor Dashboard preferences');
      const layout =
        typeof args.dashboardLayout === 'string' && args.dashboardLayout.trim()
          ? args.dashboardLayout.trim()
          : undefined;
      const period =
        typeof args.dashboardPeriod === 'string' && args.dashboardPeriod.trim()
          ? args.dashboardPeriod.trim()
          : undefined;
      if (!layout && !period) {
        throw new ValidationError('Specify dashboardLayout or dashboardPeriod.');
      }
      if (layout && !DASHBOARD_LAYOUTS.has(layout)) {
        throw new ValidationError('Invalid dashboardLayout.');
      }
      if (period && !VALID_PERIODS.has(period)) {
        throw new ValidationError('dashboardPeriod must be Weekly, Monthly, or Quarterly.');
      }

      const sRes = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_STAFF'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      const staff = (sRes.Items ?? []).find(
        (s) => s.id === caller.staffId || s.authUserId === caller.userId || s.role === 'Doctor',
      );
      if (!staff) throw new ValidationError('Doctor Staff profile not found.');

      const sets = ['updatedAt = :u'];
      const vals: Record<string, unknown> = { ':u': nowIso };
      if (layout) {
        sets.push('dashboardLayout = :l');
        vals[':l'] = layout;
      }
      if (period) {
        sets.push('dashboardPeriod = :p');
        vals[':p'] = period;
      }
      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_STAFF'),
          Key: { id: staff.id },
          UpdateExpression: `SET ${sets.join(', ')}`,
          ExpressionAttributeValues: vals,
        }),
      );
      return {
        dashboardLayout: layout ?? String(staff.dashboardLayout ?? 'practice_overview'),
        dashboardPeriod: period ?? String(staff.dashboardPeriod ?? 'Weekly'),
        updatedAt: nowIso,
      };
    }

    default:
      throw new ForbiddenError(`Unsupported Doctor Dashboard op: ${String(field)}`);
  }
}
