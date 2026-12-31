// File: amplify/functions/clinical-ops/dynamo_print.ts
// Purpose: Finalised-only Print Rx & Records queries and audit logging (no Draft/Superseded, no private notes, no diagnosis for Reception).

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
} from '@aws-sdk/lib-dynamodb';

import { buildAuditEntry } from './audit.ts';
import { requireRole, requireSameClinic } from './authz.ts';
import type { CareDocClient } from './dynamo_chronic.ts';
import { toLetterheadPrintAsset } from './dynamo_letterhead.ts';
import {
  type CallerContext,
  type ClinicLetterheadRecord,
  ForbiddenError,
  type LetterheadPrintAsset,
  ValidationError,
} from './types.ts';

const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(new DynamoDBClient({}));

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

/** Handles finalised printable prescriptions/documents & print audit logging for Doctor and Receptionist. */
export async function handlePrintOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
): Promise<unknown> {
  const now = new Date().toISOString();

  switch (field) {
    case 'listPrintableFinalisedItems': {
      requireRole(caller, ['Doctor', 'Receptionist'], 'list finalised printable documents');
      const isReception = caller.role === 'Receptionist';
      const byClinic = {
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      };

      const [clinicRes, staffRes, patRes, visRes, rxRes, docRes, diagRes, lhRes] = await Promise.all([
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CLINIC'), ...byClinic })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_STAFF'), ...byClinic })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_PATIENT'), ...byClinic })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_VISIT'), ...byClinic })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_PRESCRIPTION'), ...byClinic })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CLINICAL_DOCUMENT'), ...byClinic })),
        isReception
          ? Promise.resolve({ Items: [] })
          : doc.send(new ScanCommand({ TableName: tbl('TABLE_DIAGNOSIS'), ...byClinic })),
        process.env.TABLE_CLINIC_LETTERHEAD
          ? doc.send(new ScanCommand({ TableName: tbl('TABLE_CLINIC_LETTERHEAD'), ...byClinic }))
          : Promise.resolve({ Items: [] }),
      ]);

      const letterheadsById = new Map<string, LetterheadPrintAsset>();
      let activeApprovedAsset: LetterheadPrintAsset | null = null;
      const lhRows = (lhRes.Items ?? []) as unknown as ClinicLetterheadRecord[];
      lhRows.sort((a, b) => b.version - a.version);
      const signedAssets = await Promise.all(
        lhRows.map((row) => toLetterheadPrintAsset(row)),
      );
      for (const asset of signedAssets) {
        letterheadsById.set(asset.letterheadId, asset);
        if (!activeApprovedAsset && asset.status === 'Approved') {
          activeApprovedAsset = asset;
        }
      }

      const clinic = (clinicRes.Items ?? [])[0] as Record<string, unknown> | undefined;
      const doctors = (staffRes.Items ?? []).filter((s) => s.role === 'Doctor');
      const primaryDoctor = doctors[0] as Record<string, unknown> | undefined;

      const patientsById = new Map<string, Record<string, unknown>>();
      for (const p of patRes.Items ?? []) patientsById.set(String(p.id), p);

      const visitsById = new Map<string, Record<string, unknown>>();
      for (const v of visRes.Items ?? []) visitsById.set(String(v.id), v);

      const diagsByVisit = new Map<string, Record<string, unknown>>();
      if (!isReception) {
        for (const d of diagRes.Items ?? []) diagsByVisit.set(String(d.visitId), d);
      }

      const prescriptionsByVisit = new Set<string>();
      const prescriptions = (rxRes.Items ?? [])
        .filter((rx) => {
          if (rx.status !== 'Signed') return false;
          const v = visitsById.get(String(rx.visitId ?? ''));
          return v ? v.status === 'Signed' : true;
        })
        .map((rx) => {
          const visitId = String(rx.visitId ?? '');
          if (visitId) prescriptionsByVisit.add(visitId);
          const v = visitsById.get(visitId);
          const p = patientsById.get(String(rx.patientId ?? v?.patientId ?? ''));
          const diag = !isReception ? diagsByVisit.get(visitId) : undefined;
          const rawItems = rx.itemsJson;
          const parsedItems =
            typeof rawItems === 'string'
              ? JSON.parse(rawItems)
              : Array.isArray(rawItems)
                ? rawItems
                : [];
          return {
            prescriptionId: String(rx.id),
            resourceType: 'Prescription',
            visitId,
            patientId: String(rx.patientId ?? v?.patientId ?? ''),
            patientName: String(p?.name ?? 'Patient'),
            patientUhid: String(p?.uhid ?? ''),
            patientAgeYears: Number(p?.ageYears ?? 0),
            patientSex: String(p?.sex ?? ''),
            patientPhone: String(p?.phone ?? ''),
            clinicName: String(clinic?.name ?? caller.clinicId),
            clinicAddress: String(clinic?.address ?? ''),
            clinicPhone: String(clinic?.phone ?? ''),
            clinicTimings: String(clinic?.opdTimings ?? ''),
            clinicLetterhead: String(clinic?.letterheadText ?? ''),
            doctorName: String(primaryDoctor?.name ?? 'Doctor'),
            doctorRegNumber: String(primaryDoctor?.regNumber ?? ''),
            doctorQualification: String(primaryDoctor?.qualification ?? ''),
            signedAt: String(rx.signedAt ?? v?.signedAt ?? rx.updatedAt ?? ''),
            followUpDate: String(v?.followUpDate ?? ''),
            advice: String(v?.advice ?? ''),
            diagnosisText: isReception ? '' : String(diag?.description ?? ''),
            icd10Code: isReception ? '' : String(diag?.icd10Code ?? ''),
            rxLines: parsedItems,
            letterhead:
              (rx.letterheadId
                ? letterheadsById.get(String(rx.letterheadId))
                : null) ?? activeApprovedAsset,
          };
        });

      // Also include Signed Visits with "No medicines this visit" so Print Rx never stays empty!
      for (const v of visRes.Items ?? []) {
        const visitId = String(v.id ?? '');
        if (v.status !== 'Signed' || prescriptionsByVisit.has(visitId)) continue;
        const p = patientsById.get(String(v.patientId ?? ''));
        const diag = !isReception ? diagsByVisit.get(visitId) : undefined;
        prescriptions.push({
          prescriptionId: visitId,
          resourceType: 'Visit',
          visitId,
          patientId: String(v.patientId ?? ''),
          patientName: String(p?.name ?? 'Patient'),
          patientUhid: String(p?.uhid ?? ''),
          patientAgeYears: Number(p?.ageYears ?? 0),
          patientSex: String(p?.sex ?? ''),
          patientPhone: String(p?.phone ?? ''),
          clinicName: String(clinic?.name ?? caller.clinicId),
          clinicAddress: String(clinic?.address ?? ''),
          clinicPhone: String(clinic?.phone ?? ''),
          clinicTimings: String(clinic?.opdTimings ?? ''),
          clinicLetterhead: String(clinic?.letterheadText ?? ''),
          doctorName: String(primaryDoctor?.name ?? 'Doctor'),
          doctorRegNumber: String(primaryDoctor?.regNumber ?? ''),
          doctorQualification: String(primaryDoctor?.qualification ?? ''),
          signedAt: String(v.signedAt ?? v.updatedAt ?? ''),
          followUpDate: String(v.followUpDate ?? ''),
          advice: String(v.advice ?? ''),
          diagnosisText: isReception ? '' : String(diag?.description ?? ''),
          icd10Code: isReception ? '' : String(diag?.icd10Code ?? ''),
          rxLines: [],
          letterhead: activeApprovedAsset,
        });
      }
      prescriptions.sort((a, b) => b.signedAt.localeCompare(a.signedAt));

      const documents = (docRes.Items ?? [])
        .filter((d) => d.status === 'Signed')
        .map((d) => {
          const p = patientsById.get(String(d.patientId ?? ''));
          return {
            id: String(d.id),
            visitId: String(d.visitId ?? ''),
            patientId: String(d.patientId ?? ''),
            patientName: String(p?.name ?? 'Patient'),
            patientUhid: String(p?.uhid ?? ''),
            docType: String(d.docType ?? 'MedicalCertificate'),
            title: String(d.title ?? ''),
            bodyText: String(d.bodyText ?? ''),
            doctorName: String(d.doctorName ?? primaryDoctor?.name ?? 'Doctor'),
            doctorRegNumber: String(d.doctorRegNumber ?? primaryDoctor?.regNumber ?? ''),
            diagnosisSummary: isReception ? '' : String(d.diagnosisSummary ?? ''),
            restDays: typeof d.restDays === 'number' ? d.restDays : null,
            unfitFrom: d.unfitFrom ? String(d.unfitFrom) : null,
            unfitTo: d.unfitTo ? String(d.unfitTo) : null,
            signedAt: String(d.signedAt ?? d.updatedAt ?? ''),
            version: Number(d.version ?? 1),
            letterhead:
              (d.letterheadId
                ? letterheadsById.get(String(d.letterheadId))
                : null) ?? activeApprovedAsset,
          };
        })
        .sort((a, b) => b.signedAt.localeCompare(a.signedAt));

      return { prescriptions, documents };
    }

    case 'recordPrintAuditEvent': {
      requireRole(caller, ['Doctor', 'Receptionist'], 'record finalised document print');
      const resourceType = String(args.resourceType ?? '').trim();
      const resourceId = String(args.resourceId ?? '').trim();
      const detail = String(args.actionDetail ?? 'Printed patient copy').trim().slice(0, 80);
      if (
        !resourceId ||
        (resourceType !== 'Prescription' &&
          resourceType !== 'Visit' &&
          resourceType !== 'ClinicalDocument')
      ) {
        throw new ValidationError(
          'Valid resourceType (Prescription, Visit, or ClinicalDocument) and resourceId required.',
        );
      }

      const tableEnv =
        resourceType === 'Prescription'
          ? 'TABLE_PRESCRIPTION'
          : resourceType === 'Visit'
            ? 'TABLE_VISIT'
            : 'TABLE_CLINICAL_DOCUMENT';
      const res = await doc.send(
        new GetCommand({ TableName: tbl(tableEnv), Key: { id: resourceId } }),
      );
      const item = res.Item as Record<string, unknown> | undefined;
      if (!item) throw new ValidationError(`${resourceType} not found.`);
      requireSameClinic(caller, String(item.clinicId ?? ''));
      if (item.status !== 'Signed') {
        throw new ValidationError('Only finalised Signed documents can be printed.');
      }

      await doc.send(
        new PutCommand({
          TableName: tbl('TABLE_AUDIT_LOG'),
          Item: buildAuditEntry({
            id: randomUUID(),
            caller,
            action: 'FinalisedDocumentPrinted',
            resourceType,
            resourceId,
            outcome: 'Allowed',
            summary: `${caller.role} printed Signed ${resourceType} (${detail})`,
            timestamp: now,
          }),
        }),
      );
      return { recorded: true, resourceType, resourceId, printedAt: now };
    }

    default:
      throw new ForbiddenError(`Unsupported print operation: ${String(field)}`);
  }
}
