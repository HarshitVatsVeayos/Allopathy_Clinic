// File: amplify/functions/clinical-ops/document_validation.ts
// Purpose: Server-side validation and neutral placeholder rendering for medical/fitness certificates and referrals.

import { parseIsoDateOnly } from './pharmacy_validation.ts';
import {
  type ClinicalDocType,
  type ClinicalDocumentRecord,
  ValidationError,
} from './types.ts';

const DOC_TYPES: readonly ClinicalDocType[] = [
  'MedicalCertificate',
  'FitnessCertificate',
  'ReferralLetter',
];

export interface ValidatedTemplateInput {
  templateId?: string;
  docType: ClinicalDocType;
  name: string;
  titleText: string;
  bodyTemplate: string;
  isActive: boolean;
}

export interface ValidatedDocumentDraftInput {
  documentId?: string;
  patientId: string;
  visitId: string;
  templateId?: string;
  docType: ClinicalDocType;
  title: string;
  bodyText: string;
  diagnosisSummary?: string;
  restDays?: number;
  unfitFrom?: string;
  unfitTo?: string;
  fitFrom?: string;
  referredTo?: string;
  referralReason?: string;
}

/** Validates supported clinical document types. */
export function parseDocType(raw: unknown): ClinicalDocType {
  const val = String(raw ?? '').trim() as ClinicalDocType;
  if (!DOC_TYPES.includes(val)) {
    throw new ValidationError(
      'docType must be MedicalCertificate, FitnessCertificate, or ReferralLetter.',
    );
  }
  return val;
}

/** Replaces safe template placeholders using prefilled visit & patient values. */
export function renderDocumentPlaceholders(
  bodyTemplate: string,
  vars: Record<string, string>,
): string {
  return bodyTemplate.replace(/\{\{(\w+)\}\}/g, (_m, key: string) => {
    const val = vars[key];
    return val !== undefined ? val : `{{${key}}}`;
  });
}

/**
 * Default neutral structure returned ONLY when prefilling without a saved clinic template.
 * Why: Contains no invented medical durations or clinical judgments; values come from the Visit.
 */
export function defaultStructureForDocType(docType: ClinicalDocType): {
  titleText: string;
  bodyTemplate: string;
} {
  switch (docType) {
    case 'MedicalCertificate':
      return {
        titleText: 'MEDICAL CERTIFICATE',
        bodyTemplate:
          'This is to certify that {{patientName}} ({{ageSex}}, UHID {{uhid}}) was examined on {{visitDate}}.\n' +
          'Presenting complaints: {{chiefComplaint}}\n' +
          'Clinical diagnosis: {{diagnosis}}\n' +
          'Medical advice / rest period should be entered by the treating Doctor before signing.',
      };
    case 'FitnessCertificate':
      return {
        titleText: 'MEDICAL FITNESS CERTIFICATE',
        bodyTemplate:
          'This is to certify that {{patientName}} ({{ageSex}}, UHID {{uhid}}) was examined on {{visitDate}}.\n' +
          'Assessment / Diagnosis: {{diagnosis}}\n' +
          'Fitness status and effective date should be reviewed and confirmed by the treating Doctor before signing.',
      };
    case 'ReferralLetter':
      return {
        titleText: 'REFERRAL LETTER',
        bodyTemplate:
          'Dear Doctor / Specialist,\n\n' +
          'Kindly evaluate {{patientName}} ({{ageSex}}, UHID {{uhid}}), examined on {{visitDate}}.\n' +
          'Complaints: {{chiefComplaint}}\n' +
          'Provisional / Final Diagnosis: {{diagnosis}}\n' +
          'Treatment / Advice given: {{advice}}\n\nThank you.',
      };
  }
}

/** Validates editable clinical document template fields. */
export function validateDocumentTemplateInput(
  raw: Record<string, unknown>,
): ValidatedTemplateInput {
  const docType = parseDocType(raw.docType);
  const name = String(raw.name ?? '').trim();
  const titleText = String(raw.titleText ?? '').trim();
  const bodyTemplate = String(raw.bodyTemplate ?? '').trim();
  if (name.length < 2 || name.length > 80) {
    throw new ValidationError('Template name must be 2 to 80 characters.');
  }
  if (titleText.length < 2 || titleText.length > 120) {
    throw new ValidationError('Template titleText must be 2 to 120 characters.');
  }
  if (bodyTemplate.length < 5 || bodyTemplate.length > 3000) {
    throw new ValidationError('bodyTemplate must be 5 to 3000 characters.');
  }
  const templateId =
    typeof raw.templateId === 'string' && raw.templateId.trim()
      ? raw.templateId.trim()
      : undefined;
  return {
    templateId,
    docType,
    name,
    titleText,
    bodyTemplate,
    isActive: raw.isActive === undefined ? true : Boolean(raw.isActive),
  };
}

/** Validates clinical document draft fields before persistence. */
export function validateClinicalDocumentDraftInput(
  raw: Record<string, unknown>,
): ValidatedDocumentDraftInput {
  const patientId = String(raw.patientId ?? '').trim();
  const visitId = String(raw.visitId ?? '').trim();
  if (!patientId || !visitId) {
    throw new ValidationError('patientId and visitId are required.');
  }

  const docType = parseDocType(raw.docType);
  const title = String(raw.title ?? '').trim();
  const bodyText = String(raw.bodyText ?? '').trim();
  if (title.length < 2 || title.length > 120) {
    throw new ValidationError('Document title must be 2 to 120 characters.');
  }
  if (bodyText.length < 5 || bodyText.length > 5000) {
    throw new ValidationError('Document bodyText must be 5 to 5000 characters.');
  }

  let restDays: number | undefined;
  if (raw.restDays !== undefined && raw.restDays !== null && raw.restDays !== '') {
    restDays = Number(raw.restDays);
    if (!Number.isInteger(restDays) || restDays < 1 || restDays > 365) {
      throw new ValidationError('restDays must be an integer between 1 and 365.');
    }
  }

  const optDate = (val: unknown, label: string) =>
    typeof val === 'string' && val.trim() ? parseIsoDateOnly(val, label) : undefined;
  const unfitFrom = optDate(raw.unfitFrom, 'unfitFrom');
  const unfitTo = optDate(raw.unfitTo, 'unfitTo');
  if (unfitFrom && unfitTo && unfitFrom > unfitTo) {
    throw new ValidationError('unfitFrom cannot be after unfitTo.');
  }
  const fitFrom = optDate(raw.fitFrom, 'fitFrom');

  const cleanOpt = (val: unknown, max: number, label: string) => {
    if (typeof val !== 'string' || !val.trim()) return undefined;
    const t = val.trim();
    if (t.length > max) {
      throw new ValidationError(`${label} must be ${max} characters or fewer.`);
    }
    return t;
  };

  return {
    documentId:
      typeof raw.documentId === 'string' && raw.documentId.trim()
        ? raw.documentId.trim()
        : undefined,
    patientId,
    visitId,
    templateId:
      typeof raw.templateId === 'string' && raw.templateId.trim()
        ? raw.templateId.trim()
        : undefined,
    docType,
    title,
    bodyText,
    diagnosisSummary: cleanOpt(raw.diagnosisSummary, 400, 'diagnosisSummary'),
    restDays,
    unfitFrom,
    unfitTo,
    fitFrom,
    referredTo: cleanOpt(raw.referredTo, 150, 'referredTo'),
    referralReason: cleanOpt(raw.referralReason, 400, 'referralReason'),
  };
}

/** Ensures a Draft clinical document satisfies required fields before signing. */
export function validateDocumentForSigning(doc: ClinicalDocumentRecord): void {
  if (doc.status !== 'Draft') {
    throw new ValidationError('Only Draft documents can be signed.');
  }
  if (!doc.title.trim() || !doc.bodyText.trim()) {
    throw new ValidationError('Document title and bodyText are required before signing.');
  }
  if (doc.docType === 'ReferralLetter' && !(doc.referredTo ?? '').trim()) {
    throw new ValidationError('Referral letter requires referredTo specialist or hospital.');
  }
}

/** Validates mandatory correction reason for versioning a signed clinical document. */
export function validateDocumentCorrectionReason(rawReason: unknown): string {
  const reason = String(rawReason ?? '').trim();
  if (reason.length < 3 || reason.length > 300) {
    throw new ValidationError('Correction reason must be 3 to 300 characters.');
  }
  return reason;
}
