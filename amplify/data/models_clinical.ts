// File: amplify/data/models_clinical.ts
// Purpose: Amplify Gen 2 schema definitions for clinical models (access enforced via clinicalOpsHandler).

import { a } from '@aws-amplify/backend';

/**
 * Clinical data models.
 * Why: Raw auto-generated CRUD is disabled (no client `allow.groups`) so every read/write
 * goes through `clinicalOpsHandler` where `clinicId` isolation, DPDP masking,
 * signed-visit immutability, and role rules are enforced on the server.
 */
export const clinicalModels = {
  Patient: a.model({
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
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Allergy: a.model({
    clinicId: a.string().required(),
    patientId: a.id().required(),
    allergen: a.string().required(),
    type: a.enum(['Drug', 'Food', 'Other']),
    severity: a.enum(['Mild', 'Moderate', 'Severe']),
    reaction: a.string(),
    notedDate: a.string(),
    recordedById: a.string().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  ChronicCondition: a.model({
    clinicId: a.string().required(),
    patientId: a.id().required(),
    conditionName: a.string().required(),
    diagnosedDate: a.string(),
    status: a.enum(['Active', 'Controlled', 'Resolved']),
    notes: a.string(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  FamilyHistory: a.model({
    clinicId: a.string().required(),
    patientId: a.id().required(),
    relation: a.string().required(),
    condition: a.string().required(),
    notes: a.string(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  CurrentMedicine: a.model({
    clinicId: a.string().required(),
    patientId: a.id().required(),
    medicineName: a.string().required(),
    dose: a.string(),
    frequency: a.string(),
    startedDate: a.string(),
    isActive: a.boolean().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Vitals: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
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
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  PastHistory: a
    .model({
      clinicId: a.string().required(),
      patientId: a.id().required(),
      category: a.enum(['PastIllness', 'Surgery', 'Hospitalization', 'Other']),
      description: a.string().required(),
      yearOrDate: a.string(),
      notes: a.string(),
    })
    .authorization((allow) => [allow.group('__ServerOnly__')]),

  Visit: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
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
    historyNotes: a.string(),
    examinationNotes: a.string(),
    advice: a.string(),
    followUpDate: a.string(),
    signedAt: a.datetime(),
    signedById: a.string(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  // Separate Doctor-only model so private notes can never leak to other roles or prints.
  VisitPrivateNote: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    visitId: a.id().required(),
    doctorId: a.string().required(),
    noteText: a.string().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Diagnosis: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    visitId: a.id().required(),
    description: a.string().required(),
    icd10Code: a.string(),
    type: a.enum(['Provisional', 'Final']),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Prescription: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    visitId: a.id().required(),
    patientId: a.id().required(),
    doctorId: a.string().required(),
    status: a.enum(['Draft', 'Signed', 'Superseded']),
    dispenseStatus: a.enum(['Pending', 'Partial', 'Dispensed']),
    signedAt: a.datetime(),
    allergyOverrideReason: a.string(),
    itemsJson: a.json().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  PrescriptionTemplate: a.model({
    clinicId: a.string().required(),
    doctorId: a.string().required(),
    name: a.string().required(),
    isFavourite: a.boolean().required(),
    advice: a.string(),
    itemsJson: a.json().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  LabOrder: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    visitId: a.id().required(),
    patientId: a.id().required(),
    orderedById: a.string().required(),
    testName: a.string().required(),
    category: a.enum(['Pathology', 'Radiology', 'Other']),
    priority: a.enum(['Routine', 'Urgent']),
    notes: a.string(),
    status: a.enum(['Ordered', 'SampleCollected', 'Completed', 'Cancelled']),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  LabResult: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    labOrderId: a.id().required(),
    patientId: a.id().required(),
    testName: a.string().required(),
    valueText: a.string().required(),
    valueNumeric: a.float(),
    unit: a.string(),
    referenceRange: a.string(),
    referenceLow: a.float(),
    referenceHigh: a.float(),
    abnormalFlag: a.enum(['NotSpecified', 'Normal', 'Low', 'High', 'Critical']),
    reportS3Key: a.string(),
    resultDate: a.datetime().required(),
    uploadedById: a.string().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  ChronicFollowUpPlan: a.model({
    clinicId: a.string().required(),
    patientId: a.id().required(),
    program: a.enum(['Diabetes', 'BP', 'Both']),
    nextReviewDate: a.string().required(),
    lastReviewedAt: a.string(),
    targetNote: a.string(),
    notes: a.string(),
    status: a.enum(['Active', 'Paused', 'Completed']),
    recordedById: a.string().required(),
    updatedById: a.string().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  // Editable clinic vaccination schedule rows that require Doctor approval before patient assignment.
  ClinicVaccineSchedule: a.model({
    clinicId: a.string().required(),
    vaccineName: a.string().required(),
    doseLabel: a.string().required(),
    scheduleNote: a.string(),
    sortOrder: a.integer(),
    status: a.enum(['Draft', 'Approved', 'Archived']),
    version: a.integer().required(),
    editedById: a.string().required(),
    editedAt: a.datetime().required(),
    approvedById: a.string(),
    approvedByName: a.string(),
    approvedAt: a.datetime(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  PatientVaccination: a.model({
    clinicId: a.string().required(),
    patientId: a.id().required(),
    scheduleItemId: a.id().required(),
    vaccineName: a.string().required(),
    doseLabel: a.string().required(),
    dueDate: a.string().required(),
    givenDate: a.string(),
    lotOrBatch: a.string(),
    notes: a.string(),
    recordedById: a.string().required(),
    administeredById: a.string(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  // Doctor-editable templates for Medical Certificates, Fitness Certificates, and Referral Letters.
  DocumentTemplate: a.model({
    clinicId: a.string().required(),
    docType: a.enum(['MedicalCertificate', 'FitnessCertificate', 'ReferralLetter']),
    name: a.string().required(),
    titleText: a.string().required(),
    bodyTemplate: a.string().required(),
    isActive: a.boolean().required(),
    editedById: a.string().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  // Signed clinical certificates/referrals are immutable; corrections create a new version via TransactWrite.
  ClinicalDocument: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    patientId: a.id().required(),
    visitId: a.id().required(),
    templateId: a.id(),
    docType: a.enum(['MedicalCertificate', 'FitnessCertificate', 'ReferralLetter']),
    version: a.integer().required(),
    parentDocumentId: a.id(),
    status: a.enum(['Draft', 'Signed', 'Superseded']),
    title: a.string().required(),
    bodyText: a.string().required(),
    diagnosisSummary: a.string(),
    restDays: a.integer(),
    unfitFrom: a.string(),
    unfitTo: a.string(),
    fitFrom: a.string(),
    referredTo: a.string(),
    referralReason: a.string(),
    doctorId: a.string().required(),
    doctorName: a.string(),
    doctorRegNumber: a.string(),
    signatureLabel: a.string(),
    signedAt: a.datetime(),
    signedById: a.string(),
    correctionReason: a.string(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),
};
