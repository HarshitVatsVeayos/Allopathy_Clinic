// File: amplify/tests/letterhead_security.test.ts
// Purpose: Unit security tests for ClinicLetterhead upload validation, one-approved versioning, signed pinning, RBAC, and zero Nurse/Branch checks.

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { type CareDocClient } from '../functions/clinical-ops/dynamo_chronic.ts';
import { handleDocumentOperation } from '../functions/clinical-ops/dynamo_documents.ts';
import {
  DEFAULT_LETTERHEAD_MARGINS,
  handleLetterheadOperation,
  hasValidImageMagicBytes,
  LETTERHEAD_MAX_BYTES,
  type LetterheadStorageAdapter,
} from '../functions/clinical-ops/dynamo_letterhead.ts';
import {
  type CallerContext,
  ForbiddenError,
  ValidationError,
} from '../functions/clinical-ops/types.ts';

class LetterheadMockDynamo implements CareDocClient {
  readonly tables: Record<string, Map<string, Record<string, unknown>>> = {
    TABLE_CLINIC: new Map(),
    TABLE_STAFF: new Map(),
    TABLE_PATIENT: new Map(),
    TABLE_CLINICAL_DOCUMENT: new Map(),
    TABLE_CLINIC_LETTERHEAD: new Map(),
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
    const cmd = command as {
      constructor: { name: string };
      input: Record<string, unknown>;
    };
    const name = cmd.constructor.name;

    if (name === 'GetCommand') {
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
      const vals = (cmd.input.ExpressionAttributeValues ?? {}) as Record<
        string,
        unknown
      >;
      if (vals[':hm'] !== undefined) item.headerMm = vals[':hm'];
      if (vals[':fm'] !== undefined) item.footerMm = vals[':fm'];
      if (vals[':lm'] !== undefined) item.leftMm = vals[':lm'];
      if (vals[':rm'] !== undefined) item.rightMm = vals[':rm'];
      if (vals[':signed'] !== undefined) item.status = vals[':signed'];
      if (vals[':dn'] !== undefined) item.doctorName = vals[':dn'];
      if (vals[':reg'] !== undefined) item.doctorRegNumber = vals[':reg'];
      if (vals[':sig'] !== undefined) item.signatureLabel = vals[':sig'];
      if (vals[':uid'] !== undefined) item.signedById = vals[':uid'];
      if (vals[':lhId'] !== undefined) item.letterheadId = vals[':lhId'];
      if (vals[':lhVer'] !== undefined) item.letterheadVersion = vals[':lhVer'];
      if (vals[':at'] !== undefined) {
        if (vals[':signed'] !== undefined) item.signedAt = vals[':at'];
        item.updatedAt = vals[':at'];
      }
      return {};
    }

    if (name === 'TransactWriteCommand') {
      const items = cmd.input.TransactItems as Array<Record<string, unknown>>;
      for (const ti of items) {
        if (ti.Update) {
          const upd = ti.Update as Record<string, unknown>;
          const map = this.tables[String(upd.TableName)];
          const id = String((upd.Key as Record<string, unknown>).id);
          const row = map.get(id);
          if (!row) throw new Error(`Missing row ${id}`);
          const vals = (upd.ExpressionAttributeValues ?? {}) as Record<
            string,
            unknown
          >;
          if (vals[':arch'] !== undefined) row.status = vals[':arch'];
          if (vals[':app'] !== undefined) row.status = vals[':app'];
          if (vals[':uid'] !== undefined) row.approvedById = vals[':uid'];
          if (vals[':uname'] !== undefined) row.approvedByName = vals[':uname'];
          if (vals[':at'] !== undefined) {
            if (vals[':app'] !== undefined) row.approvedAt = vals[':at'];
            row.updatedAt = vals[':at'];
          }
        } else if (ti.Put) {
          const put = ti.Put as Record<string, unknown>;
          const map = this.tables[String(put.TableName)];
          const row = structuredClone(put.Item as Record<string, unknown>);
          map.set(String(row.id), row);
        }
      }
      return {};
    }

    if (name === 'ScanCommand') {
      const map = this.tables[this.tbl(cmd)];
      const vals = (cmd.input.ExpressionAttributeValues ?? {}) as Record<
        string,
        unknown
      >;
      const items = [...map.values()].filter((row) => {
        if (vals[':c'] && row.clinicId !== vals[':c']) return false;
        if (vals[':app'] && row.status !== vals[':app']) return false;
        if (vals[':doc'] && row.role !== vals[':doc']) return false;
        return true;
      });
      return { Items: items.map((x) => structuredClone(x)) };
    }

    throw new Error(`Unexpected command: ${name}`);
  }
}

class MockLetterheadStorage implements LetterheadStorageAdapter {
  spoofedObjects = new Set<string>();
  oversizedObjects = new Set<string>();

  async createPresignedPutUrl({
    s3Key,
  }: {
    s3Key: string;
    contentType: string;
    fileSizeBytes: number;
  }): Promise<string> {
    return `https://mock-s3.test/put/${encodeURIComponent(s3Key)}`;
  }

  async createPresignedGetUrl(s3Key: string): Promise<string | null> {
    return `https://mock-s3.test/get/${encodeURIComponent(s3Key)}`;
  }

  async verifyUploadedObject({
    s3Key,
    expectedContentType,
  }: {
    s3Key: string;
    expectedContentType: string;
  }): Promise<{ contentLength: number }> {
    if (this.oversizedObjects.has(s3Key)) {
      throw new ValidationError('Uploaded S3 letterhead file exceeds 5 MB limit or is empty.');
    }
    if (this.spoofedObjects.has(s3Key)) {
      const header = new Uint8Array([0x25, 0x50, 0x44, 0x46]); // %PDF
      assert.equal(hasValidImageMagicBytes(header, expectedContentType), false);
      throw new ValidationError('Uploaded file content is not a valid PNG or JPG image.');
    }
    return { contentLength: 20480 };
  }
}

const docA: CallerContext = {
  userId: 'doc-a-1',
  clinicId: 'clinic-a',
  role: 'Doctor',
};
const docB: CallerContext = {
  userId: 'doc-b-1',
  clinicId: 'clinic-b',
  role: 'Doctor',
};
const recA: CallerContext = {
  userId: 'rec-a-1',
  clinicId: 'clinic-a',
  role: 'Receptionist',
};
const pharmA: CallerContext = {
  userId: 'pharm-a-1',
  clinicId: 'clinic-a',
  role: 'Pharmacist',
};

test('validates PNG/JPG magic bytes, <= 5 MB file limit, and rejects spoofed or PDF payloads', async () => {
  const db = new LetterheadMockDynamo();
  const s3 = new MockLetterheadStorage();

  assert.equal(
    hasValidImageMagicBytes(
      new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      'image/png',
    ),
    true,
  );
  assert.equal(
    hasValidImageMagicBytes(new Uint8Array([0xff, 0xd8, 0xff, 0xe0]), 'image/jpeg'),
    true,
  );
  assert.equal(
    hasValidImageMagicBytes(new Uint8Array([0x25, 0x50, 0x44, 0x46]), 'image/png'),
    false,
  );

  // Reject > 5 MB
  await assert.rejects(
    handleLetterheadOperation(
      docA,
      'createLetterheadUploadUrl',
      {
        payloadJson: {
          fileName: 'huge.png',
          contentType: 'image/png',
          fileSizeBytes: LETTERHEAD_MAX_BYTES + 1,
        },
      },
      db,
      s3,
    ),
    ValidationError,
  );

  // Reject PDF / GIF
  await assert.rejects(
    handleLetterheadOperation(
      docA,
      'createLetterheadUploadUrl',
      {
        payloadJson: {
          fileName: 'lh.pdf',
          contentType: 'application/pdf',
          fileSizeBytes: 1024,
        },
      },
      db,
      s3,
    ),
    ValidationError,
  );

  // Reject spoofed object bytes in S3 verification step
  const ticket = (await handleLetterheadOperation(
    docA,
    'createLetterheadUploadUrl',
    {
      payloadJson: {
        fileName: 'spoof.png',
        contentType: 'image/png',
        fileSizeBytes: 1024,
      },
    },
    db,
    s3,
  )) as { s3Key: string };
  s3.spoofedObjects.add(ticket.s3Key);
  await assert.rejects(
    handleLetterheadOperation(
      docA,
      'saveLetterheadVersion',
      {
        payloadJson: {
          s3Key: ticket.s3Key,
          fileName: 'spoof.png',
          contentType: 'image/png',
          fileSizeBytes: 1024,
        },
      },
      db,
      s3,
    ),
    ValidationError,
  );
});

test('enforces Doctor-only writes, default (80,28,24,24) margins, single Approved archiving, and cross-clinic isolation', async () => {
  const db = new LetterheadMockDynamo();
  const s3 = new MockLetterheadStorage();
  db.tables.TABLE_STAFF.set('s1', {
    id: 's1',
    clinicId: 'clinic-a',
    role: 'Doctor',
    name: 'Dr Asha Rao',
    regNumber: 'MH-9911',
  });

  // Receptionist, Pharmacist, and Nurse cannot upload
  for (const caller of [
    recA,
    pharmA,
    { userId: 'n1', clinicId: 'clinic-a', role: 'Nurse' } as unknown as CallerContext,
  ]) {
    await assert.rejects(
      handleLetterheadOperation(
        caller,
        'createLetterheadUploadUrl',
        {
          payloadJson: {
            fileName: 'lh.png',
            contentType: 'image/png',
            fileSizeBytes: 2048,
          },
        },
        db,
        s3,
      ),
      ForbiddenError,
    );
  }

  // Upload v1 with default margins
  const t1 = (await handleLetterheadOperation(
    docA,
    'createLetterheadUploadUrl',
    {
      payloadJson: {
        fileName: 'lh-v1.png',
        contentType: 'image/png',
        fileSizeBytes: 20480,
      },
    },
    db,
    s3,
  )) as { s3Key: string };
  const v1 = (await handleLetterheadOperation(
    docA,
    'saveLetterheadVersion',
    {
      payloadJson: {
        s3Key: t1.s3Key,
        fileName: 'lh-v1.png',
        contentType: 'image/png',
        fileSizeBytes: 20480,
      },
    },
    db,
    s3,
  )) as Record<string, unknown>;

  assert.equal(v1.version, 1);
  assert.equal(v1.status, 'Awaiting');
  assert.equal(v1.headerMm, DEFAULT_LETTERHEAD_MARGINS.headerMm);
  assert.equal(v1.footerMm, DEFAULT_LETTERHEAD_MARGINS.footerMm);
  assert.equal(v1.leftMm, DEFAULT_LETTERHEAD_MARGINS.leftMm);
  assert.equal(v1.rightMm, DEFAULT_LETTERHEAD_MARGINS.rightMm);

  // Approve v1
  const v1App = (await handleLetterheadOperation(
    docA,
    'approveLetterheadVersion',
    { letterheadId: v1.id },
    db,
    s3,
  )) as Record<string, unknown>;
  assert.equal(v1App.status, 'Approved');

  // Upload v2 with custom margins and approve -> v1 becomes Archived!
  const t2 = (await handleLetterheadOperation(
    docA,
    'createLetterheadUploadUrl',
    {
      payloadJson: {
        fileName: 'lh-v2.jpg',
        contentType: 'image/jpeg',
        fileSizeBytes: 15000,
      },
    },
    db,
    s3,
  )) as { s3Key: string };
  const v2 = (await handleLetterheadOperation(
    docA,
    'saveLetterheadVersion',
    {
      payloadJson: {
        s3Key: t2.s3Key,
        fileName: 'lh-v2.jpg',
        contentType: 'image/jpeg',
        fileSizeBytes: 15000,
        headerMm: 92,
        footerMm: 30,
        leftMm: 22,
        rightMm: 20,
      },
    },
    db,
    s3,
  )) as Record<string, unknown>;
  assert.equal(v2.version, 2);

  await handleLetterheadOperation(
    docA,
    'approveLetterheadVersion',
    { letterheadId: v2.id },
    db,
    s3,
  );

  // Only one Approved at a time; v1 is Archived
  const listA = (await handleLetterheadOperation(
    recA,
    'listClinicLetterheadVersions',
    {},
    db,
    s3,
  )) as { approved: Record<string, unknown>; versions: Array<Record<string, unknown>> };
  assert.equal(listA.versions.length, 2);
  assert.equal(listA.approved.version, 2);
  assert.equal(
    listA.versions.find((r) => r.version === 1)?.status,
    'Archived',
  );

  // Cross-clinic Doctor B cannot edit or approve Clinic A's letterhead
  await assert.rejects(
    handleLetterheadOperation(
      docB,
      'updateLetterheadMargins',
      {
        payloadJson: {
          letterheadId: v2.id,
          headerMm: 70,
          footerMm: 25,
          leftMm: 20,
          rightMm: 20,
        },
      },
      db,
      s3,
    ),
    ForbiddenError,
  );
});

test('signed clinical document pins letterhead version used at signing time across newer approvals', async () => {
  const db = new LetterheadMockDynamo();
  const s3 = new MockLetterheadStorage();

  db.tables.TABLE_CLINIC.set('clinic-a', {
    id: 'clinic-a',
    clinicId: 'clinic-a',
    name: 'Clinic A Test',
  });
  db.tables.TABLE_STAFF.set('s1', {
    id: 's1',
    clinicId: 'clinic-a',
    role: 'Doctor',
    name: 'Dr Test Rao',
    regNumber: 'MH-8888',
  });
  db.tables.TABLE_PATIENT.set('pat-1', {
    id: 'pat-1',
    clinicId: 'clinic-a',
    uhid: 'TEST-1',
    name: 'Patient A',
    ageYears: 30,
    sex: 'F',
    phone: '9000000001',
  });

  // Seed v1 Approved (header 80mm) & Draft document
  db.tables.TABLE_CLINIC_LETTERHEAD.set('lh-1', {
    id: 'lh-1',
    clinicId: 'clinic-a',
    version: 1,
    status: 'Approved',
    s3Key: 'clinics/clinic-a/letterheads/v1.png',
    fileName: 'v1.png',
    contentType: 'image/png',
    fileSizeBytes: 1000,
    headerMm: 80,
    footerMm: 28,
    leftMm: 24,
    rightMm: 24,
    uploadedById: 'doc-a-1',
  });
  db.tables.TABLE_CLINICAL_DOCUMENT.set('doc-1', {
    id: 'doc-1',
    clinicId: 'clinic-a',
    patientId: 'pat-1',
    visitId: 'vis-1',
    docType: 'MedicalCertificate',
    version: 1,
    status: 'Draft',
    title: 'Medical Certificate',
    bodyText: 'Rest advised.',
    doctorId: 'doc-a-1',
  });

  // Sign document under letterhead v1
  const signed = (await handleDocumentOperation(
    docA,
    'signClinicalDocument',
    { documentId: 'doc-1' },
    db,
  )) as Record<string, unknown>;
  assert.equal(signed.letterheadId, 'lh-1');
  assert.equal(signed.letterheadVersion, 1);

  // Now clinic approves v2 (header 96mm) -> v1 becomes Archived
  db.tables.TABLE_CLINIC_LETTERHEAD.set('lh-2', {
    id: 'lh-2',
    clinicId: 'clinic-a',
    version: 2,
    status: 'Awaiting',
    s3Key: 'clinics/clinic-a/letterheads/v2.png',
    fileName: 'v2.png',
    contentType: 'image/png',
    fileSizeBytes: 1200,
    headerMm: 96,
    footerMm: 32,
    leftMm: 20,
    rightMm: 20,
    uploadedById: 'doc-a-1',
  });
  await handleLetterheadOperation(
    docA,
    'approveLetterheadVersion',
    { letterheadId: 'lh-2' },
    db,
    s3,
  );

  // Reprint bundle for signed doc-1 must STILL resolve pinned v1 margins (headerMm: 80), NOT v2 (96)!
  const bundle = (await handleDocumentOperation(
    docA,
    'getClinicalDocumentPrintBundle',
    { documentId: 'doc-1' },
    db,
  )) as { letterhead?: Record<string, unknown> };
  assert.equal(bundle.letterhead?.letterheadId, 'lh-1');
  assert.equal(bundle.letterhead?.version, 1);
  assert.equal(bundle.letterhead?.headerMm, 80);
});

test('confirms zero Nurse role and zero Branch model remain in backend config', () => {
  const repoRoot = path.resolve(process.cwd());
  const modelsFiles = [
    path.join(repoRoot, 'amplify/data/models_ops.ts'),
    path.join(repoRoot, 'amplify/data/models_clinical.ts'),
    path.join(repoRoot, 'amplify/auth/resource.ts'),
  ];
  for (const f of modelsFiles) {
    if (!fs.existsSync(f)) continue;
    const content = fs.readFileSync(f, 'utf8');
    assert.equal(/\bNurse\b/.test(content), false, `Found Nurse in ${f}`);
    assert.equal(/\bBranch:\s*a\.model\b/.test(content), false, `Found Branch table in ${f}`);
  }
});
