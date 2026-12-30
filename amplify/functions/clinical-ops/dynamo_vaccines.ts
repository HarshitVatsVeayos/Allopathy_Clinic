// File: amplify/functions/clinical-ops/dynamo_vaccines.ts
// Purpose: Server-enforced clinic vaccination schedule (with Doctor approval) and patient vaccination records.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
} from '@aws-sdk/lib-dynamodb';

import { maskPatientForRole, requireRole, requireSameClinic } from './authz.ts';
import {
  computeVaccinationStatus,
  validateClinicVaccineScheduleInput,
  validatePatientVaccinationInput,
} from './chronic_vaccine_validation.ts';
import { type CareDocClient } from './dynamo_chronic.ts';
import {
  type CallerContext,
  type ClinicVaccineScheduleRecord,
  type PatientRecord,
  type PatientVaccinationRecord,
  type StaffRecord,
  ValidationError,
} from './types.ts';
import { formatIstDate } from './validation.ts';

const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(new DynamoDBClient({}));

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function parseJsonObject(raw: unknown): Record<string, unknown> {
  if (typeof raw === 'string') return JSON.parse(raw) as Record<string, unknown>;
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) {
    return raw as Record<string, unknown>;
  }
  return {};
}

/**
 * Routes ClinicVaccineSchedule and PatientVaccination queries/mutations with Doctor approval checks.
 */
export async function handleVaccineOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
): Promise<unknown> {
  const todayIst = formatIstDate();
  const now = new Date().toISOString();

  switch (field) {
    case 'listClinicVaccineSchedule': {
      requireRole(caller, ['Doctor', 'Nurse'], 'list clinic vaccine schedule');
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_CLINIC_VACCINE_SCHEDULE'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      const items = (res.Items ?? []) as unknown as ClinicVaccineScheduleRecord[];
      items.sort((a, b) => {
        const orderDiff = (a.sortOrder ?? 100) - (b.sortOrder ?? 100);
        if (orderDiff !== 0) return orderDiff;
        return a.vaccineName.localeCompare(b.vaccineName);
      });
      return items;
    }

    case 'saveClinicVaccineScheduleItem': {
      requireRole(caller, ['Doctor', 'Nurse'], 'edit clinic vaccine schedule');
      const v = validateClinicVaccineScheduleInput(parseJsonObject(args.payloadJson));

      const clinicScan = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_CLINIC_VACCINE_SCHEDULE'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      const allClinicItems = (clinicScan.Items ?? []) as unknown as ClinicVaccineScheduleRecord[];

      let existing: ClinicVaccineScheduleRecord | undefined;
      if (v.scheduleId) {
        existing = allClinicItems.find((s) => s.id === v.scheduleId);
        if (!existing) {
          const direct = await doc.send(
            new GetCommand({ TableName: tbl('TABLE_CLINIC_VACCINE_SCHEDULE'), Key: { id: v.scheduleId } }),
          );
          if (direct.Item) {
            requireSameClinic(caller, String(direct.Item.clinicId));
          }
          throw new ValidationError('Vaccine schedule item not found.');
        }
        requireSameClinic(caller, existing.clinicId);
      }

      const duplicate = allClinicItems.find(
        (s) =>
          s.id !== existing?.id &&
          s.status !== 'Archived' &&
          s.vaccineName.trim().toLowerCase() === v.vaccineName.toLowerCase() &&
          s.doseLabel.trim().toLowerCase() === v.doseLabel.toLowerCase(),
      );
      if (duplicate) {
        throw new ValidationError(
          `Vaccine "${v.vaccineName}" (${v.doseLabel}) already exists in this clinic schedule.`,
        );
      }

      // Why: Any new or edited clinic schedule entry must be reviewed and approved by a Doctor.
      const item: ClinicVaccineScheduleRecord = {
        id: existing?.id ?? randomUUID(),
        clinicId: caller.clinicId,
        vaccineName: v.vaccineName,
        doseLabel: v.doseLabel,
        scheduleNote: v.scheduleNote,
        sortOrder: v.sortOrder,
        status: 'Draft',
        version: (existing?.version ?? 0) + 1,
        editedById: caller.userId,
        editedAt: now,
        approvedById: null,
        approvedByName: null,
        approvedAt: null,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_CLINIC_VACCINE_SCHEDULE'), Item: item }));
      return item;
    }

    case 'approveClinicVaccineScheduleItem': {
      // Why: Only a Doctor is authorized to approve or archive clinic vaccination schedules.
      requireRole(caller, ['Doctor'], 'approve clinic vaccine schedule');
      const scheduleId = String(args.scheduleId ?? '').trim();
      const decision = String(args.decision ?? 'Approved').trim();
      if (!scheduleId) throw new ValidationError('scheduleId is required.');
      if (decision !== 'Approved' && decision !== 'Archived') {
        throw new ValidationError('decision must be Approved or Archived.');
      }

      const res = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_CLINIC_VACCINE_SCHEDULE'), Key: { id: scheduleId } }),
      );
      const existing = res.Item as ClinicVaccineScheduleRecord | undefined;
      if (!existing) throw new ValidationError('Vaccine schedule item not found.');
      requireSameClinic(caller, existing.clinicId);

      let doctorName = 'Doctor';
      const staffRes = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_STAFF'),
          FilterExpression: 'clinicId = :c AND #r = :doc',
          ExpressionAttributeNames: { '#r': 'role' },
          ExpressionAttributeValues: { ':c': caller.clinicId, ':doc': 'Doctor' },
        }),
      );
      const staff = (staffRes.Items ?? []) as unknown as StaffRecord[];
      const match = staff.find((s) => s.authUserId === caller.userId) ?? staff[0];
      if (match?.name) doctorName = match.name;

      const updated: ClinicVaccineScheduleRecord = {
        ...existing,
        status: decision,
        approvedById: caller.userId,
        approvedByName: doctorName,
        approvedAt: now,
        updatedAt: now,
      };
      await doc.send(
        new PutCommand({ TableName: tbl('TABLE_CLINIC_VACCINE_SCHEDULE'), Item: updated }),
      );
      return updated;
    }

    case 'recordPatientVaccination': {
      requireRole(caller, ['Doctor', 'Nurse'], 'record patient vaccination');
      const v = validatePatientVaccinationInput(parseJsonObject(args.payloadJson), todayIst);

      const patRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: v.patientId } }),
      );
      const patient = patRes.Item as PatientRecord | undefined;
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(caller, patient.clinicId);

      let existing: PatientVaccinationRecord | undefined;
      if (v.vaccinationId) {
        const res = await doc.send(
          new GetCommand({ TableName: tbl('TABLE_PATIENT_VACCINATION'), Key: { id: v.vaccinationId } }),
        );
        existing = res.Item as PatientVaccinationRecord | undefined;
        if (!existing) throw new ValidationError('Patient vaccination record not found.');
        requireSameClinic(caller, existing.clinicId);
        if (existing.patientId !== v.patientId) {
          throw new ValidationError('Vaccination record belongs to a different patient.');
        }
      }

      let scheduleItemId = existing?.scheduleItemId ?? '';
      let vaccineName = existing?.vaccineName ?? '';
      let doseLabel = existing?.doseLabel ?? '';

      if (!existing) {
        const schedRes = await doc.send(
          new GetCommand({
            TableName: tbl('TABLE_CLINIC_VACCINE_SCHEDULE'),
            Key: { id: v.scheduleItemId! },
          }),
        );
        const sched = schedRes.Item as ClinicVaccineScheduleRecord | undefined;
        if (!sched) throw new ValidationError('Clinic vaccine schedule item not found.');
        requireSameClinic(caller, sched.clinicId);
        // Why: Unapproved Draft or Archived schedule rows must not be administered or scheduled.
        if (sched.status !== 'Approved') {
          throw new ValidationError(
            `Schedule item "${sched.vaccineName} (${sched.doseLabel})" requires Doctor approval before assignment.`,
          );
        }
        scheduleItemId = sched.id;
        vaccineName = sched.vaccineName;
        doseLabel = sched.doseLabel;
      }

      const item: PatientVaccinationRecord = {
        id: existing?.id ?? randomUUID(),
        clinicId: caller.clinicId,
        patientId: v.patientId,
        scheduleItemId,
        vaccineName,
        doseLabel,
        dueDate: v.dueDate,
        givenDate: v.givenDate,
        lotOrBatch: v.lotOrBatch ?? existing?.lotOrBatch,
        notes: v.notes ?? existing?.notes,
        recordedById: existing?.recordedById ?? caller.userId,
        administeredById: v.givenDate ? (existing?.administeredById ?? caller.userId) : undefined,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_PATIENT_VACCINATION'), Item: item }));
      return {
        ...item,
        ...computeVaccinationStatus(item.dueDate, item.givenDate, todayIst),
      };
    }

    case 'listClinicPatientVaccinations': {
      requireRole(caller, ['Doctor', 'Nurse'], 'list patient vaccinations');
      const patientId = typeof args.patientId === 'string' && args.patientId.trim() ? args.patientId.trim() : null;
      if (patientId) {
        const patRes = await doc.send(
          new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }),
        );
        const patient = patRes.Item as PatientRecord | undefined;
        if (!patient) throw new ValidationError('Patient not found.');
        requireSameClinic(caller, patient.clinicId);
      }

      const [vaccRes, patScan] = await Promise.all([
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_PATIENT_VACCINATION'),
            FilterExpression: patientId ? 'clinicId = :c AND patientId = :p' : 'clinicId = :c',
            ExpressionAttributeValues: patientId
              ? { ':c': caller.clinicId, ':p': patientId }
              : { ':c': caller.clinicId },
          }),
        ),
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_PATIENT'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': caller.clinicId },
          }),
        ),
      ]);

      const patMap = new Map<string, PatientRecord>();
      for (const p of (patScan.Items ?? []) as unknown as PatientRecord[]) {
        patMap.set(p.id, maskPatientForRole(p, caller.role));
      }

      const items = ((vaccRes.Items ?? []) as unknown as PatientVaccinationRecord[]).map((rec) => {
        const pat = patMap.get(rec.patientId);
        return {
          ...rec,
          patientName: pat?.name ?? 'Unknown Patient',
          patientUhid: pat?.uhid ?? '',
          ...computeVaccinationStatus(rec.dueDate, rec.givenDate, todayIst),
        };
      });

      items.sort((a, b) => {
        const rank = (s: string) => (s === 'Overdue' ? 0 : s === 'Due' ? 1 : 2);
        const diff = rank(a.computedStatus) - rank(b.computedStatus);
        if (diff !== 0) return diff;
        return a.dueDate.localeCompare(b.dueDate);
      });
      return items;
    }

    default:
      throw new ValidationError(`Unsupported vaccination operation: ${String(field)}`);
  }
}
