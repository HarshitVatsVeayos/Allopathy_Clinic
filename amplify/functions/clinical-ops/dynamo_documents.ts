// File: amplify/functions/clinical-ops/dynamo_documents.ts
// Purpose: Doctor-only clinical document prefill from Visits and draft management (delegating sign/correct).

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
} from '@aws-sdk/lib-dynamodb';

import {
  effectiveBranchId,
  requireAllowedBranch,
  requireRole,
  requireSameClinic,
  resolveReadBranchIds,
} from './authz.ts';
import { type CareDocClient } from './dynamo_chronic.ts';
import {
  createClinicalDocumentCorrectionOp,
  getClinicalDocumentPrintBundleOp,
  signClinicalDocumentOp,
} from './dynamo_doc_signing.ts';
import {
  listClinicDocumentTemplatesOp,
  resolveDoctorIdentity,
  saveClinicDocumentTemplateOp,
} from './dynamo_doc_templates.ts';
import {
  defaultStructureForDocType,
  parseDocType,
  renderDocumentPlaceholders,
  validateClinicalDocumentDraftInput,
} from './document_validation.ts';
import {
  type CallerContext,
  type ClinicalDocumentRecord,
  type DiagnosisRecord,
  type DocumentTemplateRecord,
  type PatientRecord,
  ValidationError,
  type VisitRecord,
} from './types.ts';
import { formatIstDate } from './validation.ts';

const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(
  new DynamoDBClient({}),
);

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
 * Routes ClinicalDocument and DocumentTemplate operations strictly for Doctor role.
 * Why: Only Doctors may author, prefill, sign, and issue corrected versions; private notes are never read.
 */
export async function handleDocumentOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
): Promise<unknown> {
  const now = new Date().toISOString();

  switch (field) {
    case 'listClinicDocumentTemplates':
      return listClinicDocumentTemplatesOp(caller, args.docType, doc);

    case 'saveClinicDocumentTemplate':
      return saveClinicDocumentTemplateOp(
        caller,
        parseJsonObject(args.payloadJson),
        doc,
      );

    case 'prepareDocumentFromVisit': {
      requireRole(caller, ['Doctor'], 'prefill document from visit');
      const visitId = String(args.visitId ?? '').trim();
      if (!visitId) throw new ValidationError('visitId is required.');
      const docType = parseDocType(args.docType);
      const templateId =
        typeof args.templateId === 'string' && args.templateId.trim()
          ? args.templateId.trim()
          : undefined;

      // Why: Intentionally never read TABLE_PRIVATE_NOTE so Doctor private notes cannot leak into documents.
      const vRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_VISIT'), Key: { id: visitId } }),
      );
      const visit = vRes.Item as VisitRecord | undefined;
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(caller, visit.clinicId);
      requireAllowedBranch(caller, visit.branchId);

      const [patRes, diagRes, tplRes, docIdentity] = await Promise.all([
        doc.send(
          new GetCommand({
            TableName: tbl('TABLE_PATIENT'),
            Key: { id: visit.patientId },
          }),
        ),
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_DIAGNOSIS'),
            FilterExpression: 'clinicId = :c AND visitId = :v',
            ExpressionAttributeValues: { ':c': caller.clinicId, ':v': visitId },
          }),
        ),
        templateId
          ? doc.send(
              new GetCommand({
                TableName: tbl('TABLE_DOCUMENT_TEMPLATE'),
                Key: { id: templateId },
              }),
            )
          : Promise.resolve({ Item: undefined }),
        resolveDoctorIdentity(caller, doc),
      ]);

      const patient = patRes.Item as PatientRecord | undefined;
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(caller, patient.clinicId);

      let titleText: string;
      let bodyTemplate: string;
      if (tplRes.Item) {
        const tpl = tplRes.Item as unknown as DocumentTemplateRecord;
        requireSameClinic(caller, tpl.clinicId);
        if (tpl.docType !== docType) {
          throw new ValidationError('Selected template does not match docType.');
        }
        titleText = tpl.titleText;
        bodyTemplate = tpl.bodyTemplate;
      } else {
        const def = defaultStructureForDocType(docType);
        titleText = def.titleText;
        bodyTemplate = def.bodyTemplate;
      }

      const diagnoses = (diagRes.Items ?? []) as unknown as DiagnosisRecord[];
      const diagnosisSummary =
        diagnoses
          .map((d) =>
            d.icd10Code ? `${d.description} [${d.icd10Code}]` : d.description,
          )
          .join('; ') || 'Under clinical evaluation';
      const visitDateRaw = String(
        visit.signedAt ?? (visit as { createdAt?: string }).createdAt ?? '',
      );
      const visitDate =
        visitDateRaw.length >= 10
          ? visitDateRaw.substring(0, 10)
          : formatIstDate();

      const vars = {
        patientName: patient.name,
        ageSex: `${patient.ageYears}y / ${patient.sex}`,
        uhid: patient.uhid,
        visitDate,
        chiefComplaint: visit.chiefComplaint?.trim() || 'Clinical consultation',
        diagnosis: diagnosisSummary,
        advice: visit.advice?.trim() || 'As advised in prescription',
        doctorName: docIdentity.doctorName,
        doctorRegNumber: docIdentity.doctorRegNumber,
      };

      return {
        patientId: patient.id,
        visitId: visit.id,
        templateId: templateId ?? null,
        docType,
        title: renderDocumentPlaceholders(titleText, vars),
        bodyText: renderDocumentPlaceholders(bodyTemplate, vars),
        diagnosisSummary,
        doctorName: docIdentity.doctorName,
        doctorRegNumber: docIdentity.doctorRegNumber,
      };
    }

    case 'listPatientClinicalDocuments': {
      requireRole(caller, ['Doctor'], 'list patient clinical documents');
      const branchIds = new Set(resolveReadBranchIds(caller, args.branchId));
      const patientId = String(args.patientId ?? '').trim();
      if (!patientId) throw new ValidationError('patientId is required.');
      const patRes = await doc.send(
        new GetCommand({
          TableName: tbl('TABLE_PATIENT'),
          Key: { id: patientId },
        }),
      );
      const patient = patRes.Item as PatientRecord | undefined;
      if (!patient) throw new ValidationError('Patient not found.');
      requireSameClinic(caller, patient.clinicId);

      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_CLINICAL_DOCUMENT'),
          FilterExpression: 'clinicId = :c AND patientId = :p',
          ExpressionAttributeValues: { ':c': caller.clinicId, ':p': patientId },
        }),
      );
      const docs = ((res.Items ?? []) as unknown as ClinicalDocumentRecord[]).filter((d) =>
        branchIds.has(effectiveBranchId(d.branchId, caller.clinicId)),
      );
      docs.sort((a, b) => {
        const dtDiff = String(b.updatedAt ?? b.createdAt ?? '').localeCompare(
          String(a.updatedAt ?? a.createdAt ?? ''),
        );
        if (dtDiff !== 0) return dtDiff;
        return b.version - a.version;
      });
      return docs;
    }

    case 'saveClinicalDocumentDraft': {
      requireRole(caller, ['Doctor'], 'save clinical document draft');
      const v = validateClinicalDocumentDraftInput(
        parseJsonObject(args.payloadJson),
      );

      const [patRes, visRes] = await Promise.all([
        doc.send(
          new GetCommand({
            TableName: tbl('TABLE_PATIENT'),
            Key: { id: v.patientId },
          }),
        ),
        doc.send(
          new GetCommand({
            TableName: tbl('TABLE_VISIT'),
            Key: { id: v.visitId },
          }),
        ),
      ]);
      const patient = patRes.Item as PatientRecord | undefined;
      const visit = visRes.Item as VisitRecord | undefined;
      if (!patient) throw new ValidationError('Patient not found.');
      if (!visit) throw new ValidationError('Visit not found.');
      requireSameClinic(caller, patient.clinicId);
      requireSameClinic(caller, visit.clinicId);
      const branchId = requireAllowedBranch(caller, visit.branchId);
      if (visit.patientId !== v.patientId) {
        throw new ValidationError('Visit does not belong to selected patient.');
      }

      let existing: ClinicalDocumentRecord | undefined;
      if (v.documentId) {
        const dRes = await doc.send(
          new GetCommand({
            TableName: tbl('TABLE_CLINICAL_DOCUMENT'),
            Key: { id: v.documentId },
          }),
        );
        existing = dRes.Item as ClinicalDocumentRecord | undefined;
        if (!existing) throw new ValidationError('Document not found.');
        requireSameClinic(caller, existing.clinicId);
        requireAllowedBranch(caller, existing.branchId);
        // Why: Signed and Superseded documents are immutable; corrections create a new version.
        if (existing.status !== 'Draft') {
          throw new ValidationError(
            'Signed or superseded documents cannot be edited; create a correction version.',
          );
        }
      }

      const item: ClinicalDocumentRecord = {
        id: existing?.id ?? randomUUID(),
        clinicId: caller.clinicId,
        branchId,
        patientId: v.patientId,
        visitId: v.visitId,
        templateId: v.templateId ?? existing?.templateId ?? null,
        docType: existing ? existing.docType : v.docType,
        version: existing?.version ?? 1,
        parentDocumentId: existing?.parentDocumentId ?? null,
        status: 'Draft',
        title: v.title,
        bodyText: v.bodyText,
        diagnosisSummary: v.diagnosisSummary ?? null,
        restDays: v.restDays ?? null,
        unfitFrom: v.unfitFrom ?? null,
        unfitTo: v.unfitTo ?? null,
        fitFrom: v.fitFrom ?? null,
        referredTo: v.referredTo ?? null,
        referralReason: v.referralReason ?? null,
        doctorId: existing?.doctorId ?? caller.userId,
        correctionReason: existing?.correctionReason ?? null,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      };
      await doc.send(
        new PutCommand({
          TableName: tbl('TABLE_CLINICAL_DOCUMENT'),
          Item: item,
        }),
      );
      return item;
    }

    case 'signClinicalDocument':
      return signClinicalDocumentOp(caller, args, doc);

    case 'createClinicalDocumentCorrection':
      return createClinicalDocumentCorrectionOp(caller, args, doc);

    case 'getClinicalDocumentPrintBundle':
      return getClinicalDocumentPrintBundleOp(caller, args, doc);

    default:
      throw new ValidationError(
        `Unsupported document operation: ${String(field)}`,
      );
  }
}
