// File: amplify/functions/clinical-ops/dynamo_doc_templates.ts
// Purpose: Doctor-only editable DocumentTemplate CRUD and authoritative Staff doctor identity lookup.

import { randomUUID } from 'node:crypto';
import { GetCommand, PutCommand, ScanCommand } from '@aws-sdk/lib-dynamodb';

import { requireRole, requireSameClinic } from './authz.ts';
import { type CareDocClient } from './dynamo_chronic.ts';
import {
  parseDocType,
  validateDocumentTemplateInput,
} from './document_validation.ts';
import {
  type CallerContext,
  type DocumentTemplateRecord,
  type StaffRecord,
  ValidationError,
} from './types.ts';

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

/** Resolves the clinic Doctor's display name and registration number from Staff. */
export async function resolveDoctorIdentity(
  caller: CallerContext,
  doc: CareDocClient,
): Promise<{ doctorName: string; doctorRegNumber: string }> {
  const staffRes = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_STAFF'),
      FilterExpression: 'clinicId = :c AND #r = :doc',
      ExpressionAttributeNames: { '#r': 'role' },
      ExpressionAttributeValues: { ':c': caller.clinicId, ':doc': 'Doctor' },
    }),
  );
  const staffList = (staffRes.Items ?? []) as unknown as StaffRecord[];
  const matched =
    staffList.find((s) => s.authUserId === caller.userId) ?? staffList[0];
  return {
    doctorName: matched?.name?.trim() || 'Clinic Doctor',
    doctorRegNumber: matched?.regNumber?.trim() || 'Reg. Pending',
  };
}

/** Lists Doctor-editable templates for Medical Certificates, Fitness Certificates, and Referrals. */
export async function listClinicDocumentTemplatesOp(
  caller: CallerContext,
  docTypeRaw: unknown,
  doc: CareDocClient,
): Promise<DocumentTemplateRecord[]> {
  requireRole(caller, ['Doctor'], 'list document templates');
  const docTypeFilter =
    typeof docTypeRaw === 'string' && docTypeRaw.trim()
      ? parseDocType(docTypeRaw)
      : null;

  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_DOCUMENT_TEMPLATE'),
      FilterExpression: 'clinicId = :c',
      ExpressionAttributeValues: { ':c': caller.clinicId },
    }),
  );
  const items = ((res.Items ?? []) as unknown as DocumentTemplateRecord[]).filter(
    (t) => !docTypeFilter || t.docType === docTypeFilter,
  );
  items.sort((a, b) => a.name.localeCompare(b.name));
  return items;
}

/** Creates or updates a clinic document template (Doctor only). */
export async function saveClinicDocumentTemplateOp(
  caller: CallerContext,
  payload: Record<string, unknown>,
  doc: CareDocClient,
): Promise<DocumentTemplateRecord> {
  requireRole(caller, ['Doctor'], 'save document template');
  const v = validateDocumentTemplateInput(payload);
  const now = new Date().toISOString();

  const existingScan = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_DOCUMENT_TEMPLATE'),
      FilterExpression: 'clinicId = :c',
      ExpressionAttributeValues: { ':c': caller.clinicId },
    }),
  );
  const clinicTemplates = (existingScan.Items ?? []) as unknown as DocumentTemplateRecord[];

  let existing: DocumentTemplateRecord | undefined;
  if (v.templateId) {
    existing = clinicTemplates.find((t) => t.id === v.templateId);
    if (!existing) {
      const getRes = await doc.send(
        new GetCommand({
          TableName: tbl('TABLE_DOCUMENT_TEMPLATE'),
          Key: { id: v.templateId },
        }),
      );
      if (getRes.Item) {
        requireSameClinic(caller, String(getRes.Item.clinicId));
      }
      throw new ValidationError('Document template not found.');
    }
    requireSameClinic(caller, existing.clinicId);
  }

  const dup = clinicTemplates.find(
    (t) =>
      t.id !== existing?.id &&
      t.docType === v.docType &&
      t.name.trim().toLowerCase() === v.name.toLowerCase(),
  );
  if (dup) {
    throw new ValidationError(
      `Template "${v.name}" already exists for ${v.docType}.`,
    );
  }

  const item: DocumentTemplateRecord = {
    id: existing?.id ?? randomUUID(),
    clinicId: caller.clinicId,
    docType: v.docType,
    name: v.name,
    titleText: v.titleText,
    bodyTemplate: v.bodyTemplate,
    isActive: v.isActive,
    editedById: caller.userId,
    createdAt: existing?.createdAt ?? now,
    updatedAt: now,
  };
  await doc.send(
    new PutCommand({ TableName: tbl('TABLE_DOCUMENT_TEMPLATE'), Item: item }),
  );
  return item;
}
