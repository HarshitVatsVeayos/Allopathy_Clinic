// File: amplify/functions/clinical-ops/dynamo_consult.ts
// Purpose: Server-enforced Consultation ops with strict clinicId isolation.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import {
  requireRole,
  requireSameClinic,
} from './authz.ts';
import { autoLearnMedicinesToClinicCatalog } from './dynamo_settings.ts';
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

/** Handles consultation queries & mutations with strict clinicId isolation. */
export async function handleConsultOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  const now = new Date().toISOString();
  switch (field) {
    case 'getConsultationBundle': {
      requireRole(caller, ['Doctor'], 'read consultation bundle');
      const visitId = String(args.visitId ?? '');
      const vRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_VISIT'), Key: { id: visitId } }),
      );
      const visit = vRes.Item as VisitRecord | undefined;
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(caller, visit.clinicId);

      const filter = 'clinicId = :c AND visitId = :v';
      const vals = { ':c': caller.clinicId, ':v': visitId };
      const [diagRes, rxRes, noteRes] = await Promise.all([
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_DIAGNOSIS'),
            FilterExpression: filter,
            ExpressionAttributeValues: vals,
          }),
        ),
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_PRESCRIPTION'),
            FilterExpression: filter,
            ExpressionAttributeValues: vals,
          }),
        ),
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_PRIVATE_NOTE'),
            FilterExpression: filter,
            ExpressionAttributeValues: vals,
          }),
        ),
      ]);
      return {
        visit,
        diagnoses: diagRes.Items ?? [],
        prescription: (rxRes.Items ?? [])[0] ?? null,
        privateNote: (noteRes.Items ?? [])[0] ?? null,
      };
    }

    case 'saveConsultationDraft': {
      requireRole(caller, ['Doctor'], 'save consultation draft');
      const p = parseJson(args.payloadJson);
      const patientId = String(p.patientId ?? '');
      const patRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }),
      );
      const patient = patRes.Item as PatientRecord | undefined;
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(caller, patient.clinicId);

      let visitId = typeof p.visitId === 'string' && p.visitId ? p.visitId : '';
      if (visitId) {
        const existingRes = await doc.send(
          new GetCommand({ TableName: tbl('TABLE_VISIT'), Key: { id: visitId } }),
        );
        const existing = existingRes.Item as VisitRecord | undefined;
        if (!existing) throw new ValidationError('Visit not found.');
        requireSameClinic(caller, existing.clinicId);
        if (existing.status !== 'Draft') {
          throw new ValidationError('Signed visits cannot be edited; create a correction version.');
        }
      } else {
        visitId = randomUUID();
      }

      const visit = {
        id: visitId,
        clinicId: caller.clinicId,
        patientId,
        doctorId: caller.userId,
        queueEntryId: p.queueEntryId ?? null,
        version: Number(p.version ?? 1),
        status: 'Draft',
        noteMode: p.noteMode === 'FreeText' ? 'FreeText' : 'Structured',
        chiefComplaint: p.chiefComplaint ?? '',
        onset: p.onset ?? '',
        duration: p.duration ?? '',
        severity: p.severity ?? '',
        aggravatingFactors: p.aggravatingFactors ?? '',
        relievingFactors: p.relievingFactors ?? '',
        historyNotes: p.historyNotes ?? '',
        examinationNotes: p.examinationNotes ?? '',
        advice: p.advice ?? '',
        followUpDate: p.followUpDate ?? null,
        createdAt: p.createdAt ?? now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_VISIT'), Item: visit }));

      if (typeof p.diagnosisText === 'string' && p.diagnosisText.trim()) {
        const diag = {
          id: typeof p.diagnosisId === 'string' && p.diagnosisId ? p.diagnosisId : randomUUID(),
          clinicId: caller.clinicId,
          visitId,
          description: p.diagnosisText.trim(),
          icd10Code: typeof p.icd10Code === 'string' && p.icd10Code ? p.icd10Code : null,
          type: p.diagnosisType === 'Final' ? 'Final' : 'Provisional',
          createdAt: now,
          updatedAt: now,
        };
        await doc.send(new PutCommand({ TableName: tbl('TABLE_DIAGNOSIS'), Item: diag }));
      }

      if (typeof p.privateNoteText === 'string') {
        const noteItem = {
          id:
            typeof p.privateNoteId === 'string' && p.privateNoteId
              ? p.privateNoteId
              : `pnote-${visitId}`,
          clinicId: caller.clinicId,
          visitId,
          doctorId: caller.userId,
          noteText: p.privateNoteText,
          createdAt: now,
          updatedAt: now,
        };
        await doc.send(new PutCommand({ TableName: tbl('TABLE_PRIVATE_NOTE'), Item: noteItem }));
      }

      if (Array.isArray(p.rxLines) && p.rxLines.length > 0) {
        await autoLearnMedicinesToClinicCatalog(
          caller,
          p.rxLines as Array<Record<string, unknown>>,
          doc,
        );
      }

      return visit;
    }

    case 'signVisit': {
      requireRole(caller, ['Doctor'], 'sign visit');
      const visitId = String(args.visitId ?? '');
      const vRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_VISIT'), Key: { id: visitId } }),
      );
      const visit = vRes.Item as VisitRecord | undefined;
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(caller, visit.clinicId);
      if (visit.status !== 'Draft') {
        throw new ValidationError('Only Draft visits can be signed.');
      }
      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_VISIT'),
          Key: { id: visitId },
          UpdateExpression: 'SET #s = :signed, signedAt = :now, signedById = :doc, updatedAt = :now',
          ExpressionAttributeNames: { '#s': 'status' },
          ExpressionAttributeValues: { ':signed': 'Signed', ':now': now, ':doc': caller.userId },
        }),
      );
      return { ...visit, status: 'Signed', signedAt: now, signedById: caller.userId };
    }

    case 'listDoctorTemplates': {
      requireRole(caller, ['Doctor'], 'list templates');
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_PRESCRIPTION_TEMPLATE'),
          FilterExpression: 'clinicId = :c AND doctorId = :d',
          ExpressionAttributeValues: { ':c': caller.clinicId, ':d': caller.userId },
        }),
      );
      return res.Items ?? [];
    }

    case 'savePrescriptionTemplate': {
      requireRole(caller, ['Doctor'], 'save template');
      const p = parseJson(args.payloadJson);
      const name = String(p.name ?? '').trim();
      if (!name) throw new ValidationError('Template name is required.');
      const item = {
        id: typeof p.id === 'string' && p.id ? p.id : randomUUID(),
        clinicId: caller.clinicId,
        doctorId: caller.userId,
        name,
        isFavourite: Boolean(p.isFavourite ?? true),
        advice: p.advice ?? '',
        itemsJson: typeof p.itemsJson === 'string' ? p.itemsJson : JSON.stringify(p.items ?? []),
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_PRESCRIPTION_TEMPLATE'), Item: item }));
      return item;
    }

    case 'listClinicMedicines': {
      requireRole(caller, ['Doctor', 'Pharmacist'], 'list medicines');
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_MEDICINE'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      return res.Items ?? [];
    }

    default:
      throw new ForbiddenError(`Unsupported operation: ${String(field)}`);
  }
}
