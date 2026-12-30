// File: amplify/tests/chronic_vaccine_security.test.ts
// Purpose: Unit, RBAC, DPDP masking, Doctor approval, overdue calculation, and no-invented-schedule tests.

import assert from 'node:assert/strict';
import test from 'node:test';

import { computeFollowUpTiming } from '../functions/clinical-ops/chronic_vaccine_validation.ts';
import {
  type CareDocClient,
  handleChronicOperation,
} from '../functions/clinical-ops/dynamo_chronic.ts';
import { handleVaccineOperation } from '../functions/clinical-ops/dynamo_vaccines.ts';
import {
  type CallerContext,
  ForbiddenError,
  ValidationError,
} from '../functions/clinical-ops/types.ts';

class CareMockDynamo implements CareDocClient {
  readonly tables: Record<string, Map<string, Record<string, unknown>>> = {
    TABLE_PATIENT: new Map(),
    TABLE_VITALS: new Map(),
    TABLE_LAB_RESULT: new Map(),
    TABLE_STAFF: new Map(),
    TABLE_CHRONIC_FOLLOW_UP: new Map(),
    TABLE_CLINIC_VACCINE_SCHEDULE: new Map(),
    TABLE_PATIENT_VACCINATION: new Map(),
  };

  constructor() {
    for (const key of Object.keys(this.tables)) {
      process.env[key] = key;
    }
  }

  private tbl(cmd: { input?: Record<string, unknown> }): string {
    return String(cmd.input?.TableName ?? '');
  }

  async send(command: unknown): Promise<{
    Item?: Record<string, unknown>;
    Items?: Array<Record<string, unknown>>;
  }> {
    const cmd = command as { constructor: { name: string }; input: Record<string, unknown> };
    const name = cmd.constructor.name;

    if (name === 'GetCommand') {
      const map = this.tables[this.tbl(cmd)];
      const id = String((cmd.input.Key as Record<string, unknown>).id);
      const item = map.get(id);
      return { Item: item ? structuredClone(item) : undefined };
    }

    if (name === 'PutCommand') {
      const map = this.tables[this.tbl(cmd)];
      const item = structuredClone(cmd.input.Item as Record<string, unknown>);
      map.set(String(item.id), item);
      return {};
    }

    if (name === 'ScanCommand') {
      const map = this.tables[this.tbl(cmd)];
      const vals = (cmd.input.ExpressionAttributeValues ?? {}) as Record<string, unknown>;
      const items = [...map.values()].filter((row) => {
        if (vals[':c'] && row.clinicId !== vals[':c']) return false;
        if (vals[':p'] && row.patientId !== vals[':p']) return false;
        if (vals[':pg'] && row.program !== vals[':pg']) return false;
        if (vals[':doc'] && row.role !== vals[':doc']) return false;
        return true;
      });
      return { Items: items.map((x) => structuredClone(x)) };
    }
    return {};
  }
}

const docA: CallerContext = { userId: 'doc-a', clinicId: 'clinic-a', role: 'Doctor' };
const nurseA: CallerContext = { userId: 'nurse-a', clinicId: 'clinic-a', role: 'Nurse' };
const adminA: CallerContext = { userId: 'adm', clinicId: 'VEAYOS', role: 'Admin' };
const recA: CallerContext = { userId: 'rec-a', clinicId: 'clinic-a', role: 'Receptionist' };
const pharmA: CallerContext = { userId: 'pharm-a', clinicId: 'clinic-a', role: 'Pharmacist' };
const docB: CallerContext = { userId: 'doc-b', clinicId: 'clinic-b', role: 'Doctor' };

function seedPatientAndReadings(db: CareMockDynamo) {
  db.tables.TABLE_STAFF.set('st-doc-a', {
    id: 'st-doc-a',
    clinicId: 'clinic-a',
    authUserId: 'doc-a',
    name: 'Dr. Kavita Test',
    role: 'Doctor',
    isActive: true,
  });
  db.tables.TABLE_PATIENT.set('pat-a', {
    id: 'pat-a',
    clinicId: 'clinic-a',
    uhid: 'UHID-CARE-1',
    name: 'Meera Test',
    ageYears: 54,
    sex: 'Female',
    phone: '9876504321',
    abhaNumber: '91-1111-2222-3333',
  });
  db.tables.TABLE_PATIENT.set('pat-b', {
    id: 'pat-b',
    clinicId: 'clinic-b',
    uhid: 'UHID-B-1',
    name: 'Clinic B Pat',
    ageYears: 60,
    sex: 'Male',
    phone: '9999900001',
  });
  db.tables.TABLE_VITALS.set('v-1', {
    id: 'v-1',
    clinicId: 'clinic-a',
    patientId: 'pat-a',
    bpSystolic: 148,
    bpDiastolic: 92,
    bloodSugarMgDl: 184,
    sugarType: 'Fasting',
    recordedAt: '2026-12-01T09:00:00Z',
  });
  db.tables.TABLE_VITALS.set('v-2', {
    id: 'v-2',
    clinicId: 'clinic-a',
    patientId: 'pat-a',
    bpSystolic: 136,
    bpDiastolic: 84,
    bloodSugarMgDl: 152,
    sugarType: 'Fasting',
    recordedAt: '2026-12-28T09:00:00Z',
  });
}

test('Diabetes/BP follow-up RBAC, DPDP masking, Doctor-only targetNote, and overdue calculation', async () => {
  const db = new CareMockDynamo();
  seedPatientAndReadings(db);

  for (const denied of [adminA, recA, pharmA, docB]) {
    await assert.rejects(
      () =>
        handleChronicOperation(
          denied,
          'saveChronicFollowUpPlan',
          { payloadJson: JSON.stringify({ patientId: 'pat-a', program: 'Both', nextReviewDate: '2026-12-01' }) },
          db,
        ),
      ForbiddenError,
    );
    await assert.rejects(
      () => handleChronicOperation(denied, 'getChronicCarePatientSummary', { patientId: 'pat-a' }, db),
      ForbiddenError,
    );
  }

  // Nurse cannot write clinical targetNote
  await assert.rejects(
    () =>
      handleChronicOperation(
        nurseA,
        'saveChronicFollowUpPlan',
        { payloadJson: JSON.stringify({ patientId: 'pat-a', program: 'Diabetes', nextReviewDate: '2026-12-01', targetNote: 'HbA1c < 7%' }) },
        db,
      ),
    ForbiddenError,
  );

  // Doctor saves overdue plan with explicit targetNote (never pre-seeded)
  const plan = (await handleChronicOperation(
    docA,
    'saveChronicFollowUpPlan',
    {
      payloadJson: JSON.stringify({
        patientId: 'pat-a',
        program: 'Both',
        nextReviewDate: '2020-01-01',
        targetNote: 'Follow up after 3 months',
      }),
    },
    db,
  )) as Record<string, unknown>;
  assert.equal(plan.isOverdue, true);
  assert.equal(plan.dueBucket, 'Overdue');
  assert.ok(Number(plan.daysOverdue) > 100);

  // Nurse can update nextReviewDate without overwriting Doctor's targetNote, and gets masked phone
  const updatedByNurse = (await handleChronicOperation(
    nurseA,
    'saveChronicFollowUpPlan',
    {
      payloadJson: JSON.stringify({
        planId: plan.id,
        patientId: 'pat-a',
        program: 'Both',
        nextReviewDate: '2020-01-05',
      }),
    },
    db,
  )) as Record<string, unknown>;
  assert.equal(updatedByNurse.targetNote, 'Follow up after 3 months');

  const nurseSummary = (await handleChronicOperation(
    nurseA,
    'getChronicCarePatientSummary',
    { patientId: 'pat-a' },
    db,
  )) as { patient: Record<string, unknown>; vitals: Array<Record<string, unknown>> };
  assert.equal(nurseSummary.patient.name, 'Meera Test');
  assert.equal(nurseSummary.patient.phone, '••••••4321');
  assert.equal(nurseSummary.vitals.length, 2);

  const overdueList = (await handleChronicOperation(
    nurseA,
    'listChronicOverdueFollowUps',
    { program: 'Diabetes', filter: 'Overdue' },
    db,
  )) as Array<Record<string, unknown>>;
  assert.equal(overdueList.length, 1);
  assert.equal(overdueList[0].patientPhoneMasked, '••••••4321');
  assert.equal(overdueList[0].latestBp, '136/84 mmHg');

  const dayTiming = computeFollowUpTiming('Active', '2026-12-20', '2026-12-30');
  assert.deepEqual(dayTiming, { isOverdue: true, daysOverdue: 10, dueBucket: 'Overdue' });
});

test('Clinic vaccine schedule starts empty, requires Doctor approval, resets Draft on edit, and enforces dates', async () => {
  const db = new CareMockDynamo();
  seedPatientAndReadings(db);

  // Never pre-seeded
  const emptySchedule = (await handleVaccineOperation(
    nurseA,
    'listClinicVaccineSchedule',
    {},
    db,
  )) as Array<Record<string, unknown>>;
  assert.equal(emptySchedule.length, 0);

  // RBAC check
  for (const denied of [adminA, recA, pharmA]) {
    await assert.rejects(
      () =>
        handleVaccineOperation(
          denied,
          'saveClinicVaccineScheduleItem',
          { payloadJson: JSON.stringify({ vaccineName: 'TestVax', doseLabel: 'Dose 1' }) },
          db,
        ),
      ForbiddenError,
    );
  }

  // Nurse saves schedule -> must be Draft
  const draft = (await handleVaccineOperation(
    nurseA,
    'saveClinicVaccineScheduleItem',
    { payloadJson: JSON.stringify({ vaccineName: 'Tdap TEST', doseLabel: 'Booster', scheduleNote: 'Clinic custom row' }) },
    db,
  )) as Record<string, unknown>;
  assert.equal(draft.status, 'Draft');
  assert.equal(draft.version, 1);

  // Cannot assign unapproved Draft row to patient
  await assert.rejects(
    () =>
      handleVaccineOperation(
        nurseA,
        'recordPatientVaccination',
        { payloadJson: JSON.stringify({ patientId: 'pat-a', scheduleItemId: draft.id, dueDate: '2026-12-15' }) },
        db,
      ),
    ValidationError,
  );

  // Nurse & Clinic B Doctor cannot approve
  await assert.rejects(
    () => handleVaccineOperation(nurseA, 'approveClinicVaccineScheduleItem', { scheduleId: draft.id, decision: 'Approved' }, db),
    ForbiddenError,
  );
  await assert.rejects(
    () => handleVaccineOperation(docB, 'approveClinicVaccineScheduleItem', { scheduleId: draft.id, decision: 'Approved' }, db),
    ForbiddenError,
  );

  // Clinic A Doctor approves
  const approved = (await handleVaccineOperation(
    docA,
    'approveClinicVaccineScheduleItem',
    { scheduleId: draft.id, decision: 'Approved' },
    db,
  )) as Record<string, unknown>;
  assert.equal(approved.status, 'Approved');
  assert.equal(approved.approvedByName, 'Dr. Kavita Test');

  // Assigning future givenDate is rejected
  await assert.rejects(
    () =>
      handleVaccineOperation(
        nurseA,
        'recordPatientVaccination',
        { payloadJson: JSON.stringify({ patientId: 'pat-a', scheduleItemId: draft.id, dueDate: '2026-12-15', givenDate: '2099-01-01' }) },
        db,
      ),
    ValidationError,
  );

  // Assign overdue vaccine then mark Given
  const dueRec = (await handleVaccineOperation(
    nurseA,
    'recordPatientVaccination',
    { payloadJson: JSON.stringify({ patientId: 'pat-a', scheduleItemId: draft.id, dueDate: '2020-02-01' }) },
    db,
  )) as Record<string, unknown>;
  assert.equal(dueRec.computedStatus, 'Overdue');
  assert.equal(dueRec.vaccineName, 'Tdap TEST');

  const givenRec = (await handleVaccineOperation(
    nurseA,
    'recordPatientVaccination',
    {
      payloadJson: JSON.stringify({
        vaccinationId: dueRec.id,
        patientId: 'pat-a',
        dueDate: '2020-02-01',
        givenDate: '2026-12-29',
        lotOrBatch: 'LOT-T1',
      }),
    },
    db,
  )) as Record<string, unknown>;
  assert.equal(givenRec.computedStatus, 'Given');

  const vaxList = (await handleVaccineOperation(
    nurseA,
    'listClinicPatientVaccinations',
    { patientId: 'pat-a' },
    db,
  )) as Array<Record<string, unknown>>;
  assert.equal(vaxList.length, 1);
  assert.equal(vaxList[0].computedStatus, 'Given');

  // Editing an Approved schedule item resets it to Draft requiring re-approval
  const edited = (await handleVaccineOperation(
    nurseA,
    'saveClinicVaccineScheduleItem',
    {
      payloadJson: JSON.stringify({
        scheduleId: draft.id,
        vaccineName: 'Tdap TEST',
        doseLabel: 'Booster v2',
      }),
    },
    db,
  )) as Record<string, unknown>;
  assert.equal(edited.status, 'Draft');
  assert.equal(edited.version, 2);
  assert.equal(edited.approvedById, null);
});
