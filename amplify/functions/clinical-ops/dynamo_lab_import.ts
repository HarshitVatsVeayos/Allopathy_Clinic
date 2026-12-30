// File: amplify/functions/clinical-ops/dynamo_lab_import.ts
// Purpose: Server-enforced DynamoDB transactions for partner lab import, hold review queue, resolution, and audit.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  ScanCommand,
  TransactWriteCommand,
} from '@aws-sdk/lib-dynamodb';

import { buildAuditEntry } from './audit.ts';
import {
  effectiveBranchId,
  requireAllowedBranch,
  requireRole,
  requireSameClinic,
  resolveReadBranchIds,
  resolveWriteBranchId,
} from './authz.ts';
import type { CareDocClient } from './dynamo_chronic.ts';
import { parseLabPartnerPayload } from './lab_partner_adapters.ts';
import {
  buildLabImportRecord,
  buildMatchedLabResult,
  evaluatePartnerRowMatch,
} from './lab_partner_matcher.ts';
import { computeLabAbnormalFlag } from './lab_validation.ts';
import {
  type CallerContext,
  ForbiddenError,
  type LabImportRowRecord,
  type LabOrderRecord,
  type LabResultRecord,
  type PatientRecord,
  ValidationError,
} from './types.ts';

const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(
  new DynamoDBClient({}),
);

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

/** Handles lab partner CSV/JSON import, hold review listing, manual matching, and rejection. */
export async function handleLabImportOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
): Promise<unknown> {
  switch (field) {
    case 'importLabPartnerResults':
      return importLabPartnerResults(caller, parseJson(args.payloadJson), doc);
    case 'listClinicLabImports':
      return listClinicLabImports(caller, args.matchStatus, args.branchId, doc);
    case 'resolveLabPartnerImport':
      return resolveLabPartnerImport(
        caller,
        String(args.importId ?? ''),
        String(args.labOrderId ?? ''),
        doc,
      );
    case 'rejectLabPartnerImport':
      return rejectLabPartnerImport(
        caller,
        String(args.importId ?? ''),
        typeof args.reason === 'string' ? args.reason : undefined,
        doc,
      );
    default:
      throw new ForbiddenError(`Unsupported lab import operation: ${String(field)}`);
  }
}

async function importLabPartnerResults(
  caller: CallerContext,
  payload: Record<string, unknown>,
  doc: CareDocClient,
): Promise<Record<string, unknown>> {
  requireRole(caller, ['Doctor', 'Nurse'], 'import lab partner results');
  const branchId = resolveWriteBranchId(caller, payload.branchId);
  const parsed = parseLabPartnerPayload({
    format: payload.format,
    rawPayload: payload.rawPayload,
    partnerCode: payload.partnerCode,
  });

  const [patRes, ordRes, impRes] = await Promise.all([
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_PATIENT'),
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      }),
    ),
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_LAB_ORDER'),
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      }),
    ),
    doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_LAB_IMPORT'),
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      }),
    ),
  ]);

  const patients = (patRes.Items ?? []) as unknown as PatientRecord[];
  const patientsById = new Map(patients.map((p) => [p.id, p]));
  const patientsByUhid = new Map<string, PatientRecord[]>();
  for (const p of patients) {
    const k = p.uhid.trim().toUpperCase();
    patientsByUhid.set(k, [...(patientsByUhid.get(k) ?? []), p]);
  }

  const branchOrders = ((ordRes.Items ?? []) as unknown as LabOrderRecord[]).filter(
    (o) => effectiveBranchId(o.branchId, caller.clinicId) === branchId,
  );
  const ordersById = new Map(branchOrders.map((o) => [o.id, o]));

  const seenExternalIds = new Set<string>();
  for (const prev of (impRes.Items ?? []) as unknown as LabImportRowRecord[]) {
    if (
      prev.branchId === branchId &&
      (prev.matchStatus === 'Matched' || prev.matchStatus === 'Resolved')
    ) {
      seenExternalIds.add(prev.externalResultId);
    }
  }

  const consumedOrderIds = new Set<string>();
  const savedRows: LabImportRowRecord[] = [];
  let matchedCount = 0;
  let heldCount = 0;

  for (const row of parsed.records) {
    const decision = evaluatePartnerRowMatch({
      row,
      ordersById,
      branchOrders,
      patientsById,
      patientsByUhid,
      seenExternalIds,
      consumedOrderIds,
    });
    const now = new Date().toISOString();
    const importId = randomUUID();

    if (decision.status === 'Matched' && decision.order) {
      const resultId = randomUUID();
      const result = buildMatchedLabResult({
        id: resultId,
        clinicId: caller.clinicId,
        branchId,
        order: decision.order,
        row,
        userId: caller.userId,
        now,
      });
      const importRow = buildLabImportRecord({
        id: importId,
        clinicId: caller.clinicId,
        branchId,
        partnerCode: parsed.partnerCode,
        importFormat: parsed.format,
        row,
        matchStatus: 'Matched',
        matchReason: decision.reason,
        matchedOrderId: decision.order.id,
        matchedPatientId: decision.order.patientId,
        labResultId: resultId,
        userId: caller.userId,
        now,
      });
      const audit = buildAuditEntry({
        id: randomUUID(),
        caller,
        branchId,
        action: 'ImportLabPartnerMatched',
        resourceType: 'LabImportRecord',
        resourceId: importId,
        outcome: 'Allowed',
        summary: `Partner import matched result to LabOrder (${parsed.format})`,
        timestamp: now,
      });

      await doc.send(
        new TransactWriteCommand({
          TransactItems: [
            { Put: { TableName: tbl('TABLE_LAB_RESULT'), Item: result } },
            {
              Update: {
                TableName: tbl('TABLE_LAB_ORDER'),
                Key: { id: decision.order.id },
                UpdateExpression: 'SET #s = :completed, updatedAt = :now',
                ConditionExpression: 'clinicId = :c',
                ExpressionAttributeNames: { '#s': 'status' },
                ExpressionAttributeValues: { ':completed': 'Completed', ':now': now, ':c': caller.clinicId },
              },
            },
            { Put: { TableName: tbl('TABLE_LAB_IMPORT'), Item: importRow } },
            { Put: { TableName: tbl('TABLE_AUDIT_LOG'), Item: audit } },
          ],
        }),
      );
      consumedOrderIds.add(decision.order.id);
      if (row.explicitExternalId) seenExternalIds.add(row.externalResultId);
      matchedCount++;
      savedRows.push(importRow);
    } else {
      const heldRow = buildLabImportRecord({
        id: importId,
        clinicId: caller.clinicId,
        branchId,
        partnerCode: parsed.partnerCode,
        importFormat: parsed.format,
        row,
        matchStatus: decision.status,
        matchReason: decision.reason,
        matchedPatientId: decision.patient?.id,
        userId: caller.userId,
        now,
      });
      const audit = buildAuditEntry({
        id: randomUUID(),
        caller,
        branchId,
        action: 'ImportLabPartnerHeld',
        resourceType: 'LabImportRecord',
        resourceId: importId,
        outcome: 'Allowed',
        summary: `Partner import held (${decision.status}) for manual clinical review`,
        timestamp: now,
      });
      await doc.send(
        new TransactWriteCommand({
          TransactItems: [
            { Put: { TableName: tbl('TABLE_LAB_IMPORT'), Item: heldRow } },
            { Put: { TableName: tbl('TABLE_AUDIT_LOG'), Item: audit } },
          ],
        }),
      );
      heldCount++;
      savedRows.push(heldRow);
    }
  }

  return {
    batchId: randomUUID(),
    partnerCode: parsed.partnerCode,
    importFormat: parsed.format,
    branchId,
    totalRows: savedRows.length,
    matchedCount,
    heldCount,
    imports: savedRows,
  };
}

async function listClinicLabImports(
  caller: CallerContext,
  rawStatus: unknown,
  rawBranchId: unknown,
  doc: CareDocClient,
): Promise<LabImportRowRecord[]> {
  requireRole(caller, ['Doctor', 'Nurse'], 'list partner lab imports');
  const branchIds = new Set(resolveReadBranchIds(caller, rawBranchId));
  const statusFilter = typeof rawStatus === 'string' ? rawStatus.trim() : '';

  const res = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_LAB_IMPORT'),
      FilterExpression: 'clinicId = :c',
      ExpressionAttributeValues: { ':c': caller.clinicId },
    }),
  );
  return ((res.Items ?? []) as unknown as LabImportRowRecord[])
    .filter((r) => branchIds.has(effectiveBranchId(r.branchId, caller.clinicId)))
    .filter((r) => !statusFilter || r.matchStatus === statusFilter)
    .sort((a, b) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? '')));
}

async function resolveLabPartnerImport(
  caller: CallerContext,
  importId: string,
  labOrderId: string,
  doc: CareDocClient,
): Promise<LabImportRowRecord> {
  requireRole(caller, ['Doctor', 'Nurse'], 'resolve held partner lab result');
  const cleanImportId = importId.trim();
  const cleanOrderId = labOrderId.trim();
  if (!cleanImportId || !cleanOrderId) {
    throw new ValidationError('importId and labOrderId are required.');
  }

  const impRes = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_LAB_IMPORT'), Key: { id: cleanImportId } }),
  );
  const imp = impRes.Item as LabImportRowRecord | undefined;
  if (!imp) throw new ValidationError('Lab import record not found.');
  requireSameClinic(caller, imp.clinicId);
  const impBranch = requireAllowedBranch(caller, imp.branchId);
  if (imp.matchStatus !== 'Unmatched' && imp.matchStatus !== 'Ambiguous') {
    throw new ValidationError(`Only held imports can be resolved (current: ${imp.matchStatus}).`);
  }

  const ordRes = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_LAB_ORDER'), Key: { id: cleanOrderId } }),
  );
  const order = ordRes.Item as LabOrderRecord | undefined;
  if (!order) throw new ValidationError('Target lab order not found.');
  requireSameClinic(caller, order.clinicId);
  if (requireAllowedBranch(caller, order.branchId) !== impBranch) {
    throw new ValidationError('Held partner import must match a LabOrder in the same branch.');
  }
  if (order.status === 'Cancelled' || order.status === 'Completed') {
    throw new ValidationError(`Cannot link held import to a ${order.status} lab order.`);
  }

  const now = new Date().toISOString();
  const resultId = randomUUID();
  // Why: Recompute abnormalFlag strictly against bounds supplied on the import; never invent ranges.
  const abnormalFlag = computeLabAbnormalFlag({
    valueNumeric: imp.valueNumeric,
    referenceLow: imp.referenceLow,
    referenceHigh: imp.referenceHigh,
    requestedFlag: imp.abnormalFlag === 'Critical' ? 'Critical' : undefined,
  });
  const result: LabResultRecord = {
    id: resultId,
    clinicId: caller.clinicId,
    branchId: impBranch,
    labOrderId: order.id,
    patientId: order.patientId,
    testName: order.testName,
    valueText: imp.valueText,
    ...(imp.valueNumeric !== undefined ? { valueNumeric: imp.valueNumeric } : {}),
    ...(imp.unit ? { unit: imp.unit } : {}),
    ...(imp.referenceRange ? { referenceRange: imp.referenceRange } : {}),
    ...(imp.referenceLow !== undefined ? { referenceLow: imp.referenceLow } : {}),
    ...(imp.referenceHigh !== undefined ? { referenceHigh: imp.referenceHigh } : {}),
    abnormalFlag,
    resultDate: imp.resultDate,
    uploadedById: caller.userId,
    createdAt: now,
    updatedAt: now,
  };
  const updatedImport: LabImportRowRecord = {
    ...imp,
    matchStatus: 'Resolved',
    matchReason: 'Manually linked during clinical review.',
    matchedOrderId: order.id,
    matchedPatientId: order.patientId,
    labResultId: resultId,
    reviewedById: caller.userId,
    reviewedAt: now,
    updatedAt: now,
  };
  const audit = buildAuditEntry({
    id: randomUUID(),
    caller,
    branchId: impBranch,
    action: 'ResolveLabPartnerImport',
    resourceType: 'LabImportRecord',
    resourceId: imp.id,
    outcome: 'Allowed',
    summary: 'Resolved held partner lab result to clinic/branch LabOrder',
    timestamp: now,
  });

  await doc.send(
    new TransactWriteCommand({
      TransactItems: [
        { Put: { TableName: tbl('TABLE_LAB_RESULT'), Item: result } },
        {
          Update: {
            TableName: tbl('TABLE_LAB_ORDER'),
            Key: { id: order.id },
            UpdateExpression: 'SET #s = :completed, updatedAt = :now',
            ConditionExpression: 'clinicId = :c',
            ExpressionAttributeNames: { '#s': 'status' },
            ExpressionAttributeValues: { ':completed': 'Completed', ':now': now, ':c': caller.clinicId },
          },
        },
        {
          Update: {
            TableName: tbl('TABLE_LAB_IMPORT'),
            Key: { id: imp.id },
            UpdateExpression:
              'SET matchStatus = :st, matchReason = :mr, matchedOrderId = :oid, matchedPatientId = :pid, labResultId = :rid, reviewedById = :rb, reviewedAt = :ra, updatedAt = :ra',
            ConditionExpression: 'clinicId = :c AND (matchStatus = :u OR matchStatus = :a)',
            ExpressionAttributeValues: {
              ':st': 'Resolved',
              ':mr': updatedImport.matchReason,
              ':oid': order.id,
              ':pid': order.patientId,
              ':rid': resultId,
              ':rb': caller.userId,
              ':ra': now,
              ':c': caller.clinicId,
              ':u': 'Unmatched',
              ':a': 'Ambiguous',
            },
          },
        },
        { Put: { TableName: tbl('TABLE_AUDIT_LOG'), Item: audit } },
      ],
    }),
  );
  return updatedImport;
}

async function rejectLabPartnerImport(
  caller: CallerContext,
  importId: string,
  rawReason: string | undefined,
  doc: CareDocClient,
): Promise<LabImportRowRecord> {
  requireRole(caller, ['Doctor', 'Nurse'], 'reject held partner lab result');
  const cleanImportId = importId.trim();
  if (!cleanImportId) throw new ValidationError('importId is required.');

  const impRes = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_LAB_IMPORT'), Key: { id: cleanImportId } }),
  );
  const imp = impRes.Item as LabImportRowRecord | undefined;
  if (!imp) throw new ValidationError('Lab import record not found.');
  requireSameClinic(caller, imp.clinicId);
  const impBranch = requireAllowedBranch(caller, imp.branchId);
  if (imp.matchStatus !== 'Unmatched' && imp.matchStatus !== 'Ambiguous') {
    throw new ValidationError(`Only held imports can be rejected (current: ${imp.matchStatus}).`);
  }

  const now = new Date().toISOString();
  const reason = (rawReason ?? '').trim() || 'Rejected by clinician during import review.';
  const updated: LabImportRowRecord = {
    ...imp,
    matchStatus: 'Rejected',
    matchReason: reason.slice(0, 200),
    reviewedById: caller.userId,
    reviewedAt: now,
    updatedAt: now,
  };
  const audit = buildAuditEntry({
    id: randomUUID(),
    caller,
    branchId: impBranch,
    action: 'RejectLabPartnerImport',
    resourceType: 'LabImportRecord',
    resourceId: imp.id,
    outcome: 'Allowed',
    summary: 'Rejected held partner lab import row without recording clinical result',
    timestamp: now,
  });

  await doc.send(
    new TransactWriteCommand({
      TransactItems: [
        {
          Update: {
            TableName: tbl('TABLE_LAB_IMPORT'),
            Key: { id: imp.id },
            UpdateExpression:
              'SET matchStatus = :st, matchReason = :mr, reviewedById = :rb, reviewedAt = :ra, updatedAt = :ra',
            ConditionExpression: 'clinicId = :c AND (matchStatus = :u OR matchStatus = :a)',
            ExpressionAttributeValues: {
              ':st': 'Rejected',
              ':mr': updated.matchReason,
              ':rb': caller.userId,
              ':ra': now,
              ':c': caller.clinicId,
              ':u': 'Unmatched',
              ':a': 'Ambiguous',
            },
          },
        },
        { Put: { TableName: tbl('TABLE_AUDIT_LOG'), Item: audit } },
      ],
    }),
  );
  return updated;
}
