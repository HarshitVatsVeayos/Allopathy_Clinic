// File: amplify/tests/queue_modes_print_security.test.ts
// Purpose: Unit tests for Doctor/PlatformAdmin queue mode ownership, Reception lock, queue preservation, and finalised-only Print Rx security.

import assert from 'node:assert/strict';
import test from 'node:test';

import { handleOnboardingOperation } from '../functions/clinical-ops/dynamo_onboarding.ts';
import { handlePrintOperation } from '../functions/clinical-ops/dynamo_print.ts';
import { type CallerContext, ForbiddenError, ValidationError } from '../functions/clinical-ops/types.ts';

function setupEnv() {
  const tables = new Map<string, Map<string, Record<string, unknown>>>();
  const envMap: Record<string, string> = {
    TABLE_CLINIC: 'MockClinic',
    TABLE_STAFF: 'MockStaff',
    TABLE_PATIENT: 'MockPatient',
    TABLE_VISIT: 'MockVisit',
    TABLE_PRESCRIPTION: 'MockRx',
    TABLE_CLINICAL_DOCUMENT: 'MockDoc',
    TABLE_DIAGNOSIS: 'MockDiagnosis',
    TABLE_PRIVATE_NOTE: 'MockPrivateNote',
    TABLE_QUEUE_ENTRY: 'MockQueue',
    TABLE_AUDIT_LOG: 'MockAudit',
  };
  for (const [k, tName] of Object.entries(envMap)) {
    process.env[k] = tName;
    tables.set(tName, new Map());
  }

  tables.get('MockClinic')!.set('clinic-a', {
    id: 'clinic-a',
    clinicId: 'clinic-a',
    name: 'Clinic A',
    queueOwnershipMode: 'ReceptionLed',
    isActive: true,
  });
  tables.get('MockClinic')!.set('clinic-b', {
    id: 'clinic-b',
    clinicId: 'clinic-b',
    name: 'Clinic B',
    queueOwnershipMode: 'ReceptionLed',
    isActive: true,
  });
  tables.get('MockStaff')!.set('doc-a', {
    id: 'doc-a',
    clinicId: 'clinic-a',
    name: 'Dr. A',
    regNumber: 'REG-A1',
    role: 'Doctor',
    isActive: true,
  });
  tables.get('MockQueue')!.set('q-today', {
    id: 'q-today',
    clinicId: 'clinic-a',
    patientId: 'pat-1',
    tokenNumber: 'T-001',
    queueDate: '2026-12-31',
    status: 'Waiting',
  });
  tables.get('MockPatient')!.set('pat-1', {
    id: 'pat-1',
    clinicId: 'clinic-a',
    name: 'Pat One',
    uhid: 'UH-01',
    ageYears: 32,
    sex: 'Female',
    phone: '9800000001',
  });
  tables.get('MockVisit')!.set('vis-signed', {
    id: 'vis-signed',
    clinicId: 'clinic-a',
    patientId: 'pat-1',
    status: 'Signed',
    signedAt: '2026-12-31T08:00:00Z',
    advice: 'Hydrate well',
    followUpDate: '2027-01-07',
  });
  tables.get('MockVisit')!.set('vis-draft', {
    id: 'vis-draft',
    clinicId: 'clinic-a',
    patientId: 'pat-1',
    status: 'Draft',
  });
  tables.get('MockVisit')!.set('vis-sup', {
    id: 'vis-sup',
    clinicId: 'clinic-a',
    patientId: 'pat-1',
    status: 'Superseded',
  });
  tables.get('MockDiagnosis')!.set('diag-1', {
    id: 'diag-1',
    clinicId: 'clinic-a',
    visitId: 'vis-signed',
    description: 'Acute pharyngitis',
    icd10Code: 'J02',
  });
  tables.get('MockPrivateNote')!.set('note-1', {
    id: 'note-1',
    clinicId: 'clinic-a',
    visitId: 'vis-signed',
    noteText: 'CONFIDENTIAL DOCTOR NOTE',
  });
  tables.get('MockRx')!.set('rx-signed', {
    id: 'rx-signed',
    clinicId: 'clinic-a',
    visitId: 'vis-signed',
    patientId: 'pat-1',
    status: 'Signed',
    signedAt: '2026-12-31T08:01:00Z',
    itemsJson: JSON.stringify([{ medicineName: 'TestMed', dose: '1 tab' }]),
  });
  tables.get('MockRx')!.set('rx-draft', {
    id: 'rx-draft',
    clinicId: 'clinic-a',
    visitId: 'vis-draft',
    patientId: 'pat-1',
    status: 'Draft',
    itemsJson: '[]',
  });
  tables.get('MockRx')!.set('rx-sup', {
    id: 'rx-sup',
    clinicId: 'clinic-a',
    visitId: 'vis-sup',
    patientId: 'pat-1',
    status: 'Superseded',
    itemsJson: '[]',
  });
  tables.get('MockDoc')!.set('doc-signed', {
    id: 'doc-signed',
    clinicId: 'clinic-a',
    visitId: 'vis-signed',
    patientId: 'pat-1',
    status: 'Signed',
    docType: 'MedicalCertificate',
    title: 'Medical Certificate',
    bodyText: 'Advised 3 days rest',
    diagnosisSummary: 'Secret Diagnosis Summary',
    signedAt: '2026-12-31T08:05:00Z',
  });
  tables.get('MockDoc')!.set('doc-draft', {
    id: 'doc-draft',
    clinicId: 'clinic-a',
    visitId: 'vis-draft',
    patientId: 'pat-1',
    status: 'Draft',
    title: 'Draft Cert',
  });

  const doc = {
    async send(cmd: unknown) {
      const c = cmd as { constructor?: { name?: string }; input?: Record<string, unknown> };
      const name = c.constructor?.name ?? '';
      const input = c.input ?? {};
      const store = tables.get(String(input.TableName ?? '')) ?? new Map();
      if (name === 'GetCommand') {
        const key = (input.Key as Record<string, unknown>).id;
        return { Item: store.get(String(key)) };
      }
      if (name === 'PutCommand') {
        const item = input.Item as Record<string, unknown>;
        store.set(String(item.id), { ...item });
        return {};
      }
      if (name === 'UpdateCommand') {
        const key = String((input.Key as Record<string, unknown>).id);
        const cur = store.get(key) ?? { id: key };
        const vals = (input.ExpressionAttributeValues ?? {}) as Record<string, unknown>;
        const expr = String(input.UpdateExpression ?? '').replace(/^SET\s+/i, '');
        for (const part of expr.split(',')) {
          const [lhs, rhs] = part.split('=').map((x) => x.trim());
          if (lhs && rhs && rhs in vals) cur[lhs] = vals[rhs];
        }
        store.set(key, cur);
        return {};
      }
      if (name === 'ScanCommand') {
        let items = Array.from(store.values());
        if (input.FilterExpression === 'clinicId = :c') {
          const cid = (input.ExpressionAttributeValues as Record<string, unknown>)[':c'];
          items = items.filter((i) => i.clinicId === cid);
        }
        return { Items: items };
      }
      return {};
    },
  };

  return { tables, doc };
}

const platformCaller: CallerContext = { userId: 'pa', clinicId: 'VEAYOS', role: 'PlatformAdmin', groups: ['PlatformAdmin'] };
const docACaller: CallerContext = { userId: 'da', clinicId: 'clinic-a', role: 'Doctor', groups: ['Doctor'], staffId: 'doc-a' };
const docBCaller: CallerContext = { userId: 'db', clinicId: 'clinic-b', role: 'Doctor', groups: ['Doctor'] };
const recACaller: CallerContext = { userId: 'ra', clinicId: 'clinic-a', role: 'Receptionist', groups: ['Receptionist'] };
const pharmACaller: CallerContext = { userId: 'pha', clinicId: 'clinic-a', role: 'Pharmacist', groups: ['Pharmacist'] };

test('Queue mode changed ONLY by Doctor (own clinic) or PlatformAdmin, preserves queue, and blocks Reception/Pharmacist', async () => {
  const { tables, doc } = setupEnv();
  const dummyCog = { async send() { return {}; } };

  // Doctor switches own clinic to DoctorLed
  const res1 = (await handleOnboardingOperation(
    docACaller,
    'setClinicQueueMode',
    { queueOwnershipMode: 'DoctorLed' },
    doc,
    dummyCog,
  )) as { queueOwnershipMode: string };
  assert.equal(res1.queueOwnershipMode, 'DoctorLed');
  assert.equal(tables.get('MockQueue')!.size, 1, 'Queue entries preserved on mode switch');

  // PlatformAdmin switches clinic-a back to ReceptionLed
  const res2 = (await handleOnboardingOperation(
    platformCaller,
    'setClinicQueueMode',
    { queueOwnershipMode: 'ReceptionLed', clinicId: 'clinic-a' },
    doc,
    dummyCog,
  )) as { queueOwnershipMode: string };
  assert.equal(res2.queueOwnershipMode, 'ReceptionLed');

  // Receptionist, Pharmacist, and cross-clinic Doctor blocked
  await assert.rejects(
    () => handleOnboardingOperation(recACaller, 'setClinicQueueMode', { queueOwnershipMode: 'DoctorLed' }, doc, dummyCog),
    ForbiddenError,
  );
  await assert.rejects(
    () => handleOnboardingOperation(pharmACaller, 'setClinicQueueMode', { queueOwnershipMode: 'DoctorLed' }, doc, dummyCog),
    ForbiddenError,
  );
  await assert.rejects(
    () => handleOnboardingOperation(docBCaller, 'setClinicQueueMode', { queueOwnershipMode: 'DoctorLed', clinicId: 'clinic-a' }, doc, dummyCog),
    ForbiddenError,
  );
});

test('Print Rx & Records return Signed only (no Draft/Superseded, no private notes) and strip diagnosis for Receptionist', async () => {
  const { tables, doc } = setupEnv();

  // Receptionist receives ONLY Signed non-Superseded items with ZERO diagnosis or private notes
  const recList = (await handlePrintOperation(recACaller, 'listPrintableFinalisedItems', {}, doc)) as {
    prescriptions: Array<Record<string, unknown>>;
    documents: Array<Record<string, unknown>>;
  };
  assert.equal(recList.prescriptions.length, 1);
  assert.equal(recList.prescriptions[0].prescriptionId, 'rx-signed');
  assert.equal(recList.prescriptions[0].diagnosisText, '');
  assert.equal(recList.prescriptions[0].icd10Code, '');
  assert.equal(JSON.stringify(recList).includes('CONFIDENTIAL DOCTOR NOTE'), false);
  assert.equal(recList.documents.length, 1);
  assert.equal(recList.documents[0].id, 'doc-signed');
  assert.equal(recList.documents[0].diagnosisSummary, '');

  // Doctor receives Signed items with diagnosis intact, still zero privateNote
  const docList = (await handlePrintOperation(docACaller, 'listPrintableFinalisedItems', {}, doc)) as {
    prescriptions: Array<Record<string, unknown>>;
    documents: Array<Record<string, unknown>>;
  };
  assert.equal(docList.prescriptions[0].diagnosisText, 'Acute pharyngitis');
  assert.equal(JSON.stringify(docList).includes('CONFIDENTIAL DOCTOR NOTE'), false);

  // Pharmacist & PlatformAdmin blocked
  await assert.rejects(
    () => handlePrintOperation(pharmACaller, 'listPrintableFinalisedItems', {}, doc),
    ForbiddenError,
  );
  await assert.rejects(
    () => handlePrintOperation(platformCaller, 'listPrintableFinalisedItems', {}, doc),
    ForbiddenError,
  );

  // Print audit blocks Draft/Superseded and records Signed print in AuditLog
  await assert.rejects(
    () => handlePrintOperation(recACaller, 'recordPrintAuditEvent', { resourceType: 'Prescription', resourceId: 'rx-draft' }, doc),
    ValidationError,
  );
  await assert.rejects(
    () => handlePrintOperation(recACaller, 'recordPrintAuditEvent', { resourceType: 'Prescription', resourceId: 'rx-sup' }, doc),
    ValidationError,
  );
  await handlePrintOperation(recACaller, 'recordPrintAuditEvent', { resourceType: 'Prescription', resourceId: 'rx-signed', actionDetail: 'A4 EN' }, doc);
  const audits = Array.from(tables.get('MockAudit')!.values());
  assert.equal(audits.length, 1);
  assert.equal(audits[0].action, 'FinalisedDocumentPrinted');
});
