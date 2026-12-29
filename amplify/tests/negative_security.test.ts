// File: amplify/tests/negative_security.test.ts
// Purpose: Negative security & validation tests for signed-out, cross-clinic, and role rules.

import assert from 'node:assert/strict';
import test from 'node:test';

import { ClinicalOpsService } from '../functions/clinical-ops/service.ts';
import { ForbiddenError, ValidationError } from '../functions/clinical-ops/types.ts';
import { SEED_CALLERS, seedFakeClinics } from '../seed/seed_clinics.ts';

function setup() {
  const store = seedFakeClinics();
  const svc = new ClinicalOpsService(store);
  return { store, svc };
}

test('Signed-out caller reads nothing and cannot mutate anything', () => {
  const { svc } = setup();
  assert.throws(() => svc.getPatient(null, 'pat-a1'), ForbiddenError);
  assert.throws(() => svc.listAllergies(null, 'pat-a1'), ForbiddenError);
  assert.throws(() => svc.getVisit(null, 'visit-a-signed'), ForbiddenError);
  assert.throws(() => svc.readPrivateNote(null, 'pnote-a1'), ForbiddenError);
  assert.throws(() => svc.getPrescription(null, 'rx-a-signed'), ForbiddenError);
  assert.throws(() => svc.getLabResult(null, 'labres-a1'), ForbiddenError);
  assert.throws(() => svc.listAuditLogs(null), ForbiddenError);
});

test('Clinic A cannot read or mutate Clinic B data', () => {
  const { svc } = setup();
  const aDoc = SEED_CALLERS.clinicA.Doctor;
  const aRec = SEED_CALLERS.clinicA.Receptionist;
  const aPharm = SEED_CALLERS.clinicA.Pharmacist;

  assert.throws(() => svc.getPatient(aDoc, 'pat-b1'), ForbiddenError);
  assert.throws(() => svc.getVisit(aDoc, 'visit-b-signed'), ForbiddenError);
  assert.throws(() => svc.getPrescription(aPharm, 'rx-b-signed'), ForbiddenError);
  assert.throws(() => svc.createQueueToken(aRec, 'pat-b1', 'user-b-doc'), ForbiddenError);
});

test('Admin manages staff & audit log, but reads NO clinical data', () => {
  const { svc } = setup();
  const aAdmin = SEED_CALLERS.clinicA.Admin;

  // Allowed: Staff & AuditLog
  assert.equal(svc.listStaff(aAdmin).length, 5);
  assert.ok(svc.listAuditLogs(aAdmin).length >= 1);

  // Refused: all clinical data
  assert.throws(() => svc.listAllergies(aAdmin, 'pat-a1'), ForbiddenError);
  assert.throws(() => svc.getVisit(aAdmin, 'visit-a-signed'), ForbiddenError);
  assert.throws(() => svc.readPrivateNote(aAdmin, 'pnote-a1'), ForbiddenError);
  assert.throws(() => svc.getPrescription(aAdmin, 'rx-a-signed'), ForbiddenError);
  assert.throws(() => svc.getLabResult(aAdmin, 'labres-a1'), ForbiddenError);
  assert.throws(
    () =>
      svc.recordVitals(aAdmin, {
        patientId: 'pat-a1',
        recordedAt: '2026-12-29T10:00:00Z',
      }),
    ForbiddenError,
  );
});

test('Receptionist cannot add allergies or conditions, and cannot read clinical notes', () => {
  const { svc } = setup();
  const aRec = SEED_CALLERS.clinicA.Receptionist;

  assert.throws(
    () =>
      svc.addAllergy(aRec, {
        patientId: 'pat-a1',
        allergen: 'Sulfa',
        type: 'Drug',
        severity: 'Mild',
      }),
    ForbiddenError,
  );
  assert.throws(
    () =>
      svc.addChronicCondition(aRec, {
        patientId: 'pat-a1',
        conditionName: 'Hypertension',
        status: 'Active',
      }),
    ForbiddenError,
  );
  assert.throws(() => svc.getVisit(aRec, 'visit-a-signed'), ForbiddenError);
  assert.throws(() => svc.readPrivateNote(aRec, 'pnote-a1'), ForbiddenError);
  assert.throws(() => svc.getLabResult(aRec, 'labres-a1'), ForbiddenError);
  assert.throws(() => svc.listAuditLogs(aRec), ForbiddenError);
});

test('Nurse records vitals & allergies, sees masked PII, cannot write diagnosis/Rx/privateNote', () => {
  const { svc } = setup();
  const aNurse = SEED_CALLERS.clinicA.Nurse;

  // Allowed: vitals + masked patient (name/age/UHID visible; phone/address/ABHA masked)
  const pat = svc.getPatient(aNurse, 'pat-a1');
  assert.equal(pat.name, 'Test Patient A1');
  assert.equal(pat.uhid, 'TEST-A-001');
  assert.equal(pat.phone, '••••••0001');
  assert.equal(pat.abhaNumber, '••••••0001');

  const vit = svc.recordVitals(aNurse, {
    patientId: 'pat-a1',
    bpSystolic: 120,
    bpDiastolic: 80,
    recordedAt: '2026-12-29T10:00:00Z',
  });
  assert.equal(vit.bpSystolic, 120);

  // Refused: diagnosis, Rx signing, private notes, audit log
  assert.throws(
    () =>
      svc.addDiagnosis(aNurse, {
        visitId: 'visit-a-signed',
        description: 'Viral fever',
        type: 'Provisional',
      }),
    ForbiddenError,
  );
  assert.throws(() => svc.signPrescription(aNurse, 'rx-a-draft-allergic'), ForbiddenError);
  assert.throws(() => svc.readPrivateNote(aNurse, 'pnote-a1'), ForbiddenError);
  assert.throws(() => svc.listAuditLogs(aNurse), ForbiddenError);
});

test('Pharmacist sees finalised Rx, allergies & masked patient, NOT notes or Draft/Superseded Rx', () => {
  const { svc } = setup();
  const aPharm = SEED_CALLERS.clinicA.Pharmacist;

  const pat = svc.getPatient(aPharm, 'pat-a1');
  assert.equal(pat.name, 'Test Patient A1');
  assert.equal(pat.phone, '••••••0001');
  assert.equal(svc.listAllergies(aPharm, 'pat-a1').length, 1);
  assert.equal(svc.getPrescription(aPharm, 'rx-a-signed').status, 'Signed');

  // Refused: Draft Rx, Visit notes, Private notes, Lab results, AuditLog
  assert.throws(() => svc.getPrescription(aPharm, 'rx-a-draft-allergic'), ForbiddenError);
  assert.throws(() => svc.getVisit(aPharm, 'visit-a-signed'), ForbiddenError);
  assert.throws(() => svc.readPrivateNote(aPharm, 'pnote-a1'), ForbiddenError);
  assert.throws(() => svc.getLabResult(aPharm, 'labres-a1'), ForbiddenError);
  assert.throws(() => svc.listAuditLogs(aPharm), ForbiddenError);
});

test('Signed visits cannot be edited; correction creates new version and supersedes old Rx', () => {
  const { svc, store } = setup();
  const aDoc = SEED_CALLERS.clinicA.Doctor;
  const aPharm = SEED_CALLERS.clinicA.Pharmacist;

  assert.throws(
    () => svc.updateVisit(aDoc, 'visit-a-signed', { advice: 'Tamper' }),
    ValidationError,
  );

  const v2 = svc.createVisitCorrection(aDoc, 'visit-a-signed', {
    advice: 'Updated advice',
  });
  assert.equal(v2.version, 2);
  assert.equal(v2.parentVisitId, 'visit-a-signed');
  assert.equal(store.prescriptions.get('rx-a-signed')?.status, 'Superseded');

  // Superseded Rx cannot be dispensed
  assert.throws(
    () =>
      svc.dispenseMedicine(aPharm, 'rx-a-signed', [
        { medicineId: 'med-para', stockBatchId: 'batch-para-valid', quantityDispensed: 2 },
      ]),
    ValidationError,
  );
});

test('Allergy warning at signing: Penicillin allergy warns for Amoxicillin and requires reason', () => {
  const { svc } = setup();
  const aDoc = SEED_CALLERS.clinicA.Doctor;

  assert.throws(
    () => svc.signPrescription(aDoc, 'rx-a-draft-allergic'),
    ValidationError,
  );

  const signed = svc.signPrescription(
    aDoc,
    'rx-a-draft-allergic',
    'Patient tolerated previously per clinical review',
  );
  assert.equal(signed.status, 'Signed');
});

test('Dispensing: atomic, never expired, never > prescribed, partial dispense recorded', () => {
  const { svc, store } = setup();
  const aPharm = SEED_CALLERS.clinicA.Pharmacist;

  // Expired batch rejected
  assert.throws(
    () =>
      svc.dispenseMedicine(
        aPharm,
        'rx-a-signed',
        [{ medicineId: 'med-para', stockBatchId: 'batch-para-expired', quantityDispensed: 5 }],
        new Date('2026-12-29T10:00:00Z'),
      ),
    ValidationError,
  );

  // Partial dispense succeeds and reduces stock
  const disp = svc.dispenseMedicine(
    aPharm,
    'rx-a-signed',
    [{ medicineId: 'med-para', stockBatchId: 'batch-para-valid', quantityDispensed: 4 }],
    new Date('2026-12-29T10:00:00Z'),
  );
  assert.equal(disp.isPartial, true);
  assert.equal(store.stockBatches.get('batch-para-valid')?.quantityOnHand, 16);
  assert.equal(store.prescriptions.get('rx-a-signed')?.dispenseStatus, 'Partial');

  // Cannot dispense more than remaining (6 remaining, trying 7)
  assert.throws(
    () =>
      svc.dispenseMedicine(
        aPharm,
        'rx-a-signed',
        [{ medicineId: 'med-para', stockBatchId: 'batch-para-valid', quantityDispensed: 7 }],
        new Date('2026-12-29T10:00:00Z'),
      ),
    ValidationError,
  );
});

test('Queue rejects duplicate active entry on same IST date; Bill calculates integer paise', () => {
  const { svc } = setup();
  const aRec = SEED_CALLERS.clinicA.Receptionist;

  const q1 = svc.createQueueToken(
    aRec,
    'pat-a1',
    'user-a-doc',
    new Date('2026-12-29T10:00:00Z'),
  );
  assert.equal(q1.tokenNumber, 'T-001');

  assert.throws(
    () =>
      svc.createQueueToken(
        aRec,
        'pat-a1',
        'user-a-doc',
        new Date('2026-12-29T15:00:00Z'),
      ),
    ValidationError,
  );

  const bill = svc.createBill(aRec, 'pat-a1', [
    { description: 'Consultation', qty: 1, unitPricePaise: 50000, discountPaise: 0, gstPct: 0 },
    { description: 'Lab CBC', qty: 1, unitPricePaise: 30000, discountPaise: 5000, gstPct: 0 },
  ]);
  assert.equal(bill.totalPaise, 75000);
  assert.equal(bill.duePaise, 75000);
});
