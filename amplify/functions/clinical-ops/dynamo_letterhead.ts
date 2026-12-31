// File: amplify/functions/clinical-ops/dynamo_letterhead.ts
// Purpose: Doctor-only Clinic Letterhead upload validation (PNG/JPG <= 5 MB in private S3), A4 mm margins, single-approved versioning, and pinned print resolution.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  GetObjectCommand,
  HeadObjectCommand,
  PutObjectCommand,
  S3Client,
} from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  TransactWriteCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { buildAuditEntry } from './audit.ts';
import { requireRole, requireSameClinic } from './authz.ts';
import { type CareDocClient } from './dynamo_chronic.ts';
import { resolveDoctorIdentity } from './dynamo_doc_templates.ts';
import {
  type CallerContext,
  type ClinicLetterheadRecord,
  type LetterheadPrintAsset,
  ValidationError,
} from './types.ts';

export const LETTERHEAD_MAX_BYTES = 5 * 1024 * 1024;
export const DEFAULT_LETTERHEAD_MARGINS = {
  headerMm: 80,
  footerMm: 28,
  leftMm: 24,
  rightMm: 24,
} as const;

const PNG_MAGIC = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(
  new DynamoDBClient({}),
);
const defaultS3 = new S3Client({});

/** Injectable S3 adapter for letterhead upload/read pre-signing and magic-byte verification. */
export interface LetterheadStorageAdapter {
  createPresignedPutUrl(params: {
    s3Key: string;
    contentType: string;
    fileSizeBytes: number;
  }): Promise<string>;
  createPresignedGetUrl(s3Key: string): Promise<string | null>;
  verifyUploadedObject(params: {
    s3Key: string;
    expectedContentType: string;
  }): Promise<{ contentLength: number }>;
}

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function bucketName(): string {
  const b = process.env.BUCKET_LAB_REPORTS;
  if (!b) throw new Error('Missing S3 bucket env var: BUCKET_LAB_REPORTS');
  return b;
}

function parseJson(raw: unknown): Record<string, unknown> {
  if (typeof raw === 'string') return JSON.parse(raw) as Record<string, unknown>;
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) {
    return raw as Record<string, unknown>;
  }
  return {};
}

/** Validates PNG or JPG magic bytes from the leading object header. */
export function hasValidImageMagicBytes(
  header: Uint8Array,
  contentType: string,
): boolean {
  if (contentType === 'image/png') {
    if (header.length < 8) return false;
    return PNG_MAGIC.every((b, idx) => header[idx] === b);
  }
  if (contentType === 'image/jpeg') {
    if (header.length < 3) return false;
    return header[0] === 0xff && header[1] === 0xd8 && header[2] === 0xff;
  }
  return false;
}

/** Normalizes and validates PNG/JPG letterhead file metadata (`<= 5 MB`). */
export function validateLetterheadUploadInput(raw: Record<string, unknown>): {
  fileName: string;
  contentType: 'image/png' | 'image/jpeg';
  fileSizeBytes: number;
} {
  const fileName = String(raw.fileName ?? '').trim();
  const rawType = String(raw.contentType ?? '')
    .trim()
    .toLowerCase();
  const byteSize = Number(raw.fileSizeBytes ?? raw.byteSize ?? 0);

  if (!fileName || fileName.length > 140) {
    throw new ValidationError(
      'fileName is required and must be 140 characters or fewer.',
    );
  }
  const normalizedType = rawType === 'image/jpg' ? 'image/jpeg' : rawType;
  if (normalizedType !== 'image/png' && normalizedType !== 'image/jpeg') {
    throw new ValidationError(
      'Only PNG or JPG/JPEG letterhead images are allowed.',
    );
  }
  const lowerName = fileName.toLowerCase();
  if (normalizedType === 'image/png' && !lowerName.endsWith('.png')) {
    throw new ValidationError('PNG image must use a .png file extension.');
  }
  if (
    normalizedType === 'image/jpeg' &&
    !lowerName.endsWith('.jpg') &&
    !lowerName.endsWith('.jpeg')
  ) {
    throw new ValidationError(
      'JPG image must use a .jpg or .jpeg file extension.',
    );
  }
  if (
    !Number.isInteger(byteSize) ||
    byteSize <= 0 ||
    byteSize > LETTERHEAD_MAX_BYTES
  ) {
    throw new ValidationError(
      'Letterhead file must be between 1 byte and 5 MB (5242880 bytes).',
    );
  }
  return {
    fileName,
    contentType: normalizedType,
    fileSizeBytes: byteSize,
  };
}

/** Validates A4 safe writing area margins in millimetres (`210 x 297 mm`). */
export function validateLetterheadMarginsInput(raw: Record<string, unknown>): {
  headerMm: number;
  footerMm: number;
  leftMm: number;
  rightMm: number;
} {
  const toNum = (val: unknown, fallback: number, label: string): number => {
    if (val === undefined || val === null || val === '') return fallback;
    const n = Number(val);
    if (!Number.isFinite(n)) {
      throw new ValidationError(`${label} must be a valid number.`);
    }
    return Math.round(n * 10) / 10;
  };

  const headerMm = toNum(
    raw.headerMm,
    DEFAULT_LETTERHEAD_MARGINS.headerMm,
    'headerMm',
  );
  const footerMm = toNum(
    raw.footerMm,
    DEFAULT_LETTERHEAD_MARGINS.footerMm,
    'footerMm',
  );
  const leftMm = toNum(
    raw.leftMm,
    DEFAULT_LETTERHEAD_MARGINS.leftMm,
    'leftMm',
  );
  const rightMm = toNum(
    raw.rightMm,
    DEFAULT_LETTERHEAD_MARGINS.rightMm,
    'rightMm',
  );

  if (headerMm < 10 || headerMm > 160) {
    throw new ValidationError('Header margin must be between 10 and 160 mm.');
  }
  if (footerMm < 10 || footerMm > 120) {
    throw new ValidationError('Footer margin must be between 10 and 120 mm.');
  }
  if (headerMm + footerMm > 240) {
    throw new ValidationError(
      'Header + Footer margins leave insufficient A4 writing height (max 240 mm combined).',
    );
  }
  if (leftMm < 5 || leftMm > 70 || rightMm < 5 || rightMm > 70) {
    throw new ValidationError(
      'Left and right margins must each be between 5 and 70 mm.',
    );
  }
  if (leftMm + rightMm > 140) {
    throw new ValidationError(
      'Left + Right margins leave insufficient A4 writing width (max 140 mm combined).',
    );
  }
  return { headerMm, footerMm, leftMm, rightMm };
}

async function streamToBytes(body: unknown): Promise<Uint8Array> {
  if (!body) return new Uint8Array(0);
  if (
    typeof (body as { transformToByteArray?: () => Promise<Uint8Array> })
      .transformToByteArray === 'function'
  ) {
    return (
      body as { transformToByteArray: () => Promise<Uint8Array> }
    ).transformToByteArray();
  }
  if (body instanceof Uint8Array) return body;
  const chunks: Uint8Array[] = [];
  for await (const chunk of body as AsyncIterable<Uint8Array>) {
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}

/** Default AWS S3 adapter enforcing private bucket storage and magic-byte verification. */
export const awsLetterheadStorageAdapter: LetterheadStorageAdapter = {
  async createPresignedPutUrl({ s3Key, contentType, fileSizeBytes }) {
    const Bucket = bucketName();
    return getSignedUrl(
      defaultS3,
      new PutObjectCommand({
        Bucket,
        Key: s3Key,
        ContentType: contentType,
        ContentLength: fileSizeBytes,
      }),
      { expiresIn: 300 },
    );
  },

  async createPresignedGetUrl(s3Key) {
    if (!process.env.BUCKET_LAB_REPORTS || !s3Key) return null;
    return getSignedUrl(
      defaultS3,
      new GetObjectCommand({
        Bucket: bucketName(),
        Key: s3Key,
      }),
      { expiresIn: 900 },
    );
  },

  async verifyUploadedObject({ s3Key, expectedContentType }) {
    const Bucket = bucketName();
    const head = await defaultS3.send(
      new HeadObjectCommand({ Bucket, Key: s3Key }),
    );
    const len = Number(head.ContentLength ?? 0);
    if (len <= 0 || len > LETTERHEAD_MAX_BYTES) {
      throw new ValidationError(
        'Uploaded S3 letterhead file exceeds 5 MB limit or is empty.',
      );
    }
    const obj = await defaultS3.send(
      new GetObjectCommand({ Bucket, Key: s3Key, Range: 'bytes=0-15' }),
    );
    const bytes = await streamToBytes(obj.Body);
    if (!hasValidImageMagicBytes(bytes, expectedContentType)) {
      throw new ValidationError(
        'Uploaded file content is not a valid PNG or JPG image.',
      );
    }
    return { contentLength: len };
  },
};

function sanitizeClinicPrefix(clinicId: string, s3Key: string): void {
  const expectedPrefix = `clinics/${clinicId}/letterheads/`;
  if (!s3Key.startsWith(expectedPrefix) || s3Key.includes('..')) {
    throw new ValidationError('Invalid clinic-scoped letterhead S3 key.');
  }
}

/** Converts a [ClinicLetterheadRecord] into a print asset with an active pre-signed GET URL. */
export async function toLetterheadPrintAsset(
  record: ClinicLetterheadRecord,
  storage: LetterheadStorageAdapter = awsLetterheadStorageAdapter,
): Promise<LetterheadPrintAsset> {
  const imageUrl = await storage.createPresignedGetUrl(record.s3Key);
  return {
    letterheadId: record.id,
    version: record.version,
    status: record.status,
    s3Key: record.s3Key,
    contentType: record.contentType,
    headerMm: record.headerMm,
    footerMm: record.footerMm,
    leftMm: record.leftMm,
    rightMm: record.rightMm,
    imageUrl,
  };
}

/**
 * Resolves the letterhead version for printing or signing.
 * Why: Signed documents pin their `letterheadId` so reprints after a newer template
 * approval continue using the exact historical letterhead and margins from signing time.
 */
export async function resolveLetterheadForClinicOrId(
  clinicId: string,
  pinnedLetterheadId: string | null | undefined,
  doc: CareDocClient = defaultDoc,
  storage: LetterheadStorageAdapter = awsLetterheadStorageAdapter,
): Promise<LetterheadPrintAsset | null> {
  if (!process.env.TABLE_CLINIC_LETTERHEAD) return null;

  if (pinnedLetterheadId) {
    const res = await doc.send(
      new GetCommand({
        TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
        Key: { id: pinnedLetterheadId },
      }),
    );
    const item = res.Item as ClinicLetterheadRecord | undefined;
    if (item && item.clinicId === clinicId) {
      return toLetterheadPrintAsset(item, storage);
    }
  }

  const approvedRes = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
      FilterExpression: 'clinicId = :c AND #s = :app',
      ExpressionAttributeNames: { '#s': 'status' },
      ExpressionAttributeValues: { ':c': clinicId, ':app': 'Approved' },
    }),
  );
  const approvedList = (approvedRes.Items ??
    []) as unknown as ClinicLetterheadRecord[];
  approvedList.sort((a, b) => b.version - a.version);
  if (approvedList.length === 0) return null;
  return toLetterheadPrintAsset(approvedList[0], storage);
}

/** Returns the clinic's currently `Approved` ClinicLetterhead row (without pre-signing S3 URL) for signing stamps. */
export async function getApprovedLetterheadMetadata(
  clinicId: string,
  doc: CareDocClient = defaultDoc,
): Promise<ClinicLetterheadRecord | null> {
  if (!process.env.TABLE_CLINIC_LETTERHEAD) return null;
  const approvedRes = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
      FilterExpression: 'clinicId = :c AND #s = :app',
      ExpressionAttributeNames: { '#s': 'status' },
      ExpressionAttributeValues: { ':c': clinicId, ':app': 'Approved' },
    }),
  );
  const list = (approvedRes.Items ??
    []) as unknown as ClinicLetterheadRecord[];
  list.sort((a, b) => b.version - a.version);
  return list[0] ?? null;
}

/** Handles all ClinicLetterhead AppSync operations. */
export async function handleLetterheadOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
  storage: LetterheadStorageAdapter = awsLetterheadStorageAdapter,
): Promise<unknown> {
  const now = new Date().toISOString();

  switch (field) {
    case 'createLetterheadUploadUrl': {
      requireRole(caller, ['Doctor'], 'request letterhead upload URL');
      const v = validateLetterheadUploadInput(parseJson(args.payloadJson));
      const ext = v.contentType === 'image/png' ? 'png' : 'jpg';
      const s3Key = `clinics/${caller.clinicId}/letterheads/${randomUUID()}.${ext}`;
      const uploadUrl = await storage.createPresignedPutUrl({
        s3Key,
        contentType: v.contentType,
        fileSizeBytes: v.fileSizeBytes,
      });
      return {
        s3Key,
        uploadUrl,
        contentType: v.contentType,
        fileSizeBytes: v.fileSizeBytes,
        expiresInSeconds: 300,
      };
    }

    case 'saveLetterheadVersion': {
      requireRole(caller, ['Doctor'], 'save uploaded letterhead version');
      const payload = parseJson(args.payloadJson);
      const v = validateLetterheadUploadInput(payload);
      const margins = validateLetterheadMarginsInput(payload);
      const s3Key = String(payload.s3Key ?? '').trim();
      sanitizeClinicPrefix(caller.clinicId, s3Key);

      // Server verifies actual uploaded S3 size <= 5 MB and magic bytes (%PNG / JPEG SOI).
      const verified = await storage.verifyUploadedObject({
        s3Key,
        expectedContentType: v.contentType,
      });

      const existingRes = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      const existing = (existingRes.Items ??
        []) as unknown as ClinicLetterheadRecord[];
      const maxVersion = existing.reduce(
        (acc, row) => Math.max(acc, Number(row.version ?? 0)),
        0,
      );

      const record: ClinicLetterheadRecord = {
        id: randomUUID(),
        clinicId: caller.clinicId,
        version: maxVersion + 1,
        status: 'Awaiting',
        s3Key,
        fileName: v.fileName,
        contentType: v.contentType,
        fileSizeBytes: verified.contentLength,
        headerMm: margins.headerMm,
        footerMm: margins.footerMm,
        leftMm: margins.leftMm,
        rightMm: margins.rightMm,
        uploadedById: caller.userId,
        approvedById: null,
        approvedByName: null,
        approvedAt: null,
        createdAt: now,
        updatedAt: now,
      };

      await doc.send(
        new PutCommand({
          TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
          Item: record,
        }),
      );
      const previewUrl = await storage.createPresignedGetUrl(s3Key);
      return { ...record, previewUrl };
    }

    case 'updateLetterheadMargins': {
      requireRole(caller, ['Doctor'], 'update letterhead A4 margins');
      const payload = parseJson(args.payloadJson);
      const letterheadId = String(payload.letterheadId ?? '').trim();
      if (!letterheadId) {
        throw new ValidationError('letterheadId is required.');
      }
      const margins = validateLetterheadMarginsInput(payload);

      const res = await doc.send(
        new GetCommand({
          TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
          Key: { id: letterheadId },
        }),
      );
      const item = res.Item as ClinicLetterheadRecord | undefined;
      if (!item) throw new ValidationError('Letterhead version not found.');
      requireSameClinic(caller, item.clinicId);

      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
          Key: { id: letterheadId },
          UpdateExpression:
            'SET headerMm = :hm, footerMm = :fm, leftMm = :lm, rightMm = :rm, updatedAt = :at',
          ExpressionAttributeValues: {
            ':hm': margins.headerMm,
            ':fm': margins.footerMm,
            ':lm': margins.leftMm,
            ':rm': margins.rightMm,
            ':at': now,
          },
        }),
      );
      const updated = { ...item, ...margins, updatedAt: now };
      const previewUrl = await storage.createPresignedGetUrl(updated.s3Key);
      return { ...updated, previewUrl };
    }

    case 'approveLetterheadVersion': {
      requireRole(caller, ['Doctor'], 'approve clinic letterhead version');
      const letterheadId = String(args.letterheadId ?? '').trim();
      if (!letterheadId) {
        throw new ValidationError('letterheadId is required.');
      }

      const [targetRes, clinicRes, doctorIdentity] = await Promise.all([
        doc.send(
          new GetCommand({
            TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
            Key: { id: letterheadId },
          }),
        ),
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': caller.clinicId },
          }),
        ),
        resolveDoctorIdentity(caller, doc),
      ]);
      const target = targetRes.Item as ClinicLetterheadRecord | undefined;
      if (!target) throw new ValidationError('Letterhead version not found.');
      requireSameClinic(caller, target.clinicId);

      const allClinicVersions = (clinicRes.Items ??
        []) as unknown as ClinicLetterheadRecord[];
      const previouslyApproved = allClinicVersions.filter(
        (v) => v.id !== target.id && v.status === 'Approved',
      );

      const transactItems: NonNullable<
        ConstructorParameters<typeof TransactWriteCommand>[0]['TransactItems']
      > = previouslyApproved.map((prev) => ({
        Update: {
          TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
          Key: { id: prev.id },
          UpdateExpression: 'SET #s = :arch, updatedAt = :at',
          ExpressionAttributeNames: { '#s': 'status' },
          ExpressionAttributeValues: { ':arch': 'Archived', ':at': now },
        },
      }));

      transactItems.push({
        Update: {
          TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
          Key: { id: target.id },
          UpdateExpression:
            'SET #s = :app, approvedById = :uid, approvedByName = :uname, approvedAt = :at, updatedAt = :at',
          ExpressionAttributeNames: { '#s': 'status' },
          ExpressionAttributeValues: {
            ':app': 'Approved',
            ':uid': caller.userId,
            ':uname': doctorIdentity.doctorName,
            ':at': now,
          },
        },
      });

      transactItems.push({
        Put: {
          TableName: tbl('TABLE_AUDIT_LOG'),
          Item: buildAuditEntry({
            id: randomUUID(),
            caller,
            action: 'approveLetterheadVersion',
            resourceType: 'ClinicLetterhead',
            resourceId: target.id,
            outcome: 'Allowed',
            summary: `Approved ClinicLetterhead v${target.version} (archived ${previouslyApproved.length} prior version(s))`,
            timestamp: now,
          }),
        },
      });

      await doc.send(
        new TransactWriteCommand({
          TransactItems: transactItems,
        }),
      );

      const approved: ClinicLetterheadRecord = {
        ...target,
        status: 'Approved',
        approvedById: caller.userId,
        approvedByName: doctorIdentity.doctorName,
        approvedAt: now,
        updatedAt: now,
      };
      const previewUrl = await storage.createPresignedGetUrl(approved.s3Key);
      return { ...approved, previewUrl };
    }

    case 'listClinicLetterheadVersions': {
      requireRole(
        caller,
        ['Doctor', 'Receptionist', 'Pharmacist'],
        'list clinic letterheads',
      );
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_CLINIC_LETTERHEAD'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      const rows = (res.Items ?? []) as unknown as ClinicLetterheadRecord[];
      rows.sort((a, b) => b.version - a.version);
      const versions = await Promise.all(
        rows.map(async (row) => ({
          ...row,
          previewUrl: await storage.createPresignedGetUrl(row.s3Key),
        })),
      );
      const approved =
        versions.find((v) => v.status === 'Approved') ?? null;
      return { approved, versions };
    }

    default:
      throw new ValidationError(
        `Unsupported letterhead operation: ${String(field)}`,
      );
  }
}
