// File: amplify/functions/clinical-ops/dynamo_a4.ts
// Purpose: Server-enforced A4 operations (clinic-shared Patients/History/Vitals, branch-scoped Queue/Appointments).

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
  defaultBranchIdForClinic,
  effectiveBranchId,
  maskPatientForRole,
  requireAllowedBranch,
  requireRole,
  requireSameClinic,
  resolveReadBranchIds,
  resolveWriteBranchId,
} from './authz.ts';
import {
  type BranchRecord,
  type CallerContext,
  ForbiddenError,
  type PatientRecord,
  ValidationError,
} from './types.ts';
import { formatIstDate } from './validation.ts';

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

async function verifyPatientInClinic(
  caller: CallerContext,
  patientId: string,
): Promise<PatientRecord> {
  if (caller.role !== 'PlatformAdmin' && callerAssignedBranches(caller).length === 0) {
    throw new ForbiddenError('No active branch assigned to this staff account.');
  }
  const res = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }),
  );
  const patient = res.Item as PatientRecord | undefined;
  if (!patient) throw new ValidationError('Patient not found.');
  requireSameClinic(caller, patient.clinicId);
  return patient;
}

/** Handles A4 clinic-shared and branch-scoped queries & mutations with strict authorization. */
export async function handleA4Operation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  const now = new Date().toISOString();
  switch (field) {
    case 'getClinicSettings': {
      requireRole(
        caller,
        ['PlatformAdmin', 'Admin', 'Doctor', 'Receptionist', 'Nurse', 'Pharmacist'],
        'read clinic settings',
      );
      if (caller.role === 'PlatformAdmin') {
        return {
          clinicId: 'VEAYOS',
          name: 'VEAYOS Platform',
          defaultConsultFeePaise: 50000,
          gstRatePct: 0,
          isActive: true,
        };
      }
      const requestedBranch =
        typeof args.branchId === 'string' && args.branchId.trim()
          ? args.branchId.trim()
          : caller.defaultBranchId;
      if (requestedBranch && caller.role !== 'Admin') {
        requireAllowedBranch(caller, requestedBranch);
      }

      const branchTable = process.env.TABLE_BRANCH;
      const [clinicRes, staffRes, branchRes] = await Promise.all([
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_CLINIC'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': caller.clinicId },
          }),
        ),
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_STAFF'),
            FilterExpression: 'clinicId = :c AND #r = :doc',
            ExpressionAttributeNames: { '#r': 'role' },
            ExpressionAttributeValues: { ':c': caller.clinicId, ':doc': 'Doctor' },
          }),
        ),
        branchTable && requestedBranch
          ? doc.send(
              new GetCommand({ TableName: branchTable, Key: { id: requestedBranch } }),
            )
          : Promise.resolve({ Item: undefined }),
      ]);
      const clinic = (clinicRes.Items ?? [])[0] ?? {
        clinicId: caller.clinicId,
        name: 'VEAYOS Clinic',
        defaultConsultFeePaise: 50000,
        gstRatePct: 0,
        isActive: true,
      };
      const branch = branchRes.Item as BranchRecord | undefined;
      const validBranch =
        branch && branch.clinicId === caller.clinicId ? branch : undefined;
      const doctor = (staffRes.Items ?? [])[0] as
        | { name?: string; regNumber?: string }
        | undefined;
      return {
        ...clinic,
        branchId: validBranch?.id ?? defaultBranchIdForClinic(caller.clinicId),
        branchName:
          validBranch?.name ?? (clinic as { branchName?: string }).branchName ?? null,
        address: validBranch?.address ?? (clinic as { address?: string }).address ?? null,
        phone: validBranch?.phone ?? (clinic as { phone?: string }).phone ?? null,
        opdTimings:
          validBranch?.opdTimings ??
          (clinic as { opdTimings?: string }).opdTimings ??
          null,
        gstRatePct: Number((clinic as { gstRatePct?: number }).gstRatePct ?? 0),
        doctorName: doctor?.name ?? null,
        doctorRegNumber: doctor?.regNumber ?? null,
      };
    }

    case 'listClinicPatients': {
      requireRole(caller, ['Doctor', 'Receptionist', 'Nurse', 'Pharmacist'], 'list patients');
      if (callerAssignedBranches(caller).length === 0) {
        throw new ForbiddenError('No active branch assigned to this staff account.');
      }
      // Why: Patient directory is clinic-level shared across all branches of caller's clinic.
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_PATIENT'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      return (res.Items ?? []).map((p) => maskPatientForRole(p as PatientRecord, caller.role));
    }

    case 'addChronicConditionRecord':
    case 'addFamilyHistoryRecord':
    case 'addCurrentMedicineRecord': {
      requireRole(caller, ['Doctor', 'Nurse'], `execute ${field}`);
      const p = parseJson(args.payloadJson);
      await verifyPatientInClinic(caller, String(p.patientId ?? ''));
      const tableKey =
        field === 'addChronicConditionRecord'
          ? 'TABLE_CHRONIC_CONDITION'
          : field === 'addFamilyHistoryRecord'
            ? 'TABLE_FAMILY_HISTORY'
            : 'TABLE_CURRENT_MEDICINE';
      const item = {
        ...p,
        id: randomUUID(),
        clinicId: caller.clinicId,
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl(tableKey), Item: item }));
      return item;
    }

    case 'addPastHistoryRecord': {
      requireRole(caller, ['Doctor', 'Nurse'], 'add past history');
      const p = parseJson(args.payloadJson);
      await verifyPatientInClinic(caller, String(p.patientId ?? ''));
      const description = String(p.description ?? '').trim();
      if (!description) throw new ValidationError('Past history description is required.');
      const category = ['PastIllness', 'Surgery', 'Hospitalization', 'Other'].includes(
        String(p.category ?? ''),
      )
        ? String(p.category)
        : 'PastIllness';
      const item = {
        id: randomUUID(),
        clinicId: caller.clinicId,
        patientId: String(p.patientId),
        category,
        description,
        yearOrDate:
          typeof p.yearOrDate === 'string' && p.yearOrDate.trim() ? p.yearOrDate.trim() : null,
        notes: typeof p.notes === 'string' && p.notes.trim() ? p.notes.trim() : null,
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_PAST_HISTORY'), Item: item }));
      return item;
    }

    case 'getPatientClinicalHistory': {
      requireRole(caller, ['Doctor', 'Nurse'], 'read clinical history');
      const patientId = String(args.patientId ?? '');
      await verifyPatientInClinic(caller, patientId);
      const filter = 'clinicId = :c AND patientId = :p';
      const vals = { ':c': caller.clinicId, ':p': patientId };
      const [allergies, conditions, family, medicines, pastHistory, visits] = await Promise.all([
        doc.send(new ScanCommand({ TableName: tbl('TABLE_ALLERGY'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CHRONIC_CONDITION'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_FAMILY_HISTORY'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CURRENT_MEDICINE'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_PAST_HISTORY'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_VISIT'), FilterExpression: filter, ExpressionAttributeValues: vals })),
      ]);

      const assignedSet = new Set(callerAssignedBranches(caller));
      const allVisits = visits.Items ?? [];
      let visibleVisits = allVisits;
      if (caller.role === 'Doctor') {
        const crossBranches = allVisits
          .map((v) => effectiveBranchId(v.branchId, caller.clinicId))
          .filter((b) => !assignedSet.has(b));
        if (crossBranches.length > 0) {
          // Why: Record audit log when Doctor reviews past visits originating from other clinic branches.
          await recordCrossBranchDoctorReadAudit(
            doc,
            caller,
            'ClinicalHistory',
            patientId,
            crossBranches,
          );
        }
      } else {
        // Why: Nurses see visits only within their assigned branches.
        visibleVisits = allVisits.filter((v) =>
          assignedSet.has(effectiveBranchId(v.branchId, caller.clinicId)),
        );
      }

      return {
        allergies: allergies.Items ?? [],
        chronicConditions: conditions.Items ?? [],
        familyHistory: family.Items ?? [],
        currentMedicines: medicines.Items ?? [],
        pastHistory: pastHistory.Items ?? [],
        visits: visibleVisits,
      };
    }

    case 'createAppointmentRecord': {
      requireRole(caller, ['Receptionist', 'Doctor'], 'create appointment');
      const p = parseJson(args.payloadJson);
      const branchId = resolveWriteBranchId(caller, p.branchId);
      await verifyPatientInClinic(caller, String(p.patientId ?? ''));
      const item = {
        ...p,
        id: randomUUID(),
        clinicId: caller.clinicId,
        branchId,
        slotMinutes: Number(p.slotMinutes ?? 15),
        status: 'Scheduled',
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_APPOINTMENT'), Item: item }));
      return item;
    }

    case 'rescheduleAppointment': {
      requireRole(caller, ['Receptionist', 'Doctor'], 'reschedule appointment');
      const appointmentId = String(args.appointmentId ?? '');
      const scheduledAt = String(args.scheduledAt ?? '').trim();
      if (!appointmentId || !scheduledAt) {
        throw new ValidationError('appointmentId and scheduledAt are required.');
      }
      const res = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_APPOINTMENT'), Key: { id: appointmentId } }),
      );
      if (!res.Item) throw new ValidationError('Appointment not found.');
      requireSameClinic(caller, String(res.Item.clinicId));
      requireAllowedBranch(caller, res.Item.branchId);
      if (['Cancelled', 'Completed'].includes(String(res.Item.status ?? ''))) {
        throw new ValidationError('Cancelled or completed appointments cannot be rescheduled.');
      }
      const nextSlot = Number(args.slotMinutes ?? res.Item.slotMinutes ?? 15);
      const updated = {
        ...res.Item,
        scheduledAt,
        slotMinutes: nextSlot,
        reason:
          typeof args.reason === 'string' && args.reason.trim()
            ? args.reason.trim()
            : (res.Item.reason ?? null),
        status: 'Scheduled',
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_APPOINTMENT'), Item: updated }));
      return updated;
    }

    case 'cancelAppointment': {
      requireRole(caller, ['Receptionist', 'Doctor'], 'cancel appointment');
      const appointmentId = String(args.appointmentId ?? '');
      const res = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_APPOINTMENT'), Key: { id: appointmentId } }),
      );
      if (!res.Item) throw new ValidationError('Appointment not found.');
      requireSameClinic(caller, String(res.Item.clinicId));
      requireAllowedBranch(caller, res.Item.branchId);
      if (['Cancelled', 'Completed'].includes(String(res.Item.status ?? ''))) {
        throw new ValidationError('Appointment is already cancelled or completed.');
      }
      const reason = typeof args.reason === 'string' && args.reason.trim() ? args.reason.trim() : null;
      const updated = {
        ...res.Item,
        status: 'Cancelled',
        reason: reason ?? res.Item.reason ?? null,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_APPOINTMENT'), Item: updated }));
      return updated;
    }

    case 'listClinicAppointments': {
      requireRole(caller, ['Receptionist', 'Doctor', 'Nurse'], 'list appointments');
      const branchIds = new Set(resolveReadBranchIds(caller, args.branchId));
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_APPOINTMENT'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      return (res.Items ?? []).filter((a) =>
        branchIds.has(effectiveBranchId(a.branchId, caller.clinicId)),
      );
    }

    case 'listClinicQueueEntries': {
      requireRole(caller, ['Receptionist', 'Doctor', 'Nurse'], 'list queue');
      const branchIds = new Set(resolveReadBranchIds(caller, args.branchId));
      const queueDate =
        typeof args.queueDate === 'string' && args.queueDate ? args.queueDate : formatIstDate();
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_QUEUE_ENTRY'),
          FilterExpression: 'clinicId = :c AND queueDate = :d',
          ExpressionAttributeValues: { ':c': caller.clinicId, ':d': queueDate },
        }),
      );
      return (res.Items ?? []).filter((q) =>
        branchIds.has(effectiveBranchId(q.branchId, caller.clinicId)),
      );
    }

    case 'updateQueueEntryStatus': {
      requireRole(caller, ['Receptionist', 'Doctor', 'Nurse'], 'update queue status');
      const id = String(args.queueEntryId ?? '');
      const status = String(args.status ?? '');
      if (!['Waiting', 'InConsult', 'Done', 'NoShow'].includes(status)) {
        throw new ValidationError('Invalid queue status.');
      }
      const existing = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_QUEUE_ENTRY'), Key: { id } }),
      );
      if (!existing.Item) throw new ValidationError('Queue entry not found.');
      requireSameClinic(caller, String(existing.Item.clinicId));
      requireAllowedBranch(caller, existing.Item.branchId);
      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_QUEUE_ENTRY'),
          Key: { id },
          UpdateExpression: 'SET #s = :s, updatedAt = :now',
          ExpressionAttributeNames: { '#s': 'status' },
          ExpressionAttributeValues: { ':s': status, ':now': now },
        }),
      );
      return { ...existing.Item, status, updatedAt: now };
    }

    case 'recordVitalsRecord': {
      requireRole(caller, ['Doctor', 'Nurse'], 'record vitals');
      const p = parseJson(args.payloadJson);
      const branchId = resolveWriteBranchId(caller, p.branchId);
      await verifyPatientInClinic(caller, String(p.patientId ?? ''));
      const weight = typeof p.weightKg === 'number' ? p.weightKg : undefined;
      const height = typeof p.heightCm === 'number' ? p.heightCm : undefined;
      const bmi =
        weight && height && height > 0
          ? Number((weight / (height / 100) ** 2).toFixed(1))
          : undefined;
      const item = {
        ...p,
        id: randomUUID(),
        clinicId: caller.clinicId,
        branchId,
        recordedById: caller.userId,
        bmi,
        recordedAt: p.recordedAt ?? now,
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_VITALS'), Item: item }));
      return item;
    }

    case 'getVitalsHistory': {
      requireRole(caller, ['Doctor', 'Nurse'], 'read vitals');
      const patientId = String(args.patientId ?? '');
      await verifyPatientInClinic(caller, patientId);
      // Why: Vitals trends support clinic-level chronic Diabetes/BP follow-ups across branches.
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_VITALS'),
          FilterExpression: 'clinicId = :c AND patientId = :p',
          ExpressionAttributeValues: { ':c': caller.clinicId, ':p': patientId },
        }),
      );
      return res.Items ?? [];
    }

    default:
      throw new ForbiddenError(`Unsupported operation: ${String(field)}`);
  }
}
