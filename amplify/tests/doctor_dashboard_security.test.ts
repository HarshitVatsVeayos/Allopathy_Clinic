// File: amplify/tests/doctor_dashboard_security.test.ts
// Purpose: Unit tests for Doctor-only dashboard metrics, clinic isolation, integer paise negative net collections, partial period marking, and preference persistence.

import assert from 'node:assert/strict';
import test from 'node:test';

import { buildDoctorDashboardMetrics, handleDoctorDashboardOperation } from '../functions/clinical-ops/dashboard_metrics.ts';
import { type CallerContext, ForbiddenError, ValidationError } from '../functions/clinical-ops/types.ts';

function setupEnv() {
  const tables = new Map<string, Map<string, Record<string, unknown>>>();
  const envMap: Record<string, string> = {
    TABLE_CLINIC: 'MockClinic',
    TABLE_STAFF: 'MockStaff',
    TABLE_PATIENT: 'MockPatient',
    TABLE_VISIT: 'MockVisit',
    TABLE_QUEUE_ENTRY: 'MockQueue',
    TABLE_PAYMENT: 'MockPayment',
  };
  for (const [k, tName] of Object.entries(envMap)) {
    process.env[k] = tName;
    tables.set(tName, new Map());
  }

  tables.get('MockClinic')!.set('clinic-a', {
    id: 'clinic-a',
    clinicId: 'clinic-a',
    name: 'Shree Care Clinic',
    queueOwnershipMode: 'ReceptionLed',
  });
  tables.get('MockClinic')!.set('clinic-b', {
    id: 'clinic-b',
    clinicId: 'clinic-b',
    name: 'Other Clinic B',
  });
  tables.get('MockStaff')!.set('doc-a', {
    id: 'doc-a',
    clinicId: 'clinic-a',
    authUserId: 'sub-doc-a',
    name: 'Dr. Test',
    role: 'Doctor',
    dashboardLayout: 'consult_focus',
    dashboardPeriod: 'Weekly',
  });
  tables.get('MockPatient')!.set('pat-a1', { id: 'pat-a1', clinicId: 'clinic-a', name: 'Patient Alpha', uhid: 'UH-1' });
  tables.get('MockPatient')!.set('pat-b1', { id: 'pat-b1', clinicId: 'clinic-b', name: 'Patient Beta (Other Clinic)', uhid: 'UH-B1' });

  tables.get('MockVisit')!.set('vis-b', {
    id: 'vis-b',
    clinicId: 'clinic-b',
    patientId: 'pat-b1',
    status: 'Signed',
    signedAt: '2026-12-31T04:00:00Z',
  });

  const doc = {
    async send(cmd: unknown) {
      const c = cmd as { constructor?: { name?: string }; input?: Record<string, unknown> };
      const name = c.constructor?.name ?? '';
      const input = c.input ?? {};
      const store = tables.get(String(input.TableName ?? '')) ?? new Map();
      if (name === 'ScanCommand') {
        let items = Array.from(store.values());
        if (input.FilterExpression === 'clinicId = :c') {
          const cid = (input.ExpressionAttributeValues as Record<string, unknown>)[':c'];
          items = items.filter((i) => i.clinicId === cid);
        }
        return { Items: items };
      }
      if (name === 'UpdateCommand') {
        const key = String((input.Key as Record<string, unknown>).id);
        const cur = store.get(key) ?? { id: key };
        const vals = (input.ExpressionAttributeValues ?? {}) as Record<string, unknown>;
        const expr = String(input.UpdateExpression ?? '').replace(/^SET\s+/i, '');
        for (const part of expr.split(',')) {
          const [lhs, rhs] = part.split('=').map((x) => x.trim());
          if (lhs && rhs && rhs in vals) cur[lhs] = vals[rhs];
        }
        store.set(key, cur);
        return {};
      }
      return {};
    },
  };
  return { tables, doc };
}

const docA: CallerContext = { userId: 'sub-doc-a', staffId: 'doc-a', clinicId: 'clinic-a', role: 'Doctor', groups: ['Doctor'] };
const recA: CallerContext = { userId: 'sub-rec-a', clinicId: 'clinic-a', role: 'Receptionist', groups: ['Receptionist'] };
const pharmA: CallerContext = { userId: 'sub-pharm-a', clinicId: 'clinic-a', role: 'Pharmacist', groups: ['Pharmacist'] };
const platAdmin: CallerContext = { userId: 'sub-pa', clinicId: 'VEAYOS', role: 'PlatformAdmin', groups: ['PlatformAdmin'] };

test('Dashboard metrics & preference ops are strictly Doctor-only and clinic-isolated', async () => {
  const { tables, doc } = setupEnv();

  const res = (await handleDoctorDashboardOperation(docA, 'getDoctorDashboardMetrics', {}, doc)) as Record<string, unknown>;
  assert.equal(res.clinicId, 'clinic-a');
  assert.equal(res.clinicName, 'Shree Care Clinic');
  assert.equal(res.totalPatients, 1);
  assert.equal(res.dashboardLayout, 'consult_focus');
  assert.equal(JSON.stringify(res).includes('Other Clinic B'), false);

  for (const intruder of [recA, pharmA, platAdmin]) {
    await assert.rejects(
      () => handleDoctorDashboardOperation(intruder, 'getDoctorDashboardMetrics', {}, doc),
      ForbiddenError,
    );
    await assert.rejects(
      () => handleDoctorDashboardOperation(intruder, 'setDoctorDashboardPreferences', { dashboardLayout: 'collections_desk' }, doc),
      ForbiddenError,
    );
  }

  await handleDoctorDashboardOperation(
    docA,
    'setDoctorDashboardPreferences',
    { dashboardLayout: 'quarterly_review', dashboardPeriod: 'Quarterly' },
    doc,
  );
  assert.equal(tables.get('MockStaff')!.get('doc-a')!.dashboardLayout, 'quarterly_review');
  assert.equal(tables.get('MockStaff')!.get('doc-a')!.dashboardPeriod, 'Quarterly');

  await assert.rejects(
    () => handleDoctorDashboardOperation(docA, 'setDoctorDashboardPreferences', { dashboardLayout: 'invalid' }, doc),
    ValidationError,
  );
});

test('Metrics handle integer paise negative net collections and partial current period marking', () => {
  // Thursday 2026-12-31T08:00:00 IST -> Weekly Mon..Sun where Thu is partial current period
  const fixedNow = new Date('2026-12-31T02:30:00Z');
  const metrics = buildDoctorDashboardMetrics({
    clinicId: 'clinic-a',
    clinic: { clinicId: 'clinic-a', name: 'Shree Care' },
    staff: { dashboardLayout: 'collections_desk', dashboardPeriod: 'Weekly' },
    patients: [
      { id: 'p1', clinicId: 'clinic-a', name: 'Asha', uhid: 'UH-1' },
      { id: 'p2', clinicId: 'clinic-a', name: 'Other', uhid: 'UH-2' },
    ],
    visits: [
      { id: 'v1', clinicId: 'clinic-a', patientId: 'p1', status: 'Signed', signedAt: '2026-12-28T09:00:00Z' }, // Mon
      { id: 'v-sup', clinicId: 'clinic-a', patientId: 'p2', status: 'Superseded', signedAt: '2026-12-31T02:00:00Z' }, // excluded
    ],
    queueEntries: [
      { id: 'q1', clinicId: 'clinic-a', patientId: 'p1', queueDate: '2026-12-31', tokenNumber: 'T-001', status: 'InConsult' },
    ],
    payments: [
      // Monday: +₹500 collected
      { id: 'pay1', clinicId: 'clinic-a', patientId: 'p1', type: 'Payment', mode: 'UPI', amountPaise: 50000, receiptNumber: 'RCPT-1', recordedAt: '2026-12-28T10:00:00Z' },
      // Tuesday: +₹200 Cash payment, ₹350 Cash refund -> NET NEGATIVE -₹150 (-15000 paise)
      { id: 'pay2', clinicId: 'clinic-a', patientId: 'p1', type: 'Payment', mode: 'Cash', amountPaise: 20000, receiptNumber: 'RCPT-2', recordedAt: '2026-12-29T10:00:00Z' },
      { id: 'ref1', clinicId: 'clinic-a', patientId: 'p1', type: 'Refund', mode: 'Cash', amountPaise: 35000, receiptNumber: 'RFND-1', recordedAt: '2026-12-29T11:00:00Z' },
    ],
    period: 'Weekly',
    now: fixedNow,
  });

  const buckets = metrics.buckets as Array<{ label: string; visitsCount: number; netPaise: number; isPartial: boolean; isFuture: boolean }>;
  assert.equal(buckets.length, 7);
  assert.equal(buckets[0].label, 'Mon');
  assert.equal(buckets[0].visitsCount, 1);
  assert.equal(buckets[0].netPaise, 50000);
  assert.equal(buckets[1].label, 'Tue');
  assert.equal(buckets[1].netPaise, -15000);
  assert.equal(buckets[3].label, 'Thu');
  assert.equal(buckets[3].isPartial, true);
  assert.equal(buckets[4].isFuture, true);
  assert.equal(metrics.netRevenuePaise, 35000);
  assert.equal(metrics.todayDistinctPatients, 1);
  assert.equal(metrics.totalPatients, 2);
  const receipts = metrics.latestReceipts as Array<{ receiptNumber: string; signedAmountPaise: number }>;
  assert.equal(receipts[0].receiptNumber, 'RFND-1');
  assert.equal(receipts[0].signedAmountPaise, -35000);

  // Quarterly period marks Q4 partial
  const qMetrics = buildDoctorDashboardMetrics({
    clinicId: 'clinic-a',
    patients: [],
    visits: [],
    queueEntries: [],
    payments: [],
    period: 'Quarterly',
    now: fixedNow,
  });
  const qBuckets = qMetrics.buckets as Array<{ label: string; isPartial: boolean }>;
  assert.equal(qBuckets.length, 4);
  assert.equal(qBuckets[3].isPartial, true);
  assert.equal(qBuckets[3].label, "Q4 '26");
});
