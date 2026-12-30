// File: amplify/functions/clinical-ops/dynamo_records.ts
// Purpose: Server-enforced DynamoDB record operations (clinic-level shared Patient/Allergy, branch-level Visit/Rx).

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { recordCrossBranchDoctorReadAudit } from './audit.ts';
import {
  callerAssignedBranches,
  effectiveBranchId,
  maskPatientForRole,
  requireAllowedBranch,
  requireRole,
  requireSameClinic,
  resolveWriteBranchId,
} from './authz.ts';
import { handleAdminOperation } from './dynamo_admin.ts';
import { handleA4Operation } from './dynamo_a4.ts';
import { handleConsultOperation } from './dynamo_consult.ts';
import { normalizeUhid, validatePatientOnboarding } from './validation.ts';
import {
  type CallerContext,
  ForbiddenError,
  type PatientRecord,
  ValidationError,
  type VisitRecord,
} from './types.ts';

const doc = DynamoDBDocumentClient.from(new DynamoDBClient({}));

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function parseJson(raw: unknown): Record<string, unknown> {
  if (typeof raw === 'string') return JSON.parse(raw) as Record<string, unknown>;
  if (raw && typeof raw === 'object') return raw as Record<string, unknown>;
  return {};
}

function requireActiveClinicBranchStaff(caller: CallerContext): void {
  if (callerAssignedBranches(caller).length === 0) {
    throw new ForbiddenError('No active branch assigned to this staff account.');
  }
}

/** Handles record-level queries/mutations with clinic-level sharing vs branch-level isolation. */
export async function handleRecordOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  switch (field) {
    case 'getPatientRecord': {
      requireRole(caller, ['Doctor', 'Receptionist', 'Nurse', 'Pharmacist'], 'read patient');
      requireActiveClinicBranchStaff(caller);
      const res = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: String(args.patientId ?? '') } }),
      );
      const patient = res.Item as PatientRecord | undefined;
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(caller, patient.clinicId);
      return maskPatientForRole(patient, caller.role);
    }

    case 'createPatientRecord': {
      requireRole(caller, ['Doctor', 'Receptionist'], 'create patient');
      requireActiveClinicBranchStaff(caller);
      const payload = parseJson(args.payloadJson);
      const clinicPats = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_PATIENT'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      const existingUhids = (clinicPats.Items ?? []).map((p) => String(p.uhid ?? ''));
      const { uhid, name, phone } = validatePatientOnboarding(payload, existingUhids);
      const now = new Date().toISOString();
      const { consentAccepted: _ignored, ...rest } = payload;
      const item = {
        ...rest,
        id: randomUUID(),
        clinicId: caller.clinicId,
        uhid,
        name,
        phone,
        dpdpConsentAt:
          typeof payload.dpdpConsentAt === 'string' && payload.dpdpConsentAt.trim()
            ? payload.dpdpConsentAt.trim()
            : now,
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_PATIENT'), Item: item }));
      return item;
    }

    case 'updatePatientRecord': {
      requireRole(caller, ['Doctor', 'Receptionist'], 'update patient');
      requireActiveClinicBranchStaff(caller);
      const id = String(args.patientId ?? '');
      const res = await doc.send(new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id } }));
      const existing = res.Item as PatientRecord | undefined;
      if (!existing) throw new ValidationError('Patient not found.');
      requireSameClinic(caller, existing.clinicId);
      const payload = parseJson(args.payloadJson);
      if (typeof payload.uhid === 'string' && payload.uhid.trim()) {
        const nextNorm = normalizeUhid(payload.uhid);
        if (nextNorm !== normalizeUhid(existing.uhid)) {
          const clinicPats = await doc.send(
            new ScanCommand({
              TableName: tbl('TABLE_PATIENT'),
              FilterExpression: 'clinicId = :c',
              ExpressionAttributeValues: { ':c': caller.clinicId },
            }),
          );
          const conflict = (clinicPats.Items ?? []).some(
            (p) => p.id !== id && normalizeUhid(p.uhid) === nextNorm,
          );
          if (conflict) throw new ValidationError('UHID already exists in this clinic.');
        }
      }
      const now = new Date().toISOString();
      const { consentAccepted, ...rest } = payload;
      const updated = {
        ...existing,
        ...rest,
        id,
        clinicId: caller.clinicId,
        dpdpConsentAt:
          consentAccepted === true && !existing.dpdpConsentAt
            ? now
            : (rest.dpdpConsentAt ?? existing.dpdpConsentAt),
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_PATIENT'), Item: updated }));
      return updated;
    }

    case 'addAllergyRecord': {
      requireRole(caller, ['Doctor', 'Nurse'], 'add allergy');
      requireActiveClinicBranchStaff(caller);
      const payload = parseJson(args.payloadJson);
      const patientId = String(payload.patientId ?? '');
      const pRes = await doc.send(new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }));
      const patient = pRes.Item as PatientRecord | undefined;
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(caller, patient.clinicId);
      const now = new Date().toISOString();
      const item = {
        ...payload,
        id: randomUUID(),
        clinicId: caller.clinicId,
        recordedById: caller.userId,
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_ALLERGY'), Item: item }));
      return item;
    }

    case 'createVisitRecord': {
      requireRole(caller, ['Doctor'], 'create visit');
      const payload = parseJson(args.payloadJson);
      const branchId = resolveWriteBranchId(caller, payload.branchId);
      const patRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: String(payload.patientId ?? '') } }),
      );
      const patient = patRes.Item as PatientRecord | undefined;
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(caller, patient.clinicId);
      const now = new Date().toISOString();
      const item = {
        ...payload,
        id: randomUUID(),
        clinicId: caller.clinicId,
        branchId,
        doctorId: caller.userId,
        version: 1,
        status: payload.status === 'Signed' ? 'Signed' : 'Draft',
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_VISIT'), Item: item }));
      return item;
    }

    case 'updateDraftVisit': {
      requireRole(caller, ['Doctor'], 'update visit');
      const id = String(args.visitId ?? '');
      const res = await doc.send(new GetCommand({ TableName: tbl('TABLE_VISIT'), Key: { id } }));
      const visit = res.Item as VisitRecord | undefined;
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(caller, visit.clinicId);
      requireAllowedBranch(caller, visit.branchId);
      if (visit.status !== 'Draft') {
        throw new ValidationError('Signed visits cannot be edited; create a correction version.');
      }
      const payload = parseJson(args.payloadJson);
      const now = new Date().toISOString();
      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_VISIT'),
          Key: { id },
          UpdateExpression: 'SET chiefComplaint = :cc, advice = :adv, updatedAt = :now',
          ExpressionAttributeValues: {
            ':cc': payload.chiefComplaint ?? visit.chiefComplaint ?? null,
            ':adv': payload.advice ?? visit.advice ?? null,
            ':now': now,
          },
        }),
      );
      return { ...visit, ...payload, updatedAt: now };
    }

    case 'getVisitRecord': {
      requireRole(caller, ['Doctor', 'Nurse'], 'read visit');
      const res = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_VISIT'), Key: { id: String(args.visitId ?? '') } }),
      );
      const visit = res.Item as VisitRecord | undefined;
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(caller, visit.clinicId);
      const visitBranch = effectiveBranchId(visit.branchId, caller.clinicId);
      if (!callerAssignedBranches(caller).includes(visitBranch)) {
        // Why: Only Doctor may read a past visit from another clinic branch, and it must be audited.
        if (caller.role !== 'Doctor') {
          throw new ForbiddenError('Cross-branch access is forbidden.');
        }
        await recordCrossBranchDoctorReadAudit(doc, caller, 'Visit', visit.id, [visitBranch]);
      }
      return visit;
    }

    case 'writePrivateNote': {
      requireRole(caller, ['Doctor'], 'write private note');
      const visitId = String(args.visitId ?? '');
      const vRes = await doc.send(new GetCommand({ TableName: tbl('TABLE_VISIT'), Key: { id: visitId } }));
      const visit = vRes.Item as VisitRecord | undefined;
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(caller, visit.clinicId);
      const branchId = requireAllowedBranch(caller, visit.branchId);
      const now = new Date().toISOString();
      const item = {
        id: randomUUID(),
        clinicId: caller.clinicId,
        branchId,
        visitId,
        doctorId: caller.userId,
        noteText: String(args.noteText ?? ''),
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_PRIVATE_NOTE'), Item: item }));
      return item;
    }

    case 'readPrivateNote': {
      requireRole(caller, ['Doctor'], 'read private note');
      const res = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_PRIVATE_NOTE'), Key: { id: String(args.noteId ?? '') } }),
      );
      const note = res.Item as { id: string; clinicId: string; branchId?: string } | undefined;
      if (!note) throw new ValidationError('Private note not found.');
      requireSameClinic(caller, note.clinicId);
      const noteBranch = effectiveBranchId(note.branchId, caller.clinicId);
      if (!callerAssignedBranches(caller).includes(noteBranch)) {
        await recordCrossBranchDoctorReadAudit(doc, caller, 'VisitPrivateNote', note.id, [noteBranch]);
      }
      return note;
    }

    case 'createPrescriptionDraft': {
      requireRole(caller, ['Doctor'], 'create prescription');
      const payload = parseJson(args.payloadJson);
      let branchId = resolveWriteBranchId(caller, payload.branchId);
      if (typeof payload.visitId === 'string' && payload.visitId) {
        const vRes = await doc.send(
          new GetCommand({ TableName: tbl('TABLE_VISIT'), Key: { id: payload.visitId } }),
        );
        const visit = vRes.Item as VisitRecord | undefined;
        if (!visit) throw new ValidationError('Visit not found.');
        requireSameClinic(caller, visit.clinicId);
        branchId = requireAllowedBranch(caller, visit.branchId);
      }
      const now = new Date().toISOString();
      const item = {
        ...payload,
        id: randomUUID(),
        clinicId: caller.clinicId,
        branchId,
        doctorId: caller.userId,
        status: 'Draft',
        dispenseStatus: 'Pending',
        itemsJson:
          typeof payload.itemsJson === 'string'
            ? payload.itemsJson
            : JSON.stringify(payload.items ?? []),
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_PRESCRIPTION'), Item: item }));
      return item;
    }

    case 'getPrescriptionRecord': {
      requireRole(caller, ['Doctor', 'Nurse', 'Receptionist', 'Pharmacist'], 'read prescription');
      const res = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_PRESCRIPTION'), Key: { id: String(args.prescriptionId ?? '') } }),
      );
      const rx = res.Item as { id: string; clinicId: string; branchId?: string; status: string } | undefined;
      if (!rx) throw new ValidationError('Prescription not found.');
      requireSameClinic(caller, rx.clinicId);
      const rxBranch = effectiveBranchId(rx.branchId, caller.clinicId);
      if (!callerAssignedBranches(caller).includes(rxBranch)) {
        if (caller.role !== 'Doctor') {
          throw new ForbiddenError('Cross-branch access is forbidden.');
        }
        await recordCrossBranchDoctorReadAudit(doc, caller, 'Prescription', rx.id, [rxBranch]);
      }
      if (caller.role === 'Pharmacist' && rx.status !== 'Signed') {
        throw new ForbiddenError('Pharmacist can only view finalised (Signed) prescriptions.');
      }
      return rx;
    }

    case 'listAllClinics':
    case 'createOrUpdateClinic':
    case 'listClinicStaff':
    case 'createClinicStaff':
    case 'updateClinicStaff':
    case 'listClinicAuditLogs':
      return handleAdminOperation(caller, field, args);

    case 'getConsultationBundle':
    case 'saveConsultationDraft':
    case 'signVisit':
    case 'listDoctorTemplates':
    case 'savePrescriptionTemplate':
    case 'listClinicMedicines':
      return handleConsultOperation(caller, field, args);

    default:
      return handleA4Operation(caller, field, args);
  }
}
