// File: amplify/tests/lab_security.test.ts
// Purpose: Unit and security tests for lab order roles, private upload validation, and reference-range flagging.

import assert from 'node:assert/strict';
import test from 'node:test';

import {
  computeLabAbnormalFlag,
  validateLabUploadRequest,
} from '../functions/clinical-ops/lab_validation.ts';
import { ClinicalOpsService } from '../functions/clinical-ops/service.ts';
import { InMemoryClinicalStore } from '../functions/clinical-ops/store.ts';
import {
  type CallerContext,
  ForbiddenError,
  ValidationError,
} from '../functions/clinical-ops/types.ts';

function seedLabFixture() {
  const store = new InMemoryClinicalStore();
  store.patients.set('pat-a', {
    id: 'pat-a',
    clinicId: 'clinic-a',
    uhid: 'UHID-A1',
    name: 'Asha Test',
    ageYears: 34,
    sex: 'Female',
    phone: '9000000001',
    address: 'Ward 1',
    abhaNumber: '91-0000-0000-0001',
  });
  store.patients.set('pat-b', {
    id: 'pat-b',
    clinicId: 'clinic-b',
    uhid: 'UHID-B1',
    name: 'Vikram Test',
    ageYears: 45,
    sex: 'Male',
    phone: '9000000002',
  });
  store.visits.set('vis-a', {
    id: 'vis-a',
    clinicId: 'clinic-a',
    patientId: 'pat-a',
    doctorId: 'doc-a',
    version: 1,
    status: 'Draft',
  });
  return {
    service: new ClinicalOpsService(store),
    store,
    docA: { userId: 'doc-a', clinicId: 'clinic-a', role: 'Doctor' } as CallerContext,
    nurseA: { userId: 'nurse-a', clinicId: 'clinic-a', role: 'Nurse' } as CallerContext,
    recepA: { userId: 'rec-a', clinicId: 'clinic-a', role: 'Receptionist' } as CallerContext,
    pharmA: { userId: 'pharm-a', clinicId: 'clinic-a', role: 'Pharmacist' } as CallerContext,
    adminA: { userId: 'adm-a', clinicId: 'clinic-a', role: 'Admin' } as CallerContext,
    docB: { userId: 'doc-b', clinicId: 'clinic-b', role: 'Doctor' } as CallerContext,
    nurseB: { userId: 'nurse-b', clinicId: 'clinic-b', role: 'Nurse' } as CallerContext,
  };
}

test('Lab orders: Doctor orders; Nurse/Receptionist/Pharmacist/Admin/signed-out blocked from ordering', () => {
  const { service, docA, nurseA, recepA, pharmA, adminA } = seedLabFixture();

  const order = service.createLabOrder(docA, {
    patientId: 'pat-a',
    visitId: 'vis-a',
    testName: 'Complete Blood Count (CBC)',
    category: 'Pathology',
    priority: 'Routine',
    notes: 'Fasting sample preferred',
  });
  assert.equal(order.status, 'Ordered');
  assert.equal(order.clinicId, 'clinic-a');

  // Standalone order without visitId works for Doctor.
  const standalone = service.createLabOrder(docA, {
    patientId: 'pat-a',
    visitId: 'standalone',
    testName: 'HbA1c',
  });
  assert.equal(standalone.visitId, 'standalone');

  for (const caller of [null, nurseA, recepA, pharmA, adminA]) {
    assert.throws(
      () =>
        service.createLabOrder(caller, {
          patientId: 'pat-a',
          visitId: 'vis-a',
          testName: 'TSH',
        }),
      ForbiddenError,
    );
  }
});

test('Lab order visibility and status updates enforce role and clinic boundaries', () => {
  const { service, docA, nurseA, recepA, pharmA, adminA, docB, nurseB } = seedLabFixture();
  const order = service.createLabOrder(docA, {
    patientId: 'pat-a',
    visitId: 'vis-a',
    testName: 'Lipid Profile',
    notes: 'Check fasting glucose too',
  });

  // Receptionist sees order status only (notes redacted).
  const recList = service.listLabOrders(recepA, 'pat-a');
  assert.equal(recList.length, 1);
  assert.equal(recList[0].status, 'Ordered');
  assert.equal(recList[0].notes, undefined);

  // Pharmacist, Admin, and Clinic B users are denied.
  assert.throws(() => service.listLabOrders(pharmA), ForbiddenError);
  assert.throws(() => service.listLabOrders(adminA), ForbiddenError);
  assert.throws(() => service.updateLabOrderStatus(recepA, order.id, 'SampleCollected'), ForbiddenError);
  assert.throws(() => service.updateLabOrderStatus(docB, order.id, 'SampleCollected'), ForbiddenError);
  assert.throws(() => service.updateLabOrderStatus(nurseB, order.id, 'SampleCollected'), ForbiddenError);

  const collected = service.updateLabOrderStatus(nurseA, order.id, 'SampleCollected');
  assert.equal(collected.status, 'SampleCollected');
});

test('Lab upload validation restricts to PDF, JPEG, PNG under 10 MB within caller clinic', () => {
  const { service, docA, nurseA, recepA, pharmA, adminA, docB } = seedLabFixture();
  const order = service.createLabOrder(docA, {
    patientId: 'pat-a',
    visitId: 'vis-a',
    testName: 'Liver Function Test',
  });

  for (const caller of [null, recepA, pharmA, adminA, docB]) {
    assert.throws(
      () =>
        service.requestLabReportUpload(caller, {
          labOrderId: order.id,
          fileName: 'report.pdf',
          contentType: 'application/pdf',
          byteSize: 1024,
        }),
      ForbiddenError,
    );
  }

  // Disallowed file types or oversized payloads are rejected.
  assert.throws(
    () =>
      validateLabUploadRequest({
        clinicId: 'clinic-a',
        patientId: 'pat-a',
        labOrderId: order.id,
        fileName: 'script.html',
        contentType: 'text/html',
      }),
    ValidationError,
  );
  assert.throws(
    () =>
      validateLabUploadRequest({
        clinicId: 'clinic-a',
        patientId: 'pat-a',
        labOrderId: order.id,
        fileName: 'report.pdf',
        contentType: 'image/png',
      }),
    ValidationError,
  );
  assert.throws(
    () =>
      validateLabUploadRequest({
        clinicId: 'clinic-a',
        patientId: 'pat-a',
        labOrderId: order.id,
        fileName: 'scan.png',
        contentType: 'image/png',
        byteSize: 12 * 1024 * 1024,
      }),
    ValidationError,
  );

  // Valid PDF, JPEG, PNG pass for Doctor and Nurse with clinic-scoped S3 keys.
  for (const [fileName, contentType] of [
    ['cbc.pdf', 'application/pdf'],
    ['xray.jpg', 'image/jpeg'],
    ['scan.jpeg', 'image/jpeg'],
    ['echo.png', 'image/png'],
  ] as const) {
    const req = service.requestLabReportUpload(nurseA, {
      labOrderId: order.id,
      fileName,
      contentType,
      byteSize: 4096,
    });
    assert.ok(req.s3Key.startsWith(`lab-reports/clinic-a/pat-a/${order.id}/`));
  }
});

test('Abnormal flagging computes ONLY against entered reference bounds and never invents ranges', () => {
  // Without numeric bounds, abnormalFlag stays NotSpecified (even if client tried to spoof Normal).
  assert.equal(
    computeLabAbnormalFlag({ valueNumeric: 11.2, requestedFlag: 'Normal' }),
    'NotSpecified',
  );
  assert.equal(
    computeLabAbnormalFlag({ valueNumeric: 5.5, referenceLow: 4.0, referenceHigh: 10.0 }),
    'Normal',
  );
  assert.equal(
    computeLabAbnormalFlag({ valueNumeric: 3.1, referenceLow: 4.0, referenceHigh: 10.0 }),
    'Low',
  );
  assert.equal(
    computeLabAbnormalFlag({ valueNumeric: 13.8, referenceLow: 4.0, referenceHigh: 10.0 }),
    'High',
  );
  assert.equal(
    computeLabAbnormalFlag({ valueNumeric: 99, referenceHigh: 140 }),
    'Normal',
  );
  assert.equal(
    computeLabAbnormalFlag({ valueNumeric: 165, referenceHigh: 140 }),
    'High',
  );
  assert.equal(
    computeLabAbnormalFlag({ valueNumeric: 22.0, requestedFlag: 'Critical' }),
    'Critical',
  );
  assert.throws(
    () => computeLabAbnormalFlag({ valueNumeric: 10, referenceLow: 20, referenceHigh: 10 }),
    ValidationError,
  );
});

test('Recording results prevents cross-clinic S3 key spoofing and keeps Receptionist/Pharmacist/Admin out', () => {
  const { service, store, docA, nurseA, recepA, pharmA, adminA, docB } = seedLabFixture();
  const order = service.createLabOrder(docA, {
    patientId: 'pat-a',
    visitId: 'vis-a',
    testName: 'Haemoglobin',
  });

  // Cross-clinic S3 key injection must fail.
  assert.throws(
    () =>
      service.recordLabResult(nurseA, {
        labOrderId: order.id,
        valueText: '10.2',
        valueNumeric: 10.2,
        unit: 'g/dL',
        reportS3Key: 'lab-reports/clinic-b/pat-b/o-1/report.pdf',
      }),
    ValidationError,
  );

  // Valid recording with no entered bounds yields NotSpecified.
  const upload = service.requestLabReportUpload(nurseA, {
    labOrderId: order.id,
    fileName: 'hb.pdf',
    contentType: 'application/pdf',
    byteSize: 2048,
  });
  const resNoBounds = service.recordLabResult(nurseA, {
    labOrderId: order.id,
    valueText: '10.2',
    valueNumeric: 10.2,
    unit: 'g/dL',
    reportS3Key: upload.s3Key,
  });
  assert.equal(resNoBounds.abnormalFlag, 'NotSpecified');
  assert.equal(service.listLabOrders(docA)[0].status, 'Completed');

  // Result with entered bounds flags Low accurately.
  const resWithBounds = service.recordLabResult(docA, {
    labOrderId: order.id,
    valueText: '10.2',
    valueNumeric: 10.2,
    unit: 'g/dL',
    referenceRange: '12.0 - 15.5 g/dL',
    referenceLow: 12.0,
    referenceHigh: 15.5,
    reportS3Key: upload.s3Key,
  });
  assert.equal(resWithBounds.abnormalFlag, 'Low');

  // Receptionist, Pharmacist, Admin, and Clinic B cannot read LabResult.
  for (const caller of [null, recepA, pharmA, adminA, docB]) {
    assert.throws(() => service.getLabResult(caller, resWithBounds.id), ForbiddenError);
  }
  assert.equal(service.getLabResult(nurseA, resWithBounds.id).valueText, '10.2');

  // Audit logs record allowed & denied calls with zero result values or patient names.
  assert.ok(store.auditLogs.some((l) => l.action === 'CREATE' && l.outcome === 'Allowed'));
  assert.ok(store.auditLogs.some((l) => l.resourceType === 'LabResult' && l.outcome === 'Denied'));
  assert.equal(JSON.stringify(store.auditLogs).includes('10.2'), false);
});
