// File: amplify/tests/phase1_gaps_security.test.ts
// Purpose: Unit tests for DPDP patient onboarding, UHID uniqueness, and integer-paise clinic reports.

import assert from 'node:assert/strict';
import test from 'node:test';

import {
  aggregateClinicReports,
  toIstDateKey,
} from '../functions/clinical-ops/report_math.ts';
import { ValidationError } from '../functions/clinical-ops/types.ts';
import { validatePatientOnboarding } from '../functions/clinical-ops/validation.ts';

test('Patient onboarding requires explicit DPDP consent and unique UHID per clinic', () => {
  assert.throws(
    () =>
      validatePatientOnboarding(
        { uhid: 'UH-001', name: 'Test Pat', phone: '9000000001' },
        [],
      ),
    ValidationError,
  );

  assert.throws(
    () =>
      validatePatientOnboarding(
        {
          uhid: ' uh-001 ',
          name: 'Test Pat',
          phone: '9000000001',
          consentAccepted: true,
        },
        ['UH-001'],
      ),
    ValidationError,
  );

  const ok = validatePatientOnboarding(
    {
      uhid: 'UH-002',
      name: 'Test Pat 2',
      phone: '9000000002',
      consentAccepted: true,
    },
    ['UH-001'],
  );
  assert.equal(ok.uhid, 'UH-002');
});

test('IST date conversion shifts UTC midnight timestamps correctly', () => {
  // 2026-12-29T20:00:00Z is 2026-12-30T01:30:00+05:30 in IST
  assert.equal(toIstDateKey('2026-12-29T20:00:00Z'), '2026-12-30');
  assert.equal(toIstDateKey('2026-12-30'), '2026-12-30');
});

test('Clinic reports aggregate integer paise totals with IST date filter and zero PII', () => {
  const report = aggregateClinicReports({
    clinics: [
      { clinicId: 'clinic-a', name: 'Test Clinic A' },
      { clinicId: 'clinic-b', name: 'Test Clinic B' },
    ],
    visits: [
      { clinicId: 'clinic-a', status: 'Signed', signedAt: '2026-12-30T04:00:00Z' },
      { clinicId: 'clinic-a', status: 'Draft', createdAt: '2026-12-30T05:00:00Z' },
      { clinicId: 'clinic-b', status: 'Signed', signedAt: '2026-12-30T06:00:00Z' },
    ],
    queueEntries: [
      { clinicId: 'clinic-a', status: 'Done', queueDate: '2026-12-30' },
      { clinicId: 'clinic-a', status: 'Waiting', queueDate: '2026-12-30' },
    ],
    bills: [
      {
        clinicId: 'clinic-a',
        totalPaise: 52500,
        gstPaise: 2500,
        paidPaise: 50000,
        refundedPaise: 5000,
        duePaise: 7500,
        createdAt: '2026-12-30T04:30:00Z',
      },
      {
        clinicId: 'clinic-b',
        totalPaise: 90000,
        gstPaise: 0,
        paidPaise: 90000,
        refundedPaise: 0,
        duePaise: 0,
        createdAt: '2026-12-30T04:30:00Z',
      },
    ],
    payments: [
      { clinicId: 'clinic-a', mode: 'UPI', amountPaise: 30000, isRefund: false, paidAt: '2026-12-30T04:31:00Z' },
      { clinicId: 'clinic-a', mode: 'Cash', amountPaise: 20000, isRefund: false, paidAt: '2026-12-30T04:32:00Z' },
      { clinicId: 'clinic-a', mode: 'Cash', amountPaise: 5000, isRefund: true, paidAt: '2026-12-30T04:35:00Z' },
    ],
    filterClinicId: 'clinic-a',
    fromDate: '2026-12-30',
    toDate: '2026-12-30',
  });

  assert.equal(report.clinicCount, 1);
  assert.equal(report.visitsTotal, 2);
  assert.equal(report.visitsSigned, 1);
  assert.equal(report.billedPaise, 52500);
  assert.equal(report.gstPaise, 2500);
  assert.equal(report.collectedPaise, 50000);
  assert.equal(report.refundedPaise, 5000);
  assert.equal(report.netCollectedPaise, 45000);
  assert.equal(report.duePaise, 7500);
  assert.equal(report.upiCollectedPaise, 30000);
  assert.equal(report.cashCollectedPaise, 20000);
  const serialized = JSON.stringify(report);
  assert.equal(serialized.includes('phone'), false);
  assert.equal(serialized.includes('patient'), false);

  // Settled ₹525 bill with ₹50 adjustment refund: gross collectedPaise is before refunds, netCollectedPaise is after refunds, due stays 0.
  const settledRefundReport = aggregateClinicReports({
    clinics: [{ clinicId: 'clinic-a', name: 'Test Clinic A' }],
    visits: [],
    queueEntries: [],
    bills: [
      {
        clinicId: 'clinic-a',
        totalPaise: 52500,
        gstPaise: 2500,
        paidPaise: 52500,
        refundedPaise: 5000,
        duePaise: 0,
        createdAt: '2026-12-30T04:30:00Z',
      },
    ],
    payments: [
      { clinicId: 'clinic-a', mode: 'UPI', amountPaise: 20000, type: 'Payment', paidAt: '2026-12-30T04:31:00Z' },
      { clinicId: 'clinic-a', mode: 'Cash', amountPaise: 32500, type: 'Payment', paidAt: '2026-12-30T04:32:00Z' },
      { clinicId: 'clinic-a', mode: 'Cash', amountPaise: 5000, type: 'Refund', paidAt: '2026-12-30T04:35:00Z' },
    ],
    filterClinicId: 'clinic-a',
  });
  assert.equal(settledRefundReport.billedPaise, 52500);
  assert.equal(settledRefundReport.collectedPaise, 52500);
  assert.equal(settledRefundReport.refundedPaise, 5000);
  assert.equal(settledRefundReport.netCollectedPaise, 47500);
  assert.equal(settledRefundReport.duePaise, 0);
});
