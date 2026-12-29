// File: amplify/functions/clinical-ops/store.ts
// Purpose: Data store abstraction and in-memory implementation for clinical ops & tests.

import type {
  AllergyRecord,
  AuditLogRecord,
  BillRecord,
  ChronicConditionRecord,
  ClinicRecord,
  DiagnosisRecord,
  DispenseRecord,
  LabOrderRecord,
  LabResultRecord,
  MedicineRecord,
  PatientRecord,
  PrescriptionRecord,
  QueueEntryRecord,
  StaffRecord,
  StockBatchRecord,
  VisitPrivateNoteRecord,
  VisitRecord,
  VitalsRecord,
} from './types.ts';

/** In-memory data store mirroring the Amplify DynamoDB tables for fast, isolated testing. */
export class InMemoryClinicalStore {
  readonly clinics = new Map<string, ClinicRecord>();
  readonly staff = new Map<string, StaffRecord>();
  readonly patients = new Map<string, PatientRecord>();
  readonly allergies = new Map<string, AllergyRecord>();
  readonly chronicConditions = new Map<string, ChronicConditionRecord>();
  readonly queueEntries = new Map<string, QueueEntryRecord>();
  readonly vitals = new Map<string, VitalsRecord>();
  readonly visits = new Map<string, VisitRecord>();
  readonly privateNotes = new Map<string, VisitPrivateNoteRecord>();
  readonly diagnoses = new Map<string, DiagnosisRecord>();
  readonly medicines = new Map<string, MedicineRecord>();
  readonly prescriptions = new Map<string, PrescriptionRecord>();
  readonly labOrders = new Map<string, LabOrderRecord>();
  readonly labResults = new Map<string, LabResultRecord>();
  readonly stockBatches = new Map<string, StockBatchRecord>();
  readonly dispenses = new Map<string, DispenseRecord>();
  readonly bills = new Map<string, BillRecord>();
  readonly auditLogs: AuditLogRecord[] = [];
}
