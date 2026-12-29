// File: amplify/data/models_clinical.ts
// Purpose: Amplify Gen 2 schema definitions for clinical models (Patient, Allergy, Visit, Rx, Lab).

import { a } from '@aws-amplify/backend';

/**
 * Clinical data models.
 * Why: Every model requires `clinicId` for tenant isolation and restricts access
 * so Admin cannot read clinical data and only Doctor can access VisitPrivateNote.
 */
export const clinicalModels = {
  Patient: a
    .model({
      clinicId: a.string().required(),
      uhid: a.string().required(),
      name: a.string().required(),
      dob: a.string(),
      ageYears: a.integer().required(),
      sex: a.enum(['Male', 'Female', 'Other']),
      phone: a.string().required(),
      address: a.string(),
      emergencyContact: a.string(),
      abhaNumber: a.string(),
      dpdpConsentAt: a.datetime(),
    })
    .authorization((allow) => [
      allow.groups(['Doctor', 'Receptionist', 'Nurse', 'Pharmacist']),
    ]),

  Allergy: a
    .model({
      clinicId: a.string().required(),
      patientId: a.id().required(),
      allergen: a.string().required(),
      type: a.enum(['Drug', 'Food', 'Other']),
      severity: a.enum(['Mild', 'Moderate', 'Severe']),
      reaction: a.string(),
      notedDate: a.string(),
      recordedById: a.string().required(),
    })
    .authorization((allow) => [
      allow.groups(['Doctor', 'Nurse']),
      allow.group('Pharmacist').to(['read']),
    ]),

  ChronicCondition: a
    .model({
      clinicId: a.string().required(),
      patientId: a.id().required(),
      conditionName: a.string().required(),
      diagnosedDate: a.string(),
      status: a.enum(['Active', 'Controlled', 'Resolved']),
      notes: a.string(),
    })
    .authorization((allow) => [allow.groups(['Doctor', 'Nurse'])]),

  FamilyHistory: a
    .model({
      clinicId: a.string().required(),
      patientId: a.id().required(),
      relation: a.string().required(),
      condition: a.string().required(),
      notes: a.string(),
    })
    .authorization((allow) => [allow.groups(['Doctor', 'Nurse'])]),

  CurrentMedicine: a
    .model({
      clinicId: a.string().required(),
      patientId: a.id().required(),
      medicineName: a.string().required(),
      dose: a.string(),
      frequency: a.string(),
      startedDate: a.string(),
      isActive: a.boolean().required(),
    })
    .authorization((allow) => [allow.groups(['Doctor', 'Nurse'])]),

  Vitals: a
    .model({
      clinicId: a.string().required(),
      patientId: a.id().required(),
      visitId: a.id(),
      recordedById: a.string().required(),
      bpSystolic: a.integer(),
      bpDiastolic: a.integer(),
      pulseBpm: a.integer(),
      tempF: a.float(),
      spo2Pct: a.integer(),
      weightKg: a.float(),
      heightCm: a.float(),
      bmi: a.float(),
      bloodSugarMgDl: a.float(),
      sugarType: a.enum(['Random', 'Fasting', 'PP']),
      recordedAt: a.datetime().required(),
    })
    .authorization((allow) => [allow.groups(['Doctor', 'Nurse'])]),

  Visit: a
    .model({
      clinicId: a.string().required(),
      patientId: a.id().required(),
      doctorId: a.string().required(),
      queueEntryId: a.id(),
      version: a.integer().required(),
      parentVisitId: a.id(),
      status: a.enum(['Draft', 'Signed', 'Superseded']),
      noteMode: a.enum(['Structured', 'FreeText']),
      chiefComplaint: a.string(),
      onset: a.string(),
      duration: a.string(),
      severity: a.string(),
      aggravatingFactors: a.string(),
      relievingFactors: a.string(),
      examinationNotes: a.string(),
      advice: a.string(),
      followUpDate: a.string(),
      signedAt: a.datetime(),
      signedById: a.string(),
    })
    .authorization((allow) => [
      allow.group('Doctor'),
      allow.group('Nurse').to(['read']),
    ]),

  // Separate Doctor-only model so private notes can never leak to other roles or prints.
  VisitPrivateNote: a
    .model({
      clinicId: a.string().required(),
      visitId: a.id().required(),
      doctorId: a.string().required(),
      noteText: a.string().required(),
    })
    .authorization((allow) => [allow.group('Doctor')]),

  Diagnosis: a
    .model({
      clinicId: a.string().required(),
      visitId: a.id().required(),
      description: a.string().required(),
      icd10Code: a.string(),
      type: a.enum(['Provisional', 'Final']),
    })
    .authorization((allow) => [
      allow.group('Doctor'),
      allow.group('Nurse').to(['read']),
    ]),

  Prescription: a
    .model({
      clinicId: a.string().required(),
      visitId: a.id().required(),
      patientId: a.id().required(),
      doctorId: a.string().required(),
      status: a.enum(['Draft', 'Signed', 'Superseded']),
      dispenseStatus: a.enum(['Pending', 'Partial', 'Dispensed']),
      signedAt: a.datetime(),
      allergyOverrideReason: a.string(),
      itemsJson: a.json().required(),
    })
    .authorization((allow) => [
      allow.group('Doctor'),
      allow.groups(['Receptionist', 'Nurse', 'Pharmacist']).to(['read']),
    ]),

  PrescriptionTemplate: a
    .model({
      clinicId: a.string().required(),
      doctorId: a.string().required(),
      name: a.string().required(),
      isFavourite: a.boolean().required(),
      advice: a.string(),
      itemsJson: a.json().required(),
    })
    .authorization((allow) => [allow.group('Doctor')]),

  LabOrder: a
    .model({
      clinicId: a.string().required(),
      visitId: a.id().required(),
      patientId: a.id().required(),
      orderedById: a.string().required(),
      testName: a.string().required(),
      category: a.enum(['Pathology', 'Radiology', 'Other']),
      priority: a.enum(['Routine', 'Urgent']),
      notes: a.string(),
      status: a.enum(['Ordered', 'SampleCollected', 'Completed', 'Cancelled']),
    })
    .authorization((allow) => [
      allow.group('Doctor'),
      allow.group('Nurse').to(['read', 'update']),
      allow.group('Receptionist').to(['read']),
    ]),

  LabResult: a
    .model({
      clinicId: a.string().required(),
      labOrderId: a.id().required(),
      patientId: a.id().required(),
      testName: a.string().required(),
      valueText: a.string().required(),
      valueNumeric: a.float(),
      unit: a.string(),
      referenceRange: a.string(),
      abnormalFlag: a.enum(['Normal', 'Low', 'High', 'Critical']),
      reportS3Key: a.string(),
      resultDate: a.datetime().required(),
      uploadedById: a.string().required(),
    })
    .authorization((allow) => [
      allow.group('Doctor'),
      allow.group('Nurse').to(['read', 'create']),
    ]),
};
