// File: amplify/tests/lab_partner_import_security.test.ts
// Purpose: Unit & security tests for swappable TEST CSV/JSON lab partner import, matching, hold queue, and RBAC.

import assert from 'node:assert/strict';
import test from 'node:test';

import { handleLabImportOperation } from '../functions/clinical-ops/dynamo_lab_import.ts';
import { handler } from '../functions/clinical-ops/handler.ts';
import { parseLabPartnerPayload } from '../functions/clinical-ops/lab_partner_adapters.ts';
import {
  type CallerContext,
  ForbiddenError,
  ValidationError,
} from '../functions/clinical-ops/types.ts';

function setupMockEnv(seed: Record<string, Array<Record<string, unknown>>> = {}) {
  const tables = new Map<string, Map<string, Record<string, unknown>>>();
  const envMap: Record<string, string> = {
    TABLE_PATIENT: 'MockPatient',
    TABLE_LAB_ORDER: 'MockLabOrder',
    TABLE_LAB_RESULT: 'MockLabResult',
    TABLE_LAB_IMPORT: 'MockLabImport',
    TABLE_AUDIT_LOG: 'MockAuditLog',
  };
  for (const [k, tName] of Object.entries(envMap)) {
    process.env[k] = tName;
    const m = new Map<string, Record<string, unknown>>();
    for (const row of seed[tName] ?? []) {
      m.set(String(row.id), { ...row });
    }
    tables.set(tName, m);
  }

  const doc = {
    async send(cmd: unknown) {
      const c = cmd as { constructor?: { name?: string }; input?: Record<string, unknown> };
      const name = c.constructor?.name ?? '';
      const input = c.input ?? {};
      const tableName = String(input.TableName ?? '');
      const store = tables.get(tableName) ?? new Map<string, Record<string, unknown>>();

      if (name === 'GetCommand') {
        const key = (input.Key as Record<string, unknown>)?.id;
        return { Item: store.get(String(key)) };
      }
      if (name === 'PutCommand') {
        const item = input.Item as Record<string, unknown>;
        store.set(String(item.id), { ...item });
        return {};
      }
      if (name === 'ScanCommand') {
        let items = [...store.values()];
        const expr = String(input.FilterExpression ?? '');
        const vals = (input.ExpressionAttributeValues ?? {}) as Record<string, unknown>;
        if (expr.includes('clinicId = :c')) {
          items = items.filter((r) => r.clinicId === vals[':c']);
        }
        return { Items: items };
      }
      if (name === 'TransactWriteCommand') {
        for (const tx of (input.TransactItems as Array<Record<string, unknown>>) ?? []) {
          if (tx.Put) {
            const p = tx.Put as { TableName: string; Item: Record<string, unknown> };
            tables.get(p.TableName)!.set(String(p.Item.id), { ...p.Item });
          }
          if (tx.Update) {
            const u = tx.Update as {
              TableName: string;
              Key: Record<string, unknown>;
              ExpressionAttributeValues: Record<string, unknown>;
            };
            const s = tables.get(u.TableName)!;
            const cur = { ...(s.get(String(u.Key.id)) ?? {}) };
            const v = u.ExpressionAttributeValues;
            if (v[':completed']) cur.status = v[':completed'];
            if (v[':st']) cur.matchStatus = v[':st'];
            if (v[':mr']) cur.matchReason = v[':mr'];
            if (v[':oid']) cur.matchedOrderId = v[':oid'];
            if (v[':pid']) cur.matchedPatientId = v[':pid'];
            if (v[':rid']) cur.labResultId = v[':rid'];
            if (v[':rb']) cur.reviewedById = v[':rb'];
            if (v[':ra']) {
              cur.reviewedAt = v[':ra'];
              cur.updatedAt = v[':ra'];
            }
            s.set(String(u.Key.id), cur);
          }
        }
        return {};
      }
      return {};
    },
  };

  return { tables, doc };
}

const docA: CallerContext = {
  userId: 'doc-a',
  clinicId: 'clinic-a',
  role: 'Doctor',
  assignedBranchIds: ['clinic-a__default'],
  defaultBranchId: 'clinic-a__default',
};
const nurseA: CallerContext = {
  userId: 'nurse-a',
  clinicId: 'clinic-a',
  role: 'Nurse',
  assignedBranchIds: ['clinic-a__default'],
  defaultBranchId: 'clinic-a__default',
};
const nurseWest: CallerContext = {
  userId: 'nurse-west',
  clinicId: 'clinic-a',
  role: 'Nurse',
  assignedBranchIds: ['clinic-a__west'],
  defaultBranchId: 'clinic-a__west',
};
const docB: CallerContext = {
  userId: 'doc-b',
  clinicId: 'clinic-b',
  role: 'Doctor',
  assignedBranchIds: ['clinic-b__default'],
  defaultBranchId: 'clinic-b__default',
};
const recepA: CallerContext = {
  userId: 'rec-a',
  clinicId: 'clinic-a',
  role: 'Receptionist',
  assignedBranchIds: ['clinic-a__default'],
};
const pharmA: CallerContext = {
  userId: 'ph-a',
  clinicId: 'clinic-a',
  role: 'Pharmacist',
  assignedBranchIds: ['clinic-a__default'],
};
const adminA: CallerContext = {
  userId: 'adm-a',
  clinicId: 'clinic-a',
  role: 'Admin',
  assignedBranchIds: ['clinic-a__default'],
};
const platAdmin: CallerContext = {
  userId: 'plat',
  clinicId: 'VEAYOS',
  role: 'PlatformAdmin',
  assignedBranchIds: [],
};

test('TEST CSV & JSON adapters parse quoted CSV/JSON and never invent reference ranges', () => {
  const csv = [
    'externalResultId,uhid,patientName,labOrderId,testName,valueText,valueNumeric,unit,referenceRange,referenceLow,referenceHigh,resultDate',
    'CSV-1,TEST-A1,"Fake, Pat",,HbA1c,7.4,7.4,%,"4.0 - 5.6 %",4.0,5.6,2026-12-30',
    'CSV-2,TEST-A1,"Fake, Pat",,Lipid Screen,195,195,mg/dL,,,,"2026-12-30"',
  ].join('\n');

  const parsedCsv = parseLabPartnerPayload({ format: 'TEST_CSV_V1', rawPayload: csv });
  assert.equal(parsedCsv.records.length, 2);
  assert.equal(parsedCsv.records[0].patientName, 'Fake, Pat');
  assert.equal(parsedCsv.records[0].abnormalFlag, 'High');
  // Why: Absent bounds MUST stay NotSpecified — never invented.
  assert.equal(parsedCsv.records[1].abnormalFlag, 'NotSpecified');

  const jsonPayload = JSON.stringify({
    formatVersion: 'veayos-lab-test-v1',
    partnerCode: 'TEST_PARTNER',
    records: [
      {
        externalResultId: 'JS-1',
        uhid: 'TEST-A1',
        testName: 'TSH',
        valueText: '2.1',
        valueNumeric: 2.1,
        unit: 'mIU/L',
        referenceLow: 0.4,
        referenceHigh: 4.5,
        resultDate: '2026-12-30',
      },
    ],
  });
  const parsedJson = parseLabPartnerPayload({
    format: 'TEST_JSON_V1',
    rawPayload: jsonPayload,
  });
  assert.equal(parsedJson.records[0].abnormalFlag, 'Normal');

  assert.throws(
    () =>
      parseLabPartnerPayload({
        format: 'TEST_JSON_V1',
        rawPayload: JSON.stringify({
          formatVersion: 'veayos-lab-test-v1',
          records: [
            {
              externalResultId: 'BAD',
              testName: 'TSH',
              valueText: '2.1',
              valueNumeric: 2.1,
              referenceLow: 5,
              referenceHigh: 2,
            },
          ],
        }),
      }),
    ValidationError,
  );
});

test('Matching imports results + completes LabOrder; unmatched/ambiguous rows are held without inventing ranges', async () => {
  const { tables, doc } = setupMockEnv({
    MockPatient: [
      { id: 'pat-a1', clinicId: 'clinic-a', uhid: 'FAKE-A1', name: 'Fake One' },
      { id: 'pat-b1', clinicId: 'clinic-b', uhid: 'FAKE-B1', name: 'Fake B' },
    ],
    MockLabOrder: [
      {
        id: 'ord-hba1c',
        clinicId: 'clinic-a',
        branchId: 'clinic-a__default',
        patientId: 'pat-a1',
        testName: 'HbA1c',
        status: 'Ordered',
      },
      {
        id: 'ord-fbs',
        clinicId: 'clinic-a',
        branchId: 'clinic-a__default',
        patientId: 'pat-a1',
        testName: 'FBS',
        status: 'SampleCollected',
      },
      {
        id: 'ord-cbc-1',
        clinicId: 'clinic-a',
        branchId: 'clinic-a__default',
        patientId: 'pat-a1',
        testName: 'CBC',
        status: 'Ordered',
      },
      {
        id: 'ord-cbc-2',
        clinicId: 'clinic-a',
        branchId: 'clinic-a__default',
        patientId: 'pat-a1',
        testName: 'CBC',
        status: 'Ordered',
      },
      {
        id: 'ord-cancelled',
        clinicId: 'clinic-a',
        branchId: 'clinic-a__default',
        patientId: 'pat-a1',
        testName: 'TSH',
        status: 'Cancelled',
      },
      {
        id: 'ord-west',
        clinicId: 'clinic-a',
        branchId: 'clinic-a__west',
        patientId: 'pat-a1',
        testName: 'ESR',
        status: 'Ordered',
      },
    ],
  });

  const csv = [
    'externalResultId,uhid,patientName,labOrderId,testName,valueText,valueNumeric,unit,referenceRange,referenceLow,referenceHigh,resultDate',
    // Matches by explicit labOrderId
    'EXT-1,FAKE-A1,Fake One,ord-hba1c,HbA1c,7.8,7.8,%,,,,2026-12-30',
    // Matches by UHID + unique open order
    'EXT-2,FAKE-A1,Fake One,,FBS,112,112,mg/dL,70 - 99 mg/dL,70,99,2026-12-30',
    // Duplicate externalResultId must be held
    'EXT-1,FAKE-A1,Fake One,ord-hba1c,HbA1c,7.8,7.8,%,,,,2026-12-30',
    // Ambiguous (2 open CBC orders) -> held as Ambiguous
    'EXT-3,FAKE-A1,Fake One,,CBC,13.4,13.4,g/dL,12 - 16 g/dL,12,16,2026-12-30',
    // Name-only row (missing UHID & orderId) -> held as Unmatched (never guesses!)
    'EXT-4,,Fake One,,Thyroid,3.1,3.1,mIU/L,,,,2026-12-30',
    // Cross-branch orderId -> held as Unmatched
    'EXT-5,FAKE-A1,Fake One,ord-west,ESR,18,18,mm/hr,,,,2026-12-30',
    // Cancelled orderId -> held as Unmatched
    'EXT-6,FAKE-A1,Fake One,ord-cancelled,TSH,4.0,4.0,mIU/L,,,,2026-12-30',
  ].join('\n');

  const summary = (await handleLabImportOperation(
    nurseA,
    'importLabPartnerResults',
    { payloadJson: JSON.stringify({ format: 'TEST_CSV_V1', rawPayload: csv }) },
    doc,
  )) as Record<string, unknown>;

  assert.equal(summary.totalRows, 7);
  assert.equal(summary.matchedCount, 2);
  assert.equal(summary.heldCount, 5);

  const results = [...tables.get('MockLabResult')!.values()];
  assert.equal(results.length, 2);
  const hba1cRes = results.find((r) => r.labOrderId === 'ord-hba1c')!;
  // Why: No reference bounds in CSV row -> abnormalFlag MUST stay NotSpecified.
  assert.equal(hba1cRes.abnormalFlag, 'NotSpecified');
  const fbsRes = results.find((r) => r.labOrderId === 'ord-fbs')!;
  assert.equal(fbsRes.abnormalFlag, 'High');

  assert.equal(tables.get('MockLabOrder')!.get('ord-hba1c')!.status, 'Completed');
  assert.equal(tables.get('MockLabOrder')!.get('ord-fbs')!.status, 'Completed');
  assert.equal(tables.get('MockLabOrder')!.get('ord-cbc-1')!.status, 'Ordered');
  assert.equal(tables.get('MockLabOrder')!.get('ord-west')!.status, 'Ordered');

  // Verify held rows include Ambiguous & Unmatched, and AuditLog contains zero patient names/values.
  const heldRows = (await handleLabImportOperation(
    docA,
    'listClinicLabImports',
    {},
    doc,
  )) as Array<Record<string, unknown>>;
  assert.equal(heldRows.length, 7);
  const ambig = heldRows.find((r) => r.externalResultId === 'EXT-3')!;
  assert.equal(ambig.matchStatus, 'Ambiguous');

  const audits = [...tables.get('MockAuditLog')!.values()];
  assert.equal(audits.length, 7);
  for (const a of audits) {
    assert.ok(!String(a.summary).includes('Fake One'));
    assert.ok(!String(a.summary).includes('7.8'));
  }

  // Manual resolution of Ambiguous CBC order completes ord-cbc-1 & creates LabResult.
  const resolved = (await handleLabImportOperation(
    docA,
    'resolveLabPartnerImport',
    { importId: ambig.id, labOrderId: 'ord-cbc-1' },
    doc,
  )) as Record<string, unknown>;
  assert.equal(resolved.matchStatus, 'Resolved');
  assert.equal(tables.get('MockLabOrder')!.get('ord-cbc-1')!.status, 'Completed');
  assert.equal(tables.get('MockLabResult')!.size, 3);

  // Manual rejection of name-only held row marks Rejected without touching any order.
  const nameOnly = heldRows.find((r) => r.externalResultId === 'EXT-4')!;
  const rejected = (await handleLabImportOperation(
    nurseA,
    'rejectLabPartnerImport',
    { importId: nameOnly.id, reason: 'No UHID on tube label' },
    doc,
  )) as Record<string, unknown>;
  assert.equal(rejected.matchStatus, 'Rejected');
  assert.equal(tables.get('MockLabResult')!.size, 3);
});

test('Role, cross-clinic, and cross-branch boundaries strictly block unauthorized callers', async () => {
  const { doc } = setupMockEnv({
    MockLabImport: [
      {
        id: 'imp-a-1',
        clinicId: 'clinic-a',
        branchId: 'clinic-a__default',
        externalResultId: 'EXT-9',
        testName: 'CBC',
        valueText: '12',
        abnormalFlag: 'NotSpecified',
        resultDate: '2026-12-30',
        matchStatus: 'Unmatched',
        importedById: 'nurse-a',
      },
    ],
    MockLabOrder: [
      {
        id: 'ord-a1',
        clinicId: 'clinic-a',
        branchId: 'clinic-a__default',
        patientId: 'pat-a1',
        testName: 'CBC',
        status: 'Ordered',
      },
    ],
  });

  // Disallowed roles fail at role gate.
  for (const denied of [recepA, pharmA, adminA, platAdmin]) {
    await assert.rejects(
      () => handleLabImportOperation(denied, 'listClinicLabImports', {}, doc),
      ForbiddenError,
    );
    await assert.rejects(
      () =>
        handleLabImportOperation(
          denied,
          'importLabPartnerResults',
          { payloadJson: JSON.stringify({ format: 'TEST_CSV_V1', rawPayload: 'a,b' }) },
          doc,
        ),
      ForbiddenError,
    );
  }

  // Cross-clinic Doctor cannot resolve or reject Clinic A imports.
  await assert.rejects(
    () =>
      handleLabImportOperation(
        docB,
        'resolveLabPartnerImport',
        { importId: 'imp-a-1', labOrderId: 'ord-a1' },
        doc,
      ),
    ForbiddenError,
  );
  await assert.rejects(
    () =>
      handleLabImportOperation(
        docB,
        'rejectLabPartnerImport',
        { importId: 'imp-a-1', reason: 'Nope' },
        doc,
      ),
    ForbiddenError,
  );

  // Cross-branch Nurse (assigned only to west) cannot access default branch import.
  await assert.rejects(
    () =>
      handleLabImportOperation(
        nurseWest,
        'resolveLabPartnerImport',
        { importId: 'imp-a-1', labOrderId: 'ord-a1' },
        doc,
      ),
    ForbiddenError,
  );

  // Signed-out caller is denied at Lambda entrypoint before touching DynamoDB.
  await assert.rejects(
    () => handler({ fieldName: 'listClinicLabImports', arguments: {} }),
    ForbiddenError,
  );
});
