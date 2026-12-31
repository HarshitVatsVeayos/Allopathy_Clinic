// File: amplify/functions/clinical-ops/service.ts
// Purpose: Server-enforced clinical & operational service enforcing roles, clinicId, and audit logs.

import { buildAuditEntry } from './audit.ts';
import {
  maskPatientForRole,
  requireAuth,
  requireRole,
  requireSameClinic,
} from './authz.ts';
import {
  VALID_LAB_ORDER_STATUSES,
  validateLabOrderInput,
  validateLabResultInput,
  validateLabUploadRequest,
} from './lab_validation.ts';
import type { InMemoryClinicalStore } from './store.ts';
import {
  type AllergyRecord,
  type AuditLogRecord,
  type BillLineItem,
  type BillRecord,
  type CallerContext,
  type ChronicConditionRecord,
  type DiagnosisRecord,
  type DispenseRecord,
  ForbiddenError,
  type LabOrderRecord,
  type LabResultRecord,
  type PatientRecord,
  type PrescriptionRecord,
  type QueueEntryRecord,
  type StaffRecord,
  type StockBatchRecord,
  type VisitPrivateNoteRecord,
  type VisitRecord,
  type VitalsRecord,
  ValidationError,
} from './types.ts';
import {
  aggregateAndValidateDispense,
  computeBatchAlerts,
  validateStockAdjustmentInput,
  validateStockBatchInput,
} from './pharmacy_validation.ts';
import {
  calculateBillTotalPaise,
  formatIstDate,
  validatePrescriptionSigning,
} from './validation.ts';

/**
 * Server-side service enforcing every rule in `docs/PLAN.md`.
 * Every method derives `clinicId` strictly from `caller` and writes an `AuditLog`.
 */
export class ClinicalOpsService {
  private readonly store: InMemoryClinicalStore;
  private seq = 1;

  constructor(store: InMemoryClinicalStore) {
    this.store = store;
  }

  private nextId(prefix: string): string {
    this.seq += 1;
    return `${prefix}-${this.seq}`;
  }

  private log(
    caller: CallerContext | null,
    action: string,
    resourceType: string,
    resourceId: string,
    outcome: 'Allowed' | 'Denied',
    summary: string,
  ): void {
    this.store.auditLogs.push(
      buildAuditEntry({
        id: this.nextId('audit'),
        caller,
        action,
        resourceType,
        resourceId,
        outcome,
        summary,
        timestamp: new Date().toISOString(),
      }),
    );
  }

  private guard<T>(
    caller: CallerContext | null | undefined,
    action: string,
    resourceType: string,
    resourceId: string,
    fn: (c: CallerContext) => T,
  ): T {
    try {
      const c = requireAuth(caller);
      const result = fn(c);
      this.log(c, action, resourceType, resourceId, 'Allowed', `${action} ${resourceType}`);
      return result;
    } catch (err) {
      if (err instanceof ForbiddenError) {
        this.log(
          caller ?? null,
          action,
          resourceType,
          resourceId,
          'Denied',
          err.message,
        );
      }
      throw err;
    }
  }

  /** Reads a patient; applies DPDP masking for Pharmacist. */
  getPatient(caller: CallerContext | null, patientId: string): PatientRecord {
    return this.guard(caller, 'READ', 'Patient', patientId, (c) => {
      requireRole(c, ['Doctor', 'Receptionist', 'Pharmacist'], 'read patient');
      const patient = this.store.patients.get(patientId);
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(c, patient.clinicId);
      return maskPatientForRole(patient, c.role);
    });
  }

  /** Adds an allergy; restricted to Doctor only (Receptionist and PlatformAdmin blocked). */
  addAllergy(
    caller: CallerContext | null,
    input: Omit<AllergyRecord, 'id' | 'clinicId' | 'recordedById'>,
  ): AllergyRecord {
    return this.guard(caller, 'CREATE', 'Allergy', input.patientId, (c) => {
      requireRole(c, ['Doctor'], 'add allergy');
      const patient = this.store.patients.get(input.patientId);
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(c, patient.clinicId);
      const record: AllergyRecord = {
        ...input,
        id: this.nextId('alg'),
        clinicId: c.clinicId,
        recordedById: c.userId,
      };
      this.store.allergies.set(record.id, record);
      return record;
    });
  }

  /** Reads allergies; Receptionist and PlatformAdmin are blocked from clinical data. */
  listAllergies(caller: CallerContext | null, patientId: string): AllergyRecord[] {
    return this.guard(caller, 'READ', 'Allergy', patientId, (c) => {
      requireRole(c, ['Doctor', 'Pharmacist'], 'read allergies');
      const patient = this.store.patients.get(patientId);
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(c, patient.clinicId);
      return [...this.store.allergies.values()].filter(
        (a) => a.clinicId === c.clinicId && a.patientId === patientId,
      );
    });
  }

  /** Adds a chronic condition; restricted to Doctor only. */
  addChronicCondition(
    caller: CallerContext | null,
    input: Omit<ChronicConditionRecord, 'id' | 'clinicId'>,
  ): ChronicConditionRecord {
    return this.guard(caller, 'CREATE', 'ChronicCondition', input.patientId, (c) => {
      requireRole(c, ['Doctor'], 'add chronic condition');
      const patient = this.store.patients.get(input.patientId);
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(c, patient.clinicId);
      const record: ChronicConditionRecord = {
        ...input,
        id: this.nextId('cc'),
        clinicId: c.clinicId,
      };
      this.store.chronicConditions.set(record.id, record);
      return record;
    });
  }

  /** Creates a queue token in IST and blocks duplicate active entries for the same patient/day. */
  createQueueToken(
    caller: CallerContext | null,
    patientId: string,
    doctorId: string,
    now: Date = new Date(),
  ): QueueEntryRecord {
    return this.guard(caller, 'CREATE', 'QueueEntry', patientId, (c) => {
      requireRole(c, ['Receptionist', 'Doctor'], 'create queue token');
      const patient = this.store.patients.get(patientId);
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(c, patient.clinicId);

      const queueDate = formatIstDate(now);
      const duplicate = [...this.store.queueEntries.values()].find(
        (q) =>
          q.clinicId === c.clinicId &&
          q.patientId === patientId &&
          q.queueDate === queueDate &&
          (q.status === 'Waiting' || q.status === 'InConsult'),
      );
      if (duplicate) {
        throw new ValidationError('Patient already has an active queue entry today (IST).');
      }

      const todayCount = [...this.store.queueEntries.values()].filter(
        (q) => q.clinicId === c.clinicId && q.queueDate === queueDate,
      ).length;

      const entry: QueueEntryRecord = {
        id: this.nextId('q'),
        clinicId: c.clinicId,
        patientId,
        doctorId,
        tokenNumber: `T-${String(todayCount + 1).padStart(3, '0')}`,
        queueDate,
        status: 'Waiting',
      };
      this.store.queueEntries.set(entry.id, entry);
      return entry;
    });
  }

  /** Records vitals; Doctor or Receptionist only. */
  recordVitals(
    caller: CallerContext | null,
    input: Omit<VitalsRecord, 'id' | 'clinicId' | 'recordedById'>,
  ): VitalsRecord {
    return this.guard(caller, 'CREATE', 'Vitals', input.patientId, (c) => {
      requireRole(c, ['Doctor', 'Receptionist'], 'record vitals');
      const patient = this.store.patients.get(input.patientId);
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(c, patient.clinicId);
      const record: VitalsRecord = {
        ...input,
        id: this.nextId('vit'),
        clinicId: c.clinicId,
        recordedById: c.userId,
      };
      this.store.vitals.set(record.id, record);
      return record;
    });
  }

  /** Reads a Visit; Pharmacist, Receptionist, and PlatformAdmin are blocked. */
  getVisit(caller: CallerContext | null, visitId: string): VisitRecord {
    return this.guard(caller, 'READ', 'Visit', visitId, (c) => {
      requireRole(c, ['Doctor'], 'read visit');
      const visit = this.store.visits.get(visitId);
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(c, visit.clinicId);
      return visit;
    });
  }

  /** Updates a Draft visit; rejects editing Signed visits. */
  updateVisit(
    caller: CallerContext | null,
    visitId: string,
    patch: Partial<Pick<VisitRecord, 'chiefComplaint' | 'examinationNotes' | 'advice'>>,
  ): VisitRecord {
    return this.guard(caller, 'UPDATE', 'Visit', visitId, (c) => {
      requireRole(c, ['Doctor'], 'update visit');
      const visit = this.store.visits.get(visitId);
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(c, visit.clinicId);
      // Why: Signed visits are immutable clinical-legal records; corrections create a new version.
      if (visit.status !== 'Draft') {
        throw new ValidationError('Signed visits cannot be edited; create a correction version.');
      }
      const updated: VisitRecord = { ...visit, ...patch };
      this.store.visits.set(visitId, updated);
      return updated;
    });
  }

  /** Creates a new version of a Signed visit and supersedes its old Prescription. */
  createVisitCorrection(
    caller: CallerContext | null,
    visitId: string,
    patch: Partial<Pick<VisitRecord, 'chiefComplaint' | 'examinationNotes' | 'advice'>>,
  ): VisitRecord {
    return this.guard(caller, 'CORRECT', 'Visit', visitId, (c) => {
      requireRole(c, ['Doctor'], 'correct visit');
      const oldVisit = this.store.visits.get(visitId);
      if (!oldVisit) throw new ValidationError('Visit not found.');
      requireSameClinic(c, oldVisit.clinicId);
      if (oldVisit.status !== 'Signed') {
        throw new ValidationError('Only Signed visits can be corrected.');
      }

      this.store.visits.set(visitId, { ...oldVisit, status: 'Superseded' });
      for (const rx of this.store.prescriptions.values()) {
        if (rx.visitId === visitId && rx.clinicId === c.clinicId) {
          this.store.prescriptions.set(rx.id, { ...rx, status: 'Superseded' });
        }
      }

      const corrected: VisitRecord = {
        ...oldVisit,
        ...patch,
        id: this.nextId('visit'),
        version: oldVisit.version + 1,
        parentVisitId: oldVisit.id,
        status: 'Draft',
        signedAt: undefined,
      };
      this.store.visits.set(corrected.id, corrected);
      return corrected;
    });
  }

  /** Writes or reads Doctor-only private notes. */
  writePrivateNote(
    caller: CallerContext | null,
    visitId: string,
    noteText: string,
  ): VisitPrivateNoteRecord {
    return this.guard(caller, 'CREATE', 'VisitPrivateNote', visitId, (c) => {
      requireRole(c, ['Doctor'], 'write private note');
      const visit = this.store.visits.get(visitId);
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(c, visit.clinicId);
      const note: VisitPrivateNoteRecord = {
        id: this.nextId('pnote'),
        clinicId: c.clinicId,
        visitId,
        doctorId: c.userId,
        noteText,
      };
      this.store.privateNotes.set(note.id, note);
      return note;
    });
  }

  readPrivateNote(caller: CallerContext | null, noteId: string): VisitPrivateNoteRecord {
    return this.guard(caller, 'READ', 'VisitPrivateNote', noteId, (c) => {
      requireRole(c, ['Doctor'], 'read private note');
      const note = this.store.privateNotes.get(noteId);
      if (!note) throw new ValidationError('Private note not found.');
      requireSameClinic(c, note.clinicId);
      return note;
    });
  }

  /** Writes a Diagnosis; Nurse, Receptionist, Pharmacist, and Admin are blocked. */
  addDiagnosis(
    caller: CallerContext | null,
    input: Omit<DiagnosisRecord, 'id' | 'clinicId'>,
  ): DiagnosisRecord {
    return this.guard(caller, 'CREATE', 'Diagnosis', input.visitId, (c) => {
      requireRole(c, ['Doctor'], 'write diagnosis');
      const visit = this.store.visits.get(input.visitId);
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(c, visit.clinicId);
      const diag: DiagnosisRecord = {
        ...input,
        id: this.nextId('diag'),
        clinicId: c.clinicId,
      };
      this.store.diagnoses.set(diag.id, diag);
      return diag;
    });
  }

  /** Signs a Prescription after server-side allergy check. */
  signPrescription(
    caller: CallerContext | null,
    prescriptionId: string,
    allergyOverrideReason?: string,
  ): PrescriptionRecord {
    return this.guard(caller, 'SIGN', 'Prescription', prescriptionId, (c) => {
      requireRole(c, ['Doctor'], 'sign prescription');
      const rx = this.store.prescriptions.get(prescriptionId);
      if (!rx) throw new ValidationError('Prescription not found.');
      requireSameClinic(c, rx.clinicId);

      const allergies = [...this.store.allergies.values()].filter(
        (a) => a.clinicId === c.clinicId && a.patientId === rx.patientId,
      );
      validatePrescriptionSigning(rx, allergies, allergyOverrideReason);

      const signed: PrescriptionRecord = {
        ...rx,
        status: 'Signed',
        allergyOverrideReason,
        signedAt: new Date().toISOString(),
      };
      this.store.prescriptions.set(rx.id, signed);
      return signed;
    });
  }

  /** Reads a Prescription; Pharmacist only sees Signed (finalised) prescriptions; Receptionist blocked. */
  getPrescription(caller: CallerContext | null, prescriptionId: string): PrescriptionRecord {
    return this.guard(caller, 'READ', 'Prescription', prescriptionId, (c) => {
      requireRole(c, ['Doctor', 'Pharmacist'], 'read prescription');
      const rx = this.store.prescriptions.get(prescriptionId);
      if (!rx) throw new ValidationError('Prescription not found.');
      requireSameClinic(c, rx.clinicId);
      if (c.role === 'Pharmacist' && rx.status !== 'Signed') {
        throw new ForbiddenError('Pharmacist can only view finalised (Signed) prescriptions.');
      }
      return rx;
    });
  }

  /** Reads lab results; Receptionist, Pharmacist, and PlatformAdmin are blocked. */
  getLabResult(caller: CallerContext | null, resultId: string): LabResultRecord {
    return this.guard(caller, 'READ', 'LabResult', resultId, (c) => {
      requireRole(c, ['Doctor'], 'read lab result');
      const res = this.store.labResults.get(resultId);
      if (!res) throw new ValidationError('Lab result not found.');
      requireSameClinic(c, res.clinicId);
      return res;
    });
  }

  /** Lists clinic lab orders; Receptionist sees order status only (notes redacted). */
  listLabOrders(caller: CallerContext | null, patientId?: string): LabOrderRecord[] {
    return this.guard(caller, 'READ', 'LabOrder', patientId ?? '*', (c) => {
      requireRole(c, ['Doctor', 'Receptionist'], 'list lab orders');
      const items = [...this.store.labOrders.values()].filter(
        (o) => o.clinicId === c.clinicId && (!patientId || o.patientId === patientId),
      );
      if (c.role === 'Receptionist') {
        return items.map((o) => ({ ...o, notes: undefined }));
      }
      return items;
    });
  }

  /** Orders a lab test; Doctor only. */
  createLabOrder(
    caller: CallerContext | null,
    input: Omit<LabOrderRecord, 'id' | 'clinicId' | 'orderedById' | 'status'>,
  ): LabOrderRecord {
    return this.guard(caller, 'CREATE', 'LabOrder', input.visitId, (c) => {
      requireRole(c, ['Doctor'], 'order lab test');
      const validated = validateLabOrderInput(input as unknown as Record<string, unknown>);
      const patient = this.store.patients.get(validated.patientId);
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(c, patient.clinicId);
      if (validated.visitId !== 'standalone') {
        const visit = this.store.visits.get(validated.visitId);
        if (!visit) throw new ValidationError('Visit not found.');
        requireSameClinic(c, visit.clinicId);
      }
      const order: LabOrderRecord = {
        id: this.nextId('lab'),
        clinicId: c.clinicId,
        visitId: validated.visitId,
        patientId: validated.patientId,
        orderedById: c.userId,
        testName: validated.testName,
        category: validated.category,
        priority: validated.priority,
        notes: validated.notes,
        status: 'Ordered',
      };
      this.store.labOrders.set(order.id, order);
      return order;
    });
  }

  /** Updates lab order status; Doctor only. */
  updateLabOrderStatus(
    caller: CallerContext | null,
    labOrderId: string,
    status: string,
  ): LabOrderRecord {
    return this.guard(caller, 'UPDATE', 'LabOrder', labOrderId, (c) => {
      requireRole(c, ['Doctor'], 'update lab order status');
      if (!VALID_LAB_ORDER_STATUSES.has(status)) {
        throw new ValidationError('Invalid lab order status.');
      }
      const order = this.store.labOrders.get(labOrderId);
      if (!order) throw new ValidationError('Lab order not found.');
      requireSameClinic(c, order.clinicId);
      const updated = { ...order, status: status as LabOrderRecord['status'] };
      this.store.labOrders.set(labOrderId, updated);
      return updated;
    });
  }

  /** Validates upload file type/size and returns clinic-scoped S3 key; Doctor only. */
  requestLabReportUpload(
    caller: CallerContext | null,
    params: { labOrderId: string; fileName: string; contentType: string; byteSize?: number },
  ): { s3Key: string; contentType: string } {
    return this.guard(caller, 'UPLOAD', 'LabResult', params.labOrderId, (c) => {
      requireRole(c, ['Doctor'], 'request lab report upload URL');
      const order = this.store.labOrders.get(params.labOrderId);
      if (!order) throw new ValidationError('Lab order not found.');
      requireSameClinic(c, order.clinicId);
      return validateLabUploadRequest({
        clinicId: c.clinicId,
        patientId: order.patientId,
        labOrderId: order.id,
        fileName: params.fileName,
        contentType: params.contentType,
        byteSize: params.byteSize,
      });
    });
  }

  /** Records lab result and sets abnormalFlag strictly against entered bounds; Doctor only. */
  recordLabResult(
    caller: CallerContext | null,
    payload: Record<string, unknown>,
  ): LabResultRecord {
    return this.guard(caller, 'CREATE', 'LabResult', String(payload.labOrderId ?? ''), (c) => {
      requireRole(c, ['Doctor'], 'record lab result');
      const input = validateLabResultInput(c.clinicId, payload);
      const order = this.store.labOrders.get(input.labOrderId);
      if (!order) throw new ValidationError('Lab order not found.');
      requireSameClinic(c, order.clinicId);
      const result: LabResultRecord = {
        id: this.nextId('labres'),
        clinicId: c.clinicId,
        labOrderId: order.id,
        patientId: order.patientId,
        testName: order.testName,
        valueText: input.valueText,
        valueNumeric: input.valueNumeric,
        unit: input.unit,
        referenceRange: input.referenceRange,
        referenceLow: input.referenceLow,
        referenceHigh: input.referenceHigh,
        abnormalFlag: input.abnormalFlag,
        reportS3Key: input.reportS3Key,
        resultDate: input.resultDate,
        uploadedById: c.userId,
      };
      this.store.labResults.set(result.id, result);
      this.store.labOrders.set(order.id, { ...order, status: 'Completed' });
      return result;
    });
  }

  /** Lists clinic StockBatches sorted FEFO with low-stock and expiry flags; Pharmacist and Doctor only. */
  listStockBatches(
    caller: CallerContext | null,
    medicineId?: string,
    now: Date = new Date(),
  ): Array<StockBatchRecord & { isExpired: boolean; isExpiringSoon: boolean; isLowStock: boolean }> {
    return this.guard(caller, 'READ', 'StockBatch', medicineId ?? '*', (c) => {
      requireRole(c, ['Pharmacist', 'Doctor'], 'list stock batches');
      const todayIst = formatIstDate(now);
      return [...this.store.stockBatches.values()]
        .filter((b) => b.clinicId === c.clinicId && (!medicineId || b.medicineId === medicineId))
        .sort((a, b) => a.expiryDate.localeCompare(b.expiryDate))
        .map((b) => ({ ...b, ...computeBatchAlerts(b, todayIst) }));
    });
  }

  /** Creates a validated StockBatch; Pharmacist only. */
  createStockBatch(
    caller: CallerContext | null,
    payload: Record<string, unknown>,
  ): StockBatchRecord {
    return this.guard(caller, 'CREATE', 'StockBatch', String(payload.medicineId ?? ''), (c) => {
      requireRole(c, ['Pharmacist'], 'create stock batch');
      const input = validateStockBatchInput(payload);
      const batch: StockBatchRecord = {
        id: this.nextId('batch'),
        clinicId: c.clinicId,
        ...input,
      };
      this.store.stockBatches.set(batch.id, batch);
      return batch;
    });
  }

  /** Adjusts StockBatch quantity atomically; prevents dropping below zero; Pharmacist only. */
  adjustStockBatch(
    caller: CallerContext | null,
    payload: Record<string, unknown>,
  ): StockBatchRecord {
    return this.guard(caller, 'UPDATE', 'StockBatch', String(payload.stockBatchId ?? ''), (c) => {
      requireRole(c, ['Pharmacist'], 'adjust stock batch');
      const { stockBatchId, delta } = validateStockAdjustmentInput(payload);
      const batch = this.store.stockBatches.get(stockBatchId);
      if (!batch) throw new ValidationError('Stock batch not found.');
      requireSameClinic(c, batch.clinicId);
      if (batch.quantityOnHand + delta < 0) {
        throw new ValidationError('Stock quantity cannot drop below zero.');
      }
      const updated: StockBatchRecord = {
        ...batch,
        quantityOnHand: batch.quantityOnHand + delta,
      };
      this.store.stockBatches.set(batch.id, updated);
      return updated;
    });
  }

  /** Atomically dispenses medicine from non-expired batches and updates prescription & stock. */
  dispenseMedicine(
    caller: CallerContext | null,
    prescriptionId: string,
    requests: Array<{ medicineId: string; stockBatchId: string; quantityDispensed: number }>,
    now: Date = new Date(),
  ): DispenseRecord {
    return this.guard(caller, 'DISPENSE', 'Dispense', prescriptionId, (c) => {
      requireRole(c, ['Pharmacist'], 'dispense medicine');
      const rx = this.store.prescriptions.get(prescriptionId);
      if (!rx) throw new ValidationError('Prescription not found.');
      requireSameClinic(c, rx.clinicId);

      const todayIst = formatIstDate(now);
      const batchesById = new Map<string, StockBatchRecord>();
      for (const req of requests) {
        const batch = this.store.stockBatches.get(req.stockBatchId);
        if (!batch) throw new ValidationError('Stock batch not found.');
        requireSameClinic(c, batch.clinicId);
        batchesById.set(batch.id, batch);
      }

      const { perBatchQty, perMedicineQty } = aggregateAndValidateDispense({
        prescription: rx,
        requests,
        batchesById,
        todayIst,
      });

      const updatedItems = rx.items.map((item) => {
        const added = perMedicineQty.get(item.medicineId) ?? 0;
        return added > 0
          ? { ...item, dispensedQuantity: item.dispensedQuantity + added }
          : item;
      });
      for (const [batchId, qty] of perBatchQty.entries()) {
        const batch = this.store.stockBatches.get(batchId)!;
        this.store.stockBatches.set(batch.id, {
          ...batch,
          quantityOnHand: batch.quantityOnHand - qty,
        });
      }

      const allDispensed = updatedItems.every((i) => i.dispensedQuantity >= i.quantity);
      this.store.prescriptions.set(rx.id, {
        ...rx,
        items: updatedItems,
        dispenseStatus: allDispensed ? 'Dispensed' : 'Partial',
      });

      const dispense: DispenseRecord = {
        id: this.nextId('disp'),
        clinicId: c.clinicId,
        prescriptionId,
        patientId: rx.patientId,
        pharmacistId: c.userId,
        dispensedAt: now.toISOString(),
        isPartial: !allDispensed,
        items: requests.map((req) => ({
          ...req,
          batchNumber: batchesById.get(req.stockBatchId)?.batchNumber,
          unitPricePaise: batchesById.get(req.stockBatchId)?.mrpPaise,
        })),
      };
      this.store.dispenses.set(dispense.id, dispense);
      return dispense;
    });
  }

  /** Creates a bill with server-calculated integer paise totals. */
  createBill(
    caller: CallerContext | null,
    patientId: string,
    items: BillLineItem[],
  ): BillRecord {
    return this.guard(caller, 'CREATE', 'Bill', patientId, (c) => {
      requireRole(c, ['Doctor', 'Receptionist', 'Pharmacist'], 'create bill');
      const patient = this.store.patients.get(patientId);
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(c, patient.clinicId);
      const totalPaise = calculateBillTotalPaise(items);
      const bill: BillRecord = {
        id: this.nextId('bill'),
        clinicId: c.clinicId,
        patientId,
        totalPaise,
        paidPaise: 0,
        refundedPaise: 0,
        duePaise: totalPaise,
        status: totalPaise === 0 ? 'Paid' : 'Unpaid',
        items,
      };
      this.store.bills.set(bill.id, bill);
      return bill;
    });
  }

  /** Lists Staff for the caller's clinic (or all clinics for PlatformAdmin). */
  listStaff(caller: CallerContext | null): StaffRecord[] {
    return this.guard(caller, 'READ', 'Staff', 'list', (c) => {
      requireRole(c, ['PlatformAdmin', 'Doctor'], 'manage staff');
      return c.role === 'PlatformAdmin'
        ? [...this.store.staff.values()]
        : [...this.store.staff.values()].filter((s) => s.clinicId === c.clinicId);
    });
  }

  /** Reads AuditLog for the caller's clinic (or all clinics for PlatformAdmin). */
  listAuditLogs(caller: CallerContext | null): AuditLogRecord[] {
    return this.guard(caller, 'READ', 'AuditLog', 'list', (c) => {
      requireRole(c, ['PlatformAdmin', 'Doctor'], 'read audit log');
      return c.role === 'PlatformAdmin'
        ? this.store.auditLogs
        : this.store.auditLogs.filter((a) => a.clinicId === c.clinicId);
    });
  }
}
