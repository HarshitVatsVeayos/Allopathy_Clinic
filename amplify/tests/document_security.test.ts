// File: amplify/tests/document_security.test.ts
// Purpose: RBAC, private note exclusion, signed immutability, and transactional versioned correction tests.

import assert from 'node:assert/strict';
import test from 'node:test';

import { type CareDocClient } from '../functions/clinical-ops/dynamo_chronic.ts';
import { handleDocumentOperation } from '../functions/clinical-ops/dynamo_documents.ts';
import {
  type CallerContext,
  ForbiddenError,
  ValidationError,
} from '../functions/clinical-ops/types.ts';

class DocumentMockDynamo implements CareDocClient {
  readonly tables: Record<string, Map<string, Record<string, unknown>>> = {
    TABLE_PATIENT: new Map(),
    TABLE_VISIT: new Map(),
    TABLE_DIAGNOSIS: new Map(),
    TABLE_PRIVATE_NOTE: new Map(),
    TABLE_CLINIC: new Map(),
    TABLE_STAFF: new Map(),
    TABLE_DOCUMENT_TEMPLATE: new Map(),
    TABLE_CLINICAL_DOCUMENT: new Map(),
    TABLE_AUDIT_LOG: new Map(),
  };

  constructor() {
    for (const key of Object.keys(this.tables)) {
      process.env[key] = key;
    }
  }

  private tbl(cmd: { input?: Record<string, unknown> }): string {
    return String(cmd.input?.TableName ?? '');
  }

  async send(command: unknown): Promise<{
    Item?: Record<string, unknown>;
    Items?: Array<Record<string, unknown>>;
  }> {
    const cmd = command as { constructor: { name: string }; input: Record<string, unknown> };
    const name = cmd.constructor.name;

    if (name === 'GetCommand') {
      await Promise.resolve();
      const map = this.tables[this.tbl(cmd)];
      const id = String((cmd.input.Key as Record<string, unknown>).id);
      const item = map.get(id);
      return { Item: item ? structuredClone(item) : undefined };
    }

    if (name === 'PutCommand') {
      const map = this.tables[this.tbl(cmd)];
      const item = structuredClone(cmd.input.Item as Record<string, unknown>);
      map.set(String(item.id), item);
      return {};
    }

    if (name === 'UpdateCommand') {
      const map = this.tables[this.tbl(cmd)];
      const id = String((cmd.input.Key as Record<string, unknown>).id);
      const item = map.get(id);
      if (!item) throw new Error('Item not found');
      const vals = (cmd.input.ExpressionAttributeValues ?? {}) as Record<string, unknown>;
      if (vals[':signed']) item.status = vals[':signed'];
      if (vals[':dn'] !== undefined) item.doctorName = vals[':dn'];
      if (vals[':reg'] !== undefined) item.doctorRegNumber = vals[':reg'];
      if (vals[':sig'] !== undefined) item.signatureLabel = vals[':sig'];
      if (vals[':at'] !== undefined) {
        item.signedAt = vals[':at'];
        item.updatedAt = vals[':at'];
      }
      if (vals[':uid'] !== undefined) item.signedById = vals[':uid'];
      return {};
    }

    if (name === 'ScanCommand') {
      const map = this.tables[this.tbl(cmd)];
      const vals = (cmd.input.ExpressionAttributeValues ?? {}) as Record<string, unknown>;
      const items = [...map.values()].filter((row) => {
        if (vals[':c'] && row.clinicId !== vals[':c']) return false;
        if (vals[':p'] && row.patientId !== vals[':p']) return false;
        if (vals[':v'] && row.visitId !== vals[':v']) return false;
        if (vals[':doc'] && row.role !== vals[':doc']) return false;
        return true;
      });
      return { Items: items.map((x) => structuredClone(x)) };
    }

    if (name === 'TransactWriteCommand') {
      const txItems = cmd.input.TransactItems as Array<{
        Put?: { TableName: string; Item: Record<string, unknown>; ConditionExpression?: string };
        Update?: {
          TableName: string;
          Key: Record<string, unknown>;
          ConditionExpression?: string;
          ExpressionAttributeValues: Record<string, unknown>;
        };
      }>;
      const stagedUpdates: Array<{ tbl: string; id: string; item: Record<string, unknown> }> = [];
      const stagedPuts: Array<{ tbl: string; id: string; item: Record<string, unknown> }> = [];

      for (const tx of txItems) {
        if (tx.Update) {
          const map = this.tables[tx.Update.TableName];
          const id = String(tx.Update.Key.id);
          const cur = map.get(id);
          if (!cur || cur.status !== tx.Update.ExpressionAttributeValues[':signed']) {
            throw new Error('TransactionCancelledException: document status condition failed');
          }
          stagedUpdates.push({
            tbl: tx.Update.TableName,
            id,
            item: { ...structuredClone(cur), status: tx.Update.ExpressionAttributeValues[':sup'], updatedAt: tx.Update.ExpressionAttributeValues[':at'] },
          });
        } else if (tx.Put) {
          const id = String(tx.Put.Item.id);
          if (tx.Put.ConditionExpression === 'attribute_not_exists(id)' && this.tables[tx.Put.TableName].has(id)) {
            throw new Error('TransactionCancelledException: duplicate id');
          }
          stagedPuts.push({ tbl: tx.Put.TableName, id, item: structuredClone(tx.Put.Item) });
        }
      }
      for (const u of stagedUpdates) this.tables[u.tbl].set(u.id, u.item);
      for (const p of stagedPuts) this.tables[p.tbl].set(p.id, p.item);
      return {};
    }
    return {};
  }
}

const docA: CallerContext = { userId: 'doc-a', clinicId: 'clinic-a', role: 'Doctor' };
const nurseA: CallerContext = { userId: 'nurse-a', clinicId: 'clinic-a', role: 'Nurse' };
const recA: CallerContext = { userId: 'rec-a', clinicId: 'clinic-a', role: 'Receptionist' };
const pharmA: CallerContext = { userId: 'pharm-a', clinicId: 'clinic-a', role: 'Pharmacist' };
const adm: CallerContext = { userId: 'adm', clinicId: 'VEAYOS', role: 'Admin' };
const docB: CallerContext = { userId: 'doc-b', clinicId: 'clinic-b', role: 'Doctor' };

function seedFixtures(db: DocumentMockDynamo) {
  db.tables.TABLE_CLINIC.set('clinic-a', {
    id: 'clinic-a',
    clinicId: 'clinic-a',
    name: 'Veayos Test Clinic A',
    address: '100 Health Rd',
    opdTimings: '09:00-13:00',
  });
  db.tables.TABLE_STAFF.set('st-doc-a', {
    id: 'st-doc-a',
    clinicId: 'clinic-a',
    authUserId: 'doc-a',
    name: 'Dr. Aarav Test',
    role: 'Doctor',
    regNumber: 'MMC-99112',
    isActive: true,
  });
  db.tables.TABLE_PATIENT.set('pat-a', {
    id: 'pat-a',
    clinicId: 'clinic-a',
    uhid: 'UHID-DOC-1',
    name: 'Rohan Test',
    ageYears: 32,
    sex: 'Male',
    phone: '9000011223',
  });
  db.tables.TABLE_VISIT.set('vis-a', {
    id: 'vis-a',
    clinicId: 'clinic-a',
    patientId: 'pat-a',
    doctorId: 'doc-a',
    version: 1,
    status: 'Signed',
    chiefComplaint: 'High grade fever for 3 days',
    advice: 'Hydration and complete rest',
    signedAt: '2026-12-30T09:00:00Z',
  });
  db.tables.TABLE_DIAGNOSIS.set('diag-a', {
    id: 'diag-a',
    clinicId: 'clinic-a',
    visitId: 'vis-a',
    description: 'Acute viral pyrexia',
    icd10Code: 'B34.9',
    type: 'Final',
  });
  db.tables.TABLE_PRIVATE_NOTE.set('pn-a', {
    id: 'pn-a',
    clinicId: 'clinic-a',
    visitId: 'vis-a',
    doctorId: 'doc-a',
    noteText: 'CONFIDENTIAL_PRIVATE_NOTE_NEVER_PRINT',
  });
}

test('Clinical documents RBAC: only clinic Doctor reads, edits templates, drafts, signs, and corrects', async () => {
  const db = new DocumentMockDynamo();
  seedFixtures(db);

  for (const denied of [nurseA, recA, pharmA, adm]) {
    await assert.rejects(
      () =>
        handleDocumentOperation(
          denied,
          'saveClinicDocumentTemplate',
          { payloadJson: JSON.stringify({ docType: 'MedicalCertificate', name: 'Denied Template', titleText: 'MC', bodyTemplate: 'Hello {{patientName}}' }) },
          db,
        ),
      ForbiddenError,
    );
  }
  for (const denied of [nurseA, recA, pharmA, adm, docB]) {
    await assert.rejects(
      () => handleDocumentOperation(denied, 'prepareDocumentFromVisit', { visitId: 'vis-a', docType: 'MedicalCertificate' }, db),
      ForbiddenError,
    );
    await assert.rejects(
      () =>
        handleDocumentOperation(
          denied,
          'saveClinicalDocumentDraft',
          { payloadJson: JSON.stringify({ patientId: 'pat-a', visitId: 'vis-a', docType: 'MedicalCertificate', title: 'MC', bodyText: 'Certified unfit' }) },
          db,
        ),
      ForbiddenError,
    );
  }
});

test('Visit prefill & print bundle exclude private notes; signed docs lock and corrections create version 2 atomically', async () => {
  const db = new DocumentMockDynamo();
  seedFixtures(db);

  const tpl = (await handleDocumentOperation(
    docA,
    'saveClinicDocumentTemplate',
    {
      payloadJson: JSON.stringify({
        docType: 'MedicalCertificate',
        name: 'Standard Unfit Leave',
        titleText: 'MEDICAL CERTIFICATE',
        bodyTemplate: 'Patient {{patientName}} ({{uhid}}) evaluated on {{visitDate}} for {{chiefComplaint}} — {{diagnosis}}.',
      }),
    },
    db,
  )) as Record<string, unknown>;

  const prefill = (await handleDocumentOperation(
    docA,
    'prepareDocumentFromVisit',
    { visitId: 'vis-a', docType: 'MedicalCertificate', templateId: tpl.id },
    db,
  )) as Record<string, unknown>;
  assert.ok(String(prefill.bodyText).includes('Rohan Test'));
  assert.ok(String(prefill.bodyText).includes('Acute viral pyrexia [B34.9]'));
  assert.ok(!JSON.stringify(prefill).includes('CONFIDENTIAL_PRIVATE_NOTE_NEVER_PRINT'));

  const draft = (await handleDocumentOperation(
    docA,
    'saveClinicalDocumentDraft',
    {
      payloadJson: JSON.stringify({
        patientId: 'pat-a',
        visitId: 'vis-a',
        templateId: tpl.id,
        docType: 'MedicalCertificate',
        title: prefill.title,
        bodyText: prefill.bodyText,
        diagnosisSummary: prefill.diagnosisSummary,
        restDays: 3,
        unfitFrom: '2026-12-30',
        unfitTo: '2027-01-01',
      }),
    },
    db,
  )) as Record<string, unknown>;
  assert.equal(draft.status, 'Draft');
  assert.equal(draft.version, 1);

  const signed = (await handleDocumentOperation(
    docA,
    'signClinicalDocument',
    { documentId: draft.id, signatureText: 'Dr. Aarav Test (e-Signed)' },
    db,
  )) as Record<string, unknown>;
  assert.equal(signed.status, 'Signed');
  assert.equal(signed.doctorRegNumber, 'MMC-99112');
  assert.equal(signed.signatureLabel, 'Dr. Aarav Test (e-Signed)');

  // Signed document cannot be edited directly
  await assert.rejects(
    () =>
      handleDocumentOperation(
        docA,
        'saveClinicalDocumentDraft',
        {
          payloadJson: JSON.stringify({
            documentId: draft.id,
            patientId: 'pat-a',
            visitId: 'vis-a',
            docType: 'MedicalCertificate',
            title: 'Tampered',
            bodyText: 'Edited after signing',
          }),
        },
        db,
      ),
    ValidationError,
  );

  const printBundle = await handleDocumentOperation(
    docA,
    'getClinicalDocumentPrintBundle',
    { documentId: draft.id },
    db,
  );
  const bundleStr = JSON.stringify(printBundle);
  assert.ok(!bundleStr.includes('CONFIDENTIAL_PRIVATE_NOTE_NEVER_PRINT'));
  assert.ok(!bundleStr.includes('privateNote'));
  assert.ok(bundleStr.includes('MMC-99112'));

  // Concurrent corrections against v1: only 1 succeeds
  const [c1, c2] = await Promise.allSettled([
    handleDocumentOperation(docA, 'createClinicalDocumentCorrection', { documentId: draft.id, reason: 'Extend rest days' }, db),
    handleDocumentOperation(docA, 'createClinicalDocumentCorrection', { documentId: draft.id, reason: 'Duplicate race' }, db),
  ]);
  const fulfilled = [c1, c2].filter((r) => r.status === 'fulfilled');
  assert.equal(fulfilled.length, 1);
  const v2 = (fulfilled[0] as PromiseFulfilledResult<Record<string, unknown>>).value;
  assert.equal(v2.version, 2);
  assert.equal(v2.parentDocumentId, draft.id);
  assert.equal(v2.status, 'Draft');
  assert.equal(db.tables.TABLE_CLINICAL_DOCUMENT.get(String(draft.id))?.status, 'Superseded');
  assert.equal(db.tables.TABLE_AUDIT_LOG.size, 1);
});
