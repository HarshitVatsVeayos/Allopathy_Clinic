// File: amplify/functions/clinical-ops/dynamo_chronic.ts
// Purpose: Server-enforced Diabetes and BP follow-up plan, readings summary, and overdue list handlers.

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
  computeFollowUpTiming,
  validateChronicFollowUpInput,
} from './chronic_vaccine_validation.ts';
import {
  type CallerContext,
  type ChronicFollowUpPlanRecord,
  type PatientRecord,
  ValidationError,
} from './types.ts';
import { formatIstDate } from './validation.ts';

/** Minimal DynamoDB document client contract shared with unit test mocks. */
export interface CareDocClient {
  send(command: unknown): Promise<{
    Item?: Record<string, unknown>;
    Items?: Array<Record<string, unknown>>;
  }>;
}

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

function enrichPlan(
  plan: ChronicFollowUpPlanRecord,
  todayIst: string,
): Record<string, unknown> {
  const timing = computeFollowUpTiming(plan.status, plan.nextReviewDate, todayIst);
  return { ...plan, ...timing };
}

/**
 * Routes Diabetes & BP follow-up queries/mutations with strict clinicId, role, and DPDP checks.
 */
export async function handleChronicOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
): Promise<unknown> {
  const todayIst = formatIstDate();
  const now = new Date().toISOString();

  switch (field) {
    case 'saveChronicFollowUpPlan': {
      requireRole(caller, ['Doctor', 'Nurse'], 'save chronic follow-up plan');
      const v = validateChronicFollowUpInput(parseJsonObject(args.payloadJson), caller.role);

      const patRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: v.patientId } }),
      );
      const patient = patRes.Item as PatientRecord | undefined;
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(caller, patient.clinicId);

      let existing: ChronicFollowUpPlanRecord | undefined;
      if (v.planId) {
        const res = await doc.send(
          new GetCommand({ TableName: tbl('TABLE_CHRONIC_FOLLOW_UP'), Key: { id: v.planId } }),
        );
        existing = res.Item as ChronicFollowUpPlanRecord | undefined;
        if (!existing) throw new ValidationError('Follow-up plan not found.');
        requireSameClinic(caller, existing.clinicId);
        if (existing.patientId !== v.patientId) {
          throw new ValidationError('Follow-up plan does not belong to selected patient.');
        }
      } else {
        // Why: Keep at most one active/paused plan per (patient, program) so overdue lists stay deduplicated.
        const existingScan = await doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_CHRONIC_FOLLOW_UP'),
            FilterExpression: 'clinicId = :c AND patientId = :p AND program = :pg',
            ExpressionAttributeValues: {
              ':c': caller.clinicId,
              ':p': v.patientId,
              ':pg': v.program,
            },
          }),
        );
        const candidates = (existingScan.Items ?? []) as unknown as ChronicFollowUpPlanRecord[];
        existing = candidates.find((p) => p.status !== 'Completed');
      }

      const item: ChronicFollowUpPlanRecord = {
        id: existing?.id ?? randomUUID(),
        clinicId: caller.clinicId,
        patientId: v.patientId,
        program: v.program,
        nextReviewDate: v.nextReviewDate,
        lastReviewedAt: v.lastReviewedAt ?? existing?.lastReviewedAt,
        targetNote:
          caller.role === 'Doctor'
            ? (v.targetNote !== undefined ? (v.targetNote || undefined) : existing?.targetNote)
            : existing?.targetNote,
        notes: v.notes ?? existing?.notes,
        status: v.status,
        recordedById: existing?.recordedById ?? caller.userId,
        updatedById: caller.userId,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_CHRONIC_FOLLOW_UP'), Item: item }));
      return enrichPlan(item, todayIst);
    }

    case 'getChronicCarePatientSummary': {
      requireRole(caller, ['Doctor', 'Nurse'], 'view Diabetes & BP follow-up summary');
      const patientId = String(args.patientId ?? '').trim();
      if (!patientId) throw new ValidationError('patientId is required.');

      const patRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_PATIENT'), Key: { id: patientId } }),
      );
      const patient = patRes.Item as PatientRecord | undefined;
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(caller, patient.clinicId);

      const filter = 'clinicId = :c AND patientId = :p';
      const vals = { ':c': caller.clinicId, ':p': patientId };
      const [plansRes, vitalsRes, labsRes] = await Promise.all([
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CHRONIC_FOLLOW_UP'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_VITALS'), FilterExpression: filter, ExpressionAttributeValues: vals })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_LAB_RESULT'), FilterExpression: filter, ExpressionAttributeValues: vals })),
      ]);

      const plans = ((plansRes.Items ?? []) as unknown as ChronicFollowUpPlanRecord[])
        .map((p) => enrichPlan(p, todayIst))
        .sort((a, b) => String(a.nextReviewDate).localeCompare(String(b.nextReviewDate)));

      // Chronological order so trend charts plot oldest -> latest.
      const vitals = (vitalsRes.Items ?? []).sort((a, b) =>
        String(a.recordedAt ?? '').localeCompare(String(b.recordedAt ?? '')),
      );
      const labResults = (labsRes.Items ?? [])
        .map((r) => ({
          id: r.id,
          testName: r.testName,
          valueText: r.valueText,
          valueNumeric: r.valueNumeric ?? null,
          unit: r.unit ?? null,
          referenceRange: r.referenceRange ?? null,
          abnormalFlag: r.abnormalFlag ?? 'NotSpecified',
          resultDate: r.resultDate,
        }))
        .sort((a, b) => String(a.resultDate ?? '').localeCompare(String(b.resultDate ?? '')));

      return {
        patient: maskPatientForRole(patient, caller.role),
        todayIst,
        plans,
        vitals,
        labResults,
      };
    }

    case 'listChronicOverdueFollowUps': {
      requireRole(caller, ['Doctor', 'Nurse'], 'list chronic overdue follow-ups');
      const programFilter = typeof args.program === 'string' && args.program.trim() ? args.program.trim() : null;
      const filterMode = typeof args.filter === 'string' && args.filter.trim() ? args.filter.trim() : 'Overdue';

      const [plansRes, patientsRes, vitalsRes] = await Promise.all([
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CHRONIC_FOLLOW_UP'), FilterExpression: 'clinicId = :c', ExpressionAttributeValues: { ':c': caller.clinicId } })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_PATIENT'), FilterExpression: 'clinicId = :c', ExpressionAttributeValues: { ':c': caller.clinicId } })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_VITALS'), FilterExpression: 'clinicId = :c', ExpressionAttributeValues: { ':c': caller.clinicId } })),
      ]);

      const patientMap = new Map<string, PatientRecord>();
      for (const p of (patientsRes.Items ?? []) as unknown as PatientRecord[]) {
        patientMap.set(p.id, maskPatientForRole(p, caller.role));
      }

      const latestVitals = new Map<string, Record<string, unknown>>();
      for (const v of vitalsRes.Items ?? []) {
        const pid = String(v.patientId ?? '');
        const prev = latestVitals.get(pid);
        if (!prev || String(v.recordedAt ?? '') > String(prev.recordedAt ?? '')) {
          latestVitals.set(pid, v);
        }
      }

      const rows: Array<Record<string, unknown>> = [];
      for (const plan of (plansRes.Items ?? []) as unknown as ChronicFollowUpPlanRecord[]) {
        if (plan.status !== 'Active') continue;
        if (programFilter && programFilter !== 'All' && plan.program !== programFilter && plan.program !== 'Both') {
          continue;
        }
        const enriched = enrichPlan(plan, todayIst);
        const bucket = String(enriched.dueBucket);
        if (filterMode === 'Overdue' && bucket !== 'Overdue') continue;
        if (filterMode === 'DueSoon' && bucket !== 'Overdue' && bucket !== 'DueToday' && bucket !== 'DueSoon') {
          continue;
        }

        const pat = patientMap.get(plan.patientId);
        const lv = latestVitals.get(plan.patientId);
        rows.push({
          ...enriched,
          patientName: pat?.name ?? 'Unknown Patient',
          patientUhid: pat?.uhid ?? '',
          patientPhoneMasked: pat?.phone ?? '',
          latestBp:
            lv?.bpSystolic != null && lv?.bpDiastolic != null
              ? `${lv.bpSystolic}/${lv.bpDiastolic} mmHg`
              : null,
          latestSugar:
            lv?.bloodSugarMgDl != null
              ? `${lv.bloodSugarMgDl} mg/dL (${lv.sugarType ?? 'Random'})`
              : null,
          latestVitalsAt: lv?.recordedAt ?? null,
        });
      }

      rows.sort((a, b) => {
        const diffOverdue = Number(b.daysOverdue ?? 0) - Number(a.daysOverdue ?? 0);
        if (diffOverdue !== 0) return diffOverdue;
        return String(a.nextReviewDate).localeCompare(String(b.nextReviewDate));
      });
      return rows;
    }

    default:
      throw new ValidationError(`Unsupported chronic operation: ${String(field)}`);
  }
}
