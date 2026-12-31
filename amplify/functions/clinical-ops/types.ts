// File: amplify/functions/clinical-ops/types.ts
// Purpose: Shared domain types, roles, caller identity, and error classes for clinical ops.

/** Supported roles enforced by Cognito groups and server checks.
 * PlatformAdmin = global VEAYOS operator (zero clinical/patient data).
 * Doctor = clinic practitioner who also owns clinic Admin operations for own clinicId only.
 */
export type Role =
  | 'PlatformAdmin'
  | 'Doctor'
  | 'Receptionist'
  | 'Pharmacist';

/** Verified identity extracted strictly from Cognito token claims and server Staff lookup. */
export interface CallerContext {
  userId: string;
  clinicId: string;
  role: Role;
  staffId?: string;
}

/** Error thrown when an unauthenticated or unauthorized action is attempted. */
export class ForbiddenError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ForbiddenError';
  }
}

/** Error thrown when server-side business or clinical validation fails. */
export class ValidationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ValidationError';
  }
}

export interface ClinicRecord {
  id: string;
  clinicId: string;
  name: string;
  module?: string;
  address?: string;
  phone?: string;
  opdTimings?: string;
  gstin?: string;
  gstRatePct?: number;
  defaultConsultFeePaise: number;
  queueOwnershipMode?: 'ReceptionLed' | 'DoctorLed';
  billingStatus?: 'Paid' | 'Trial' | 'Overdue' | 'Suspended';
  suspensionReason?: string;
  diagnosisPresetsJson?: string;
  procedurePresetsJson?: string;
  onboardingKey?: string;
  isActive: boolean;
}

export interface StaffRecord {
  id: string;
  clinicId: string;
  authUserId: string;
  name: string;
  email: string;
  phone?: string;
  role: Role;
  qualification?: string;
  regNumber?: string;
  hasSeenWelcome?: boolean;
  dashboardLayout?: string;
  dashboardPeriod?: string;
  onboardingKey?: string;
  isActive: boolean;
}

export interface PatientRecord {
  id: string;
  clinicId: string;
  uhid: string;
  name: string;
  ageYears: number;
  sex: 'Male' | 'Female' | 'Other';
  phone: string;
  address?: string;
  emergencyContact?: string;
  abhaNumber?: string;
  dpdpConsentAt?: string;
}

export interface AllergyRecord {
  id: string;
  clinicId: string;
  patientId: string;
  allergen: string;
  type: 'Drug' | 'Food' | 'Other';
  severity: 'Mild' | 'Moderate' | 'Severe';
  recordedById: string;
}

export interface ChronicConditionRecord {
  id: string;
  clinicId: string;
  patientId: string;
  conditionName: string;
  status: 'Active' | 'Controlled' | 'Resolved';
}

export interface QueueEntryRecord {
  id: string;
  clinicId: string;
  patientId: string;
  doctorId: string;
  tokenNumber: string;
  queueDate: string;
  status: 'Waiting' | 'InConsult' | 'Done' | 'NoShow';
}

export interface VitalsRecord {
  id: string;
  clinicId: string;
  patientId: string;
  visitId?: string;
  recordedById: string;
  bpSystolic?: number;
  bpDiastolic?: number;
  pulseBpm?: number;
  tempF?: number;
  spo2Pct?: number;
  recordedAt: string;
}

export interface VisitRecord {
  id: string;
  clinicId: string;
  branchId?: string;
  patientId: string;
  doctorId: string;
  version: number;
  parentVisitId?: string;
  status: 'Draft' | 'Signed' | 'Superseded';
  chiefComplaint?: string;
  historyNotes?: string;
  examinationNotes?: string;
  advice?: string;
  signedAt?: string;
}

export interface VisitPrivateNoteRecord {
  id: string;
  clinicId: string;
  visitId: string;
  doctorId: string;
  noteText: string;
}

export interface DiagnosisRecord {
  id: string;
  clinicId: string;
  visitId: string;
  description: string;
  icd10Code?: string;
  type: 'Provisional' | 'Final';
}

export interface MedicineRecord {
  id: string;
  clinicId: string;
  genericName: string;
  brandName: string;
  drugClass: string;
  form?: string;
  strength?: string;
  unit?: string;
  isActive?: boolean;
}

export interface PrescriptionItem {
  medicineId: string;
  medicineName: string;
  genericName: string;
  drugClass: string;
  dose: string;
  frequency: string;
  durationDays: number;
  quantity: number;
  dispensedQuantity: number;
}

export interface PrescriptionRecord {
  id: string;
  clinicId: string;
  branchId?: string;
  visitId: string;
  patientId: string;
  doctorId: string;
  status: 'Draft' | 'Signed' | 'Superseded';
  dispenseStatus: 'Pending' | 'Partial' | 'Dispensed';
  allergyOverrideReason?: string;
  letterheadId?: string | null;
  letterheadVersion?: number | null;
  items: PrescriptionItem[];
  signedAt?: string;
}

export interface LabOrderRecord {
  id: string;
  clinicId: string;
  branchId?: string;
  visitId: string;
  patientId: string;
  orderedById: string;
  testName: string;
  category?: 'Pathology' | 'Radiology' | 'Other';
  priority?: 'Routine' | 'Urgent';
  notes?: string;
  status: 'Ordered' | 'SampleCollected' | 'Completed' | 'Cancelled';
  createdAt?: string;
  updatedAt?: string;
}

export type LabAbnormalFlag =
  | 'NotSpecified'
  | 'Normal'
  | 'Low'
  | 'High'
  | 'Critical';

export interface LabResultRecord {
  id: string;
  clinicId: string;
  branchId?: string;
  labOrderId: string;
  patientId: string;
  testName: string;
  valueText: string;
  valueNumeric?: number;
  unit?: string;
  referenceRange?: string;
  referenceLow?: number;
  referenceHigh?: number;
  abnormalFlag: LabAbnormalFlag;
  reportS3Key?: string;
  resultDate?: string;
  uploadedById: string;
  createdAt?: string;
  updatedAt?: string;
}

export type LabImportMatchStatus =
  | 'Matched'
  | 'Unmatched'
  | 'Ambiguous'
  | 'Resolved'
  | 'Rejected';

export interface LabImportRowRecord {
  id: string;
  clinicId: string;
  branchId?: string;
  partnerCode: string;
  importFormat: string;
  externalResultId: string;
  patientUhidHint?: string;
  patientNameHint?: string;
  requestedOrderId?: string;
  testName: string;
  valueText: string;
  valueNumeric?: number;
  unit?: string;
  referenceRange?: string;
  referenceLow?: number;
  referenceHigh?: number;
  abnormalFlag: LabAbnormalFlag;
  resultDate: string;
  matchStatus: LabImportMatchStatus;
  matchReason?: string;
  matchedOrderId?: string;
  matchedPatientId?: string;
  labResultId?: string;
  importedById: string;
  reviewedById?: string;
  reviewedAt?: string;
  createdAt?: string;
  updatedAt?: string;
}

export interface StockBatchRecord {
  id: string;
  clinicId: string;
  branchId?: string;
  medicineId: string;
  batchNumber: string;
  expiryDate: string;
  quantityOnHand: number;
  lowStockThreshold?: number;
  mrpPaise: number;
  purchasePricePaise?: number;
  supplierId?: string;
  supplierName?: string;
  createdAt?: string;
  updatedAt?: string;
}

export interface DispenseRecord {
  id: string;
  clinicId: string;
  prescriptionId: string;
  patientId: string;
  pharmacistId: string;
  dispensedAt: string;
  isPartial: boolean;
  items: Array<{
    medicineId: string;
    stockBatchId: string;
    batchNumber?: string;
    quantityDispensed: number;
    unitPricePaise?: number;
  }>;
}

export interface BillLineItem {
  description: string;
  qty: number;
  unitPricePaise: number;
  discountPaise: number;
  gstPct: number;
}

export interface BillRecord {
  id: string;
  clinicId: string;
  patientId: string;
  totalPaise: number;
  paidPaise: number;
  refundedPaise: number;
  duePaise: number;
  status: 'Unpaid' | 'Partial' | 'Paid' | 'Refunded';
  items: BillLineItem[];
}

export interface AuditLogRecord {
  id: string;
  clinicId: string;
  branchId?: string;
  actorId: string;
  actorRole: string;
  action: string;
  resourceType: string;
  resourceId: string;
  outcome: 'Allowed' | 'Denied';
  summary: string;
  timestamp: string;
}

export interface ChronicFollowUpPlanRecord {
  id: string;
  clinicId: string;
  patientId: string;
  program: 'Diabetes' | 'BP' | 'Both';
  nextReviewDate: string;
  lastReviewedAt?: string;
  targetNote?: string;
  notes?: string;
  status: 'Active' | 'Paused' | 'Completed';
  recordedById: string;
  updatedById: string;
  createdAt?: string;
  updatedAt?: string;
}

export interface ClinicVaccineScheduleRecord {
  id: string;
  clinicId: string;
  vaccineName: string;
  doseLabel: string;
  scheduleNote?: string;
  sortOrder?: number;
  status: 'Draft' | 'Approved' | 'Archived';
  version: number;
  editedById: string;
  editedAt: string;
  approvedById?: string | null;
  approvedByName?: string | null;
  approvedAt?: string | null;
  createdAt?: string;
  updatedAt?: string;
}

export interface PatientVaccinationRecord {
  id: string;
  clinicId: string;
  patientId: string;
  scheduleItemId: string;
  vaccineName: string;
  doseLabel: string;
  dueDate: string;
  givenDate?: string;
  lotOrBatch?: string;
  notes?: string;
  recordedById: string;
  administeredById?: string;
  createdAt?: string;
  updatedAt?: string;
}

export type ClinicalDocType =
  | 'MedicalCertificate'
  | 'FitnessCertificate'
  | 'ReferralLetter';

export interface DocumentTemplateRecord {
  id: string;
  clinicId: string;
  docType: ClinicalDocType;
  name: string;
  titleText: string;
  bodyTemplate: string;
  isActive: boolean;
  editedById: string;
  createdAt?: string;
  updatedAt?: string;
}

export interface ClinicalDocumentRecord {
  id: string;
  clinicId: string;
  branchId?: string;
  patientId: string;
  visitId: string;
  templateId?: string | null;
  docType: ClinicalDocType;
  version: number;
  parentDocumentId?: string | null;
  status: 'Draft' | 'Signed' | 'Superseded';
  title: string;
  bodyText: string;
  diagnosisSummary?: string | null;
  restDays?: number | null;
  unfitFrom?: string | null;
  unfitTo?: string | null;
  fitFrom?: string | null;
  referredTo?: string | null;
  referralReason?: string | null;
  doctorId: string;
  doctorName?: string | null;
  doctorRegNumber?: string | null;
  signatureLabel?: string | null;
  signedAt?: string | null;
  signedById?: string | null;
  correctionReason?: string | null;
  letterheadId?: string | null;
  letterheadVersion?: number | null;
  createdAt?: string;
  updatedAt?: string;
}

export type ClinicLetterheadStatus = 'Awaiting' | 'Approved' | 'Archived';

export interface ClinicLetterheadRecord {
  id: string;
  clinicId: string;
  version: number;
  status: ClinicLetterheadStatus;
  s3Key: string;
  fileName: string;
  contentType: string;
  fileSizeBytes: number;
  headerMm: number;
  footerMm: number;
  leftMm: number;
  rightMm: number;
  uploadedById: string;
  approvedById?: string | null;
  approvedByName?: string | null;
  approvedAt?: string | null;
  createdAt?: string;
  updatedAt?: string;
}

export interface LetterheadPrintAsset {
  letterheadId: string;
  version: number;
  status: ClinicLetterheadStatus;
  s3Key: string;
  contentType: string;
  headerMm: number;
  footerMm: number;
  leftMm: number;
  rightMm: number;
  imageUrl: string | null;
}
