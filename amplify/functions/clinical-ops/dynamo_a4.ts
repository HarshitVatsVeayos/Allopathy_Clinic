// File: amplify/functions/clinical-ops/dynamo_a4.ts
// Purpose: Server-enforced DynamoDB handlers for A4 (Clinic, Staff, Patient lists, History, Queue, Appointments, Vitals).

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { maskPatientForRole, requireRole, requireSameClinic } from './authz.ts';
import {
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
  const res = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }),
  );
  const patient = res.Item as PatientRecord | undefined;
  if (!patient) throw new ValidationError('Patient not found.');
  requireSameClinic(caller, patient.clinicId);
  return patient;
}

/** Handles A4 queries & mutations with strict clinicId isolation and role checks. */
export async function handleA4Operation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  const now = new Date().toISOString();
  switch (field) {
    case 'getClinicSettings': {
      requireRole(caller, ['Admin', 'Doctor', 'Receptionist', 'Nurse', 'Pharmacist'], 'read clinic settings');
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_CLINIC'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      return (res.Items ?? [])[0] ?? { clinicId: caller.clinicId, name: 'VEAYOS Clinic', defaultConsultFeePaise: 50000, isActive: true };
    }
    case 'updateClinicSettings': {
      requireRole(caller, ['Admin'], 'update clinic settings');
      const p = parseJson(args.payloadJson);
      const fee = Number(p.defaultConsultFeePaise ?? 50000);
      if (!Number.isInteger(fee) || fee < 0) throw new ValidationError('defaultConsultFeePaise must be a non-negative integer.');
      const item = {
        ...p,
        id: caller.clinicId,
        clinicId: caller.clinicId,
        defaultConsultFeePaise: fee,
        isActive: p.isActive ?? true,
        updatedAt: now,
        createdAt: p.createdAt ?? now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_CLINIC'), Item: item }));
      return item;
    }
    case 'listClinicStaff': {
      requireRole(caller, ['Admin'], 'list staff');
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_STAFF'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      return res.Items ?? [];
    }
    case 'createClinicStaff': {
      requireRole(caller, ['Admin'], 'create staff');
      const p = parseJson(args.payloadJson);
      const item = {
        ...p,
        id: randomUUID(),
        clinicId: caller.clinicId,
        authUserId: String(p.authUserId ?? randomUUID()),
        isActive: p.isActive ?? true,
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_STAFF'), Item: item }));
      return item;
    }
    case 'listClinicPatients': {
      requireRole(caller, ['Admin', 'Doctor', 'Receptionist', 'Nurse', 'Pharmacist'], 'list patients');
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
      const item = { ...p, id: randomUUID(), clinicId: caller.clinicId, createdAt: now, updatedAt: now };
      await doc.send(new PutCommand({ TableName: tbl(tableKey), Item: item }));
      return item;
    }
    case 'getPatientClinicalHistory': {
      requireRole(caller, ['Doctor', 'Nurse'], 'read clinical history');
      const patientId = String(args.patientId ?? '');
      await verifyPatientInClinic(caller, patientId);
      const filter = 'clinicId = :c AND patientId = :p';
      const vals = { ':c': caller.clinicId, ':p': patientId };
      const [allergies, conditions, family, medicines, visits] = await Promise.all([
        doc.send(new ScanCommand({ TableName: tbl('TABLE_ALLERGY'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CHRONIC_CONDITION'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_FAMILY_HISTORY'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CURRENT_MEDICINE'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_VISIT'), FilterExpression: filter, ExpressionAttributeValues: vals })),
      ]);
      return {
        allergies: allergies.Items ?? [],
        chronicConditions: conditions.Items ?? [],
        familyHistory: family.Items ?? [],
        currentMedicines: medicines.Items ?? [],
        visits: visits.Items ?? [],
      };
    }
    case 'createAppointmentRecord': {
      requireRole(caller, ['Receptionist', 'Doctor'], 'create appointment');
      const p = parseJson(args.payloadJson);
      await verifyPatientInClinic(caller, String(p.patientId ?? ''));
      const item = {
        ...p,
        id: randomUUID(),
        clinicId: caller.clinicId,
        slotMinutes: Number(p.slotMinutes ?? 15),
        status: 'Scheduled',
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_APPOINTMENT'), Item: item }));
      return item;
    }
    case 'listClinicAppointments': {
      requireRole(caller, ['Receptionist', 'Doctor', 'Nurse'], 'list appointments');
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_APPOINTMENT'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      return res.Items ?? [];
    }
    case 'listClinicQueueEntries': {
      requireRole(caller, ['Receptionist', 'Doctor', 'Nurse'], 'list queue');
      const queueDate = typeof args.queueDate === 'string' && args.queueDate ? args.queueDate : formatIstDate();
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_QUEUE_ENTRY'),
          FilterExpression: 'clinicId = :c AND queueDate = :d',
          ExpressionAttributeValues: { ':c': caller.clinicId, ':d': queueDate },
        }),
      );
      return res.Items ?? [];
    }
    case 'updateQueueEntryStatus': {
      requireRole(caller, ['Receptionist', 'Doctor', 'Nurse'], 'update queue status');
      const id = String(args.queueEntryId ?? '');
      const status = String(args.status ?? '');
      if (!['Waiting', 'InConsult', 'Done', 'NoShow'].includes(status)) {
        throw new ValidationError('Invalid queue status.');
      }
      const existing = await doc.send(new GetCommand({ TableName: tbl('TABLE_QUEUE_ENTRY'), Key: { id } }));
      if (!existing.Item) throw new ValidationError('Queue entry not found.');
      requireSameClinic(caller, String(existing.Item.clinicId));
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
      await verifyPatientInClinic(caller, String(p.patientId ?? ''));
      const weight = typeof p.weightKg === 'number' ? p.weightKg : undefined;
      const height = typeof p.heightCm === 'number' ? p.heightCm : undefined;
      const bmi = weight && height && height > 0 ? Number((weight / ((height / 100) ** 2)).toFixed(1)) : undefined;
      const item = {
        ...p,
        id: randomUUID(),
        clinicId: caller.clinicId,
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
