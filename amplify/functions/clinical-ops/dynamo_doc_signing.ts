// File: amplify/functions/clinical-ops/dynamo_doc_signing.ts
// Purpose: Doctor-only document signing, atomic versioned corrections, and zero-private-note print bundles.

import { randomUUID } from 'node:crypto';
import {
  GetCommand,
  ScanCommand,
  TransactWriteCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { buildAuditEntry } from './audit.ts';
import {
  requireAllowedBranch,
  requireRole,
  requireSameClinic,
} from './authz.ts';
import { type CareDocClient } from './dynamo_chronic.ts';
import { resolveDoctorIdentity } from './dynamo_doc_templates.ts';
import {
  validateDocumentCorrectionReason,
  validateDocumentForSigning,
} from './document_validation.ts';
import {
  type CallerContext,
  type ClinicalDocumentRecord,
  type PatientRecord,
  ValidationError,
} from './types.ts';

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

/** Stamps Doctor signature and registration number, locking the document as Signed. */
export async function signClinicalDocumentOp(
  caller: CallerContext,
  args: Record<string, unknown>,
  doc: CareDocClient,
): Promise<ClinicalDocumentRecord> {
  requireRole(caller, ['Doctor'], 'sign clinical document');
  const documentId = String(args.documentId ?? '').trim();
  if (!documentId) throw new ValidationError('documentId is required.');

  const dRes = await doc.send(
    new GetCommand({
      TableName: tbl('TABLE_CLINICAL_DOCUMENT'),
      Key: { id: documentId },
    }),
  );
  const existing = dRes.Item as ClinicalDocumentRecord | undefined;
  if (!existing) throw new ValidationError('Document not found.');
  requireSameClinic(caller, existing.clinicId);
  requireAllowedBranch(caller, existing.branchId);
  validateDocumentForSigning(existing);

  const now = new Date().toISOString();
  const { doctorName, doctorRegNumber } = await resolveDoctorIdentity(caller, doc);
  const sigRaw =
    typeof args.signatureText === 'string' && args.signatureText.trim()
      ? args.signatureText.trim()
      : `Digitally signed by ${doctorName}`;
  if (sigRaw.length > 160) {
    throw new ValidationError('signatureText must be 160 characters or fewer.');
  }

  await doc.send(
    new UpdateCommand({
      TableName: tbl('TABLE_CLINICAL_DOCUMENT'),
      Key: { id: documentId },
      UpdateExpression:
        'SET #s = :signed, doctorName = :dn, doctorRegNumber = :reg, signatureLabel = :sig, signedAt = :at, signedById = :uid, updatedAt = :at',
      ExpressionAttributeNames: { '#s': 'status' },
      ExpressionAttributeValues: {
        ':signed': 'Signed',
        ':dn': doctorName,
        ':reg': doctorRegNumber,
        ':sig': sigRaw,
        ':at': now,
        ':uid': caller.userId,
      },
    }),
  );
  return {
    ...existing,
    status: 'Signed',
    doctorName,
    doctorRegNumber,
    signatureLabel: sigRaw,
    signedAt: now,
    signedById: caller.userId,
    updatedAt: now,
  };
}

/** Atomically supersedes a Signed document and creates Draft v(n+1) plus an AuditLog row. */
export async function createClinicalDocumentCorrectionOp(
  caller: CallerContext,
  args: Record<string, unknown>,
  doc: CareDocClient,
): Promise<ClinicalDocumentRecord> {
  requireRole(caller, ['Doctor'], 'create document correction');
  const documentId = String(args.documentId ?? '').trim();
  if (!documentId) throw new ValidationError('documentId is required.');
  const reason = validateDocumentCorrectionReason(args.reason);

  const dRes = await doc.send(
    new GetCommand({
      TableName: tbl('TABLE_CLINICAL_DOCUMENT'),
      Key: { id: documentId },
    }),
  );
  const oldDoc = dRes.Item as ClinicalDocumentRecord | undefined;
  if (!oldDoc) throw new ValidationError('Document not found.');
  requireSameClinic(caller, oldDoc.clinicId);
  const branchId = requireAllowedBranch(caller, oldDoc.branchId);
  if (oldDoc.status !== 'Signed') {
    throw new ValidationError(
      'Only Signed documents can be corrected into a new version.',
    );
  }

  const now = new Date().toISOString();
  const newId = randomUUID();
  const newDoc: ClinicalDocumentRecord = {
    ...oldDoc,
    id: newId,
    branchId,
    version: oldDoc.version + 1,
    parentDocumentId: oldDoc.id,
    status: 'Draft',
    doctorName: null,
    doctorRegNumber: null,
    signatureLabel: null,
    signedAt: null,
    signedById: null,
    correctionReason: reason,
    createdAt: now,
    updatedAt: now,
  };
  const auditEntry = buildAuditEntry({
    id: randomUUID(),
    caller,
    branchId,
    action: 'createClinicalDocumentCorrection',
    resourceType: 'ClinicalDocument',
    resourceId: newId,
    outcome: 'Allowed',
    summary: `Superseded v${oldDoc.version} and created Draft v${newDoc.version}`,
    timestamp: now,
  });

  await doc.send(
    new TransactWriteCommand({
      TransactItems: [
        {
          Update: {
            TableName: tbl('TABLE_CLINICAL_DOCUMENT'),
            Key: { id: oldDoc.id },
            UpdateExpression: 'SET #s = :sup, updatedAt = :at',
            ConditionExpression: '#s = :signed',
            ExpressionAttributeNames: { '#s': 'status' },
            ExpressionAttributeValues: {
              ':sup': 'Superseded',
              ':signed': 'Signed',
              ':at': now,
            },
          },
        },
        {
          Put: {
            TableName: tbl('TABLE_CLINICAL_DOCUMENT'),
            Item: newDoc,
            ConditionExpression: 'attribute_not_exists(id)',
          },
        },
        {
          Put: {
            TableName: tbl('TABLE_AUDIT_LOG'),
            Item: auditEntry,
          },
        },
      ],
    }),
  );
  return newDoc;
}

/** Fetches Clinic letterhead, Patient details, and document payload without reading private notes. */
export async function getClinicalDocumentPrintBundleOp(
  caller: CallerContext,
  args: Record<string, unknown>,
  doc: CareDocClient,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Doctor'], 'read clinical document print bundle');
  const documentId = String(args.documentId ?? '').trim();
  if (!documentId) throw new ValidationError('documentId is required.');

  const dRes = await doc.send(
    new GetCommand({
      TableName: tbl('TABLE_CLINICAL_DOCUMENT'),
      Key: { id: documentId },
    }),
  );
  const docItem = dRes.Item as ClinicalDocumentRecord | undefined;
  if (!docItem) throw new ValidationError('Document not found.');
  requireSameClinic(caller, docItem.clinicId);
  const docBranch = requireAllowedBranch(caller, docItem.branchId);

  // Why: Read clinic, patient, branch letterhead, and Staff regNumber only; never touch TABLE_PRIVATE_NOTE.
  const branchTable = process.env.TABLE_BRANCH;
  const [patRes, clinicRes, branchRes, staffIdentity] = await Promise.all([
    doc.send(
      new GetCommand({
        TableName: tbl('TABLE_PATIENT'),
        Key: { id: docItem.patientId },
      }),
    ),
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_CLINIC'),
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      }),
    ),
    branchTable
      ? doc.send(
          new GetCommand({
            TableName: branchTable,
            Key: { id: docBranch },
          }),
        )
      : Promise.resolve({ Item: undefined }),
    resolveDoctorIdentity(caller, doc),
  ]);

  const patient = patRes.Item as PatientRecord | undefined;
  if (!patient) throw new ValidationError('Patient not found.');
  requireSameClinic(caller, patient.clinicId);

  const clinic = (clinicRes.Items ?? [])[0] ?? {
    clinicId: caller.clinicId,
    name: 'VEAYOS Clinic',
    defaultConsultFeePaise: 50000,
  };
  const branch = branchRes.Item as Record<string, unknown> | undefined;
  const mergedClinic =
    branch && branch.clinicId === caller.clinicId
      ? {
          ...clinic,
          branchName: branch.name ?? (clinic as { branchName?: string }).branchName,
          address: branch.address ?? (clinic as { address?: string }).address,
          phone: branch.phone ?? (clinic as { phone?: string }).phone,
          opdTimings: branch.opdTimings ?? (clinic as { opdTimings?: string }).opdTimings,
        }
      : clinic;
  return {
    clinic: mergedClinic,
    patient,
    document: {
      ...docItem,
      doctorName: docItem.doctorName ?? staffIdentity.doctorName,
      doctorRegNumber: docItem.doctorRegNumber ?? staffIdentity.doctorRegNumber,
    },
  };
}
