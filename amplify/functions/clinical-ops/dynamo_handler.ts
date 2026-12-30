// File: amplify/functions/clinical-ops/dynamo_handler.ts
// Purpose: DynamoDB-backed router for custom Amplify Gen 2 ops with clinic/branch checks and AuditLog.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { buildAuditEntry } from './audit.ts';
import {
  effectiveBranchId,
  requireAllowedBranch,
  requireRole,
  requireSameClinic,
  resolveWriteBranchId,
} from './authz.ts';
import { handleA4Operation } from './dynamo_a4.ts';
import { handleBillingOperation } from './dynamo_billing.ts';
import { handleBranchOperation } from './dynamo_branches.ts';
import { handleChronicOperation } from './dynamo_chronic.ts';
import { handleDocumentOperation } from './dynamo_documents.ts';
import { handleLabOperation } from './dynamo_lab.ts';
import { handleLabImportOperation } from './dynamo_lab_import.ts';
import { handlePharmacyOperation } from './dynamo_pharmacy.ts';
import { handlePurchaseOperation } from './dynamo_purchases.ts';
import { handleRecordOperation } from './dynamo_records.ts';
import { handleReportsOperation } from './dynamo_reports.ts';
import { handleVaccineOperation } from './dynamo_vaccines.ts';
import {
  type AllergyRecord,
  type CallerContext,
  ForbiddenError,
  type PatientRecord,
  type PrescriptionItem,
  type PrescriptionRecord,
  ValidationError,
  type VisitRecord,
} from './types.ts';
import {
  formatIstDate,
  validatePrescriptionSigning,
} from './validation.ts';

const doc = DynamoDBDocumentClient.from(new DynamoDBClient({}));

function table(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

async function writeAudit(
  caller: CallerContext,
  action: string,
  resourceType: string,
  resourceId: string,
  outcome: 'Allowed' | 'Denied',
  summary: string,
  branchId?: string,
): Promise<void> {
  const entry = buildAuditEntry({
    id: randomUUID(),
    caller,
    branchId,
    action,
    resourceType,
    resourceId,
    outcome,
    summary,
    timestamp: new Date().toISOString(),
  });
  await doc.send(new PutCommand({ TableName: table('TABLE_AUDIT_LOG'), Item: entry }));
}

function extractAuditBranchId(
  caller: CallerContext,
  args: Record<string, unknown>,
  res: unknown,
): string | undefined {
  if (res && typeof res === 'object' && !Array.isArray(res)) {
    const rb = (res as Record<string, unknown>).branchId;
    if (typeof rb === 'string' && rb.trim()) return rb.trim();
  }
  if (typeof args.branchId === 'string' && args.branchId.trim()) {
    return args.branchId.trim();
  }
  return caller.defaultBranchId;
}

/**
 * Executes a server-enforced custom mutation/query against DynamoDB and writes an AuditLog.
 * Why: Ensures clinicId and branch access come strictly from server-resolved identity, never client trust.
 */
export async function handleDynamoMutation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  try {
    const res = await executeField(caller, field, args);
    // Why: Transactional ops write AuditLog inside their DynamoDB transaction to prevent partial logs.
    if (
      field !== 'recordPurchaseEntry' &&
      field !== 'recordPurchaseReturn' &&
      field !== 'createClinicalDocumentCorrection' &&
      field !== 'importLabPartnerResults' &&
      field !== 'resolveLabPartnerImport' &&
      field !== 'rejectLabPartnerImport'
    ) {
      const resId =
        res && typeof res === 'object' && !Array.isArray(res) && typeof (res as Record<string, unknown>).id === 'string'
          ? String((res as Record<string, unknown>).id)
          : String(
              args.patientId ??
                args.prescriptionId ??
                args.visitId ??
                args.appointmentId ??
                args.supplierId ??
                args.scheduleId ??
                args.documentId ??
                'none',
            );
      await writeAudit(
        caller,
        String(field),
        'Mutation',
        resId,
        'Allowed',
        `Executed ${String(field)}`,
        extractAuditBranchId(caller, args, res),
      );
    }
    return res;
  } catch (err) {
    if (err instanceof ForbiddenError) {
      await writeAudit(
        caller,
        String(field),
        'Mutation',
        'forbidden',
        'Denied',
        err.message,
        typeof args.branchId === 'string' ? args.branchId : caller.defaultBranchId,
      );
    }
    throw err;
  }
}

async function executeField(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  switch (field) {
    case 'listMyBranches':
    case 'listClinicBranches':
    case 'createOrUpdateBranch':
      return handleBranchOperation(caller, field, args);
    case 'createQueueToken':
      return createQueueToken(
        caller,
        String(args.patientId ?? ''),
        String(args.doctorId ?? ''),
        args.appointmentId ? String(args.appointmentId) : undefined,
        args.branchId,
      );
    case 'signPrescription':
      return signPrescription(
        caller,
        String(args.prescriptionId ?? ''),
        typeof args.allergyOverrideReason === 'string' ? args.allergyOverrideReason : undefined,
      );
    case 'createVisitCorrection':
      return createVisitCorrection(
        caller,
        String(args.visitId ?? ''),
        (args.changesJson as Record<string, string>) ?? {},
      );
    case 'dispensePrescription':
    case 'createStockBatchRecord':
    case 'adjustStockBatch':
    case 'listClinicStockBatches':
    case 'createClinicMedicine':
    case 'listDispenseQueuePrescriptions':
    case 'listClinicDispenses':
      return handlePharmacyOperation(caller, field, args);
    case 'listClinicSuppliers':
    case 'createOrUpdateSupplier':
    case 'recordPurchaseEntry':
    case 'listClinicPurchases':
    case 'recordPurchaseReturn':
    case 'listClinicPurchaseReturns':
      return handlePurchaseOperation(caller, field, args);
    case 'createOrPayBill':
    case 'listClinicBills':
    case 'recordBillPayment':
    case 'recordBillRefund':
      return handleBillingOperation(caller, field, args);
    case 'createLabOrderRecord':
    case 'listClinicLabOrders':
    case 'updateLabOrderStatus':
    case 'getLabReportUploadUrl':
    case 'recordLabResult':
    case 'listPatientLabResults':
    case 'getLabReportViewUrl':
      return handleLabOperation(caller, field, args);
    case 'importLabPartnerResults':
    case 'listClinicLabImports':
    case 'resolveLabPartnerImport':
    case 'rejectLabPartnerImport':
      return handleLabImportOperation(caller, field, args);
    case 'getClinicReports':
    case 'getBackupStatus':
      return handleReportsOperation(caller, field, args);
    case 'saveChronicFollowUpPlan':
    case 'getChronicCarePatientSummary':
    case 'listChronicOverdueFollowUps':
      return handleChronicOperation(caller, field, args);
    case 'listClinicVaccineSchedule':
    case 'saveClinicVaccineScheduleItem':
    case 'approveClinicVaccineScheduleItem':
    case 'recordPatientVaccination':
    case 'listClinicPatientVaccinations':
      return handleVaccineOperation(caller, field, args);
    case 'listClinicDocumentTemplates':
    case 'saveClinicDocumentTemplate':
    case 'prepareDocumentFromVisit':
    case 'listPatientClinicalDocuments':
    case 'saveClinicalDocumentDraft':
    case 'signClinicalDocument':
    case 'createClinicalDocumentCorrection':
    case 'getClinicalDocumentPrintBundle':
      return handleDocumentOperation(caller, field, args);
    case 'addPastHistoryRecord':
    case 'rescheduleAppointment':
    case 'cancelAppointment':
      return handleA4Operation(caller, field, args);
    default:
      return handleRecordOperation(caller, field, args);
  }
}

async function createQueueToken(
  caller: CallerContext,
  patientId: string,
  doctorId: string,
  appointmentId?: string,
  rawBranchId?: unknown,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Receptionist', 'Doctor'], 'create queue token');
  const branchId = resolveWriteBranchId(caller, rawBranchId);

  const patRes = await doc.send(
    new GetCommand({ TableName: table('TABLE_PATIENT'), Key: { id: patientId } }),
  );
  const patient = patRes.Item as PatientRecord | undefined;
  if (!patient) throw new ValidationError('Patient not found.');
  // Why: Patient is clinic-level shared across branches, so only clinicId is checked here.
  requireSameClinic(caller, patient.clinicId);

  const queueDate = formatIstDate();
  const existing = await doc.send(
    new ScanCommand({
      TableName: table('TABLE_QUEUE_ENTRY'),
      FilterExpression: 'clinicId = :c AND queueDate = :d',
      ExpressionAttributeValues: { ':c': caller.clinicId, ':d': queueDate },
    }),
  );
  const branchItems = (existing.Items ?? []).filter(
    (q) => effectiveBranchId(q.branchId, caller.clinicId) === branchId,
  );
  const dup = branchItems.find(
    (q) => q.patientId === patientId && (q.status === 'Waiting' || q.status === 'InConsult'),
  );
  if (dup) {
    throw new ValidationError('Patient already has an active queue entry today in this branch (IST).');
  }

  const now = new Date().toISOString();
  if (appointmentId) {
    const apptRes = await doc.send(
      new GetCommand({ TableName: table('TABLE_APPOINTMENT'), Key: { id: appointmentId } }),
    );
    const appt = apptRes.Item;
    if (!appt) throw new ValidationError('Appointment not found.');
    requireSameClinic(caller, String(appt.clinicId));
    const apptBranch = requireAllowedBranch(caller, appt.branchId);
    if (apptBranch !== branchId) {
      throw new ValidationError('Appointment belongs to a different clinic branch.');
    }
    if (appt.patientId !== patientId) {
      throw new ValidationError('Appointment does not belong to selected patient.');
    }
    if (appt.status === 'Cancelled') {
      throw new ValidationError('Cancelled appointment cannot be checked into queue.');
    }
    await doc.send(
      new UpdateCommand({
        TableName: table('TABLE_APPOINTMENT'),
        Key: { id: appointmentId },
        UpdateExpression: 'SET #s = :ci, updatedAt = :now',
        ExpressionAttributeNames: { '#s': 'status' },
        ExpressionAttributeValues: { ':ci': 'CheckedIn', ':now': now },
      }),
    );
  }

  const entry = {
    id: randomUUID(),
    clinicId: caller.clinicId,
    branchId,
    patientId,
    doctorId,
    appointmentId,
    tokenNumber: `T-${String(branchItems.length + 1).padStart(3, '0')}`,
    queueDate,
    status: 'Waiting',
    checkedInAt: now,
    createdAt: now,
    updatedAt: now,
  };
  await doc.send(new PutCommand({ TableName: table('TABLE_QUEUE_ENTRY'), Item: entry }));
  return entry;
}

async function signPrescription(
  caller: CallerContext,
  prescriptionId: string,
  overrideReason?: string,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Doctor'], 'sign prescription');
  const rxRes = await doc.send(
    new GetCommand({ TableName: table('TABLE_PRESCRIPTION'), Key: { id: prescriptionId } }),
  );
  const raw = rxRes.Item;
  if (!raw) throw new ValidationError('Prescription not found.');
  requireSameClinic(caller, String(raw.clinicId));
  // Why: Prescribing/signing writes stay strictly scoped to Doctor's assigned branch.
  requireAllowedBranch(caller, raw.branchId);

  const rx: PrescriptionRecord = {
    ...(raw as PrescriptionRecord),
    items: (typeof raw.itemsJson === 'string'
      ? JSON.parse(raw.itemsJson)
      : raw.itemsJson ?? []) as PrescriptionItem[],
  };
  // Why: Allergy safety checks read ALL clinic-level allergy records regardless of branch.
  const algRes = await doc.send(
    new ScanCommand({
      TableName: table('TABLE_ALLERGY'),
      FilterExpression: 'clinicId = :c AND patientId = :p',
      ExpressionAttributeValues: { ':c': caller.clinicId, ':p': rx.patientId },
    }),
  );
  validatePrescriptionSigning(rx, (algRes.Items ?? []) as AllergyRecord[], overrideReason);

  const now = new Date().toISOString();
  await doc.send(
    new UpdateCommand({
      TableName: table('TABLE_PRESCRIPTION'),
      Key: { id: prescriptionId },
      UpdateExpression:
        'SET #s = :signed, signedAt = :at, allergyOverrideReason = :r, updatedAt = :at',
      ExpressionAttributeNames: { '#s': 'status' },
      ExpressionAttributeValues: {
        ':signed': 'Signed',
        ':at': now,
        ':r': overrideReason ?? null,
      },
    }),
  );
  return { ...raw, status: 'Signed', signedAt: now };
}

async function createVisitCorrection(
  caller: CallerContext,
  visitId: string,
  changes: Record<string, string>,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Doctor'], 'correct visit');
  const vRes = await doc.send(
    new GetCommand({ TableName: table('TABLE_VISIT'), Key: { id: visitId } }),
  );
  const oldVisit = vRes.Item as VisitRecord | undefined;
  if (!oldVisit) throw new ValidationError('Visit not found.');
  requireSameClinic(caller, oldVisit.clinicId);
  const visitBranch = requireAllowedBranch(caller, oldVisit.branchId);
  if (oldVisit.status !== 'Signed') {
    throw new ValidationError('Only Signed visits can be corrected.');
  }

  const now = new Date().toISOString();
  const newVisitId = randomUUID();
  const newVisit = {
    ...oldVisit,
    ...changes,
    id: newVisitId,
    branchId: visitBranch,
    version: oldVisit.version + 1,
    parentVisitId: oldVisit.id,
    status: 'Draft',
    signedAt: null,
    createdAt: now,
    updatedAt: now,
  };
  await doc.send(
    new UpdateCommand({
      TableName: table('TABLE_VISIT'),
      Key: { id: visitId },
      UpdateExpression: 'SET #s = :sup, updatedAt = :now',
      ExpressionAttributeNames: { '#s': 'status' },
      ExpressionAttributeValues: { ':sup': 'Superseded', ':now': now },
    }),
  );
  await doc.send(new PutCommand({ TableName: table('TABLE_VISIT'), Item: newVisit }));

  const rxScan = await doc.send(
    new ScanCommand({
      TableName: table('TABLE_PRESCRIPTION'),
      FilterExpression: 'clinicId = :c AND visitId = :v',
      ExpressionAttributeValues: { ':c': caller.clinicId, ':v': visitId },
    }),
  );
  for (const rx of rxScan.Items ?? []) {
    await doc.send(
      new UpdateCommand({
        TableName: table('TABLE_PRESCRIPTION'),
        Key: { id: rx.id },
        UpdateExpression: 'SET #s = :sup, updatedAt = :now',
        ExpressionAttributeNames: { '#s': 'status' },
        ExpressionAttributeValues: { ':sup': 'Superseded', ':now': now },
      }),
    );
  }
  return newVisit;
}
