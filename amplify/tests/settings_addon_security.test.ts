// File: amplify/tests/settings_addon_security.test.ts
// Purpose: Unit tests for PlatformAdmin Inventory Add-on toggle, server Pharmacy blocking, Doctor auto-medicine learning, Permits/Profile change log, and zero-medicine Signed Visit Print Rx fix.

import assert from 'node:assert/strict';
import test from 'node:test';

import type { CareDocClient } from '../functions/clinical-ops/dynamo_chronic.ts';
import { handleAdminOperation } from '../functions/clinical-ops/dynamo_admin.ts';
import { handleOnboardingOperation } from '../functions/clinical-ops/dynamo_onboarding.ts';
import { handlePharmacyOperation } from '../functions/clinical-ops/dynamo_pharmacy.ts';
import { handlePrintOperation } from '../functions/clinical-ops/dynamo_print.ts';
import {
  autoLearnMedicinesToClinicCatalog,
  handleSettingsAddonOperation,
} from '../functions/clinical-ops/dynamo_settings.ts';
import {
  type CallerContext,
  ForbiddenError,
} from '../functions/clinical-ops/types.ts';

class SettingsMockDynamo implements CareDocClient {
  readonly tables: Record<string, Map<string, Record<string, unknown>>> = {
    TABLE_CLINIC: new Map(),
    TABLE_STAFF: new Map(),
    TABLE_MEDICINE: new Map(),
    TABLE_STOCK_BATCH: new Map(),
    TABLE_AUDIT_LOG: new Map(),
    TABLE_PATIENT: new Map(),
    TABLE_VISIT: new Map(),
    TABLE_PRESCRIPTION: new Map(),
    TABLE_CLINICAL_DOCUMENT: new Map(),
    TABLE_DIAGNOSIS: new Map(),
    TABLE_CLINIC_LETTERHEAD: new Map(),
  };

  constructor() {
    for (const k of Object.keys(this.tables)) {
      process.env[k] = k;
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
      const row = map.get(id);
      if (!row) throw new Error('Item not found');
      const vals = (cmd.input.ExpressionAttributeValues ?? {}) as Record<
        string,
        unknown
      >;
      if (vals[':inv'] !== undefined) row.inventoryEnabled = vals[':inv'];
      if (vals[':pj'] !== undefined) row.permitsJson = vals[':pj'];
      if (vals[':cl'] !== undefined) row.profileChangeLogJson = vals[':cl'];
      if (vals[':cn'] !== undefined) row.name = vals[':cn'];
      if (vals[':addr'] !== undefined) row.address = vals[':addr'];
      if (vals[':ct'] !== undefined) row.city = vals[':ct'];
      if (vals[':sn'] !== undefined) row.state = vals[':sn'];
      if (vals[':pin'] !== undefined) row.pincode = vals[':pin'];
      if (vals[':ph'] !== undefined) row.phone = vals[':ph'];
      if (vals[':wa'] !== undefined) row.whatsapp = vals[':wa'];
      if (vals[':dn'] !== undefined) row.name = vals[':dn'];
      if (vals[':q'] !== undefined) row.qualification = vals[':q'];
      if (vals[':reg'] !== undefined) row.regNumber = vals[':reg'];
      return {};
    }

    if (name === 'TransactWriteCommand') {
      const items = cmd.input.TransactItems as Array<Record<string, unknown>>;
      for (const ti of items) {
        if (ti.Put) {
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
        return true;
      });
      return { Items: items.map((x) => structuredClone(x)) };
    }

    throw new Error(`Unexpected command ${name}`);
  }
}

const platformAdmin: CallerContext = {
  userId: 'pa-1',
  clinicId: 'VEAYOS',
  role: 'PlatformAdmin',
};
const docStandard: CallerContext = {
  userId: 'doc-std',
  clinicId: 'D-0100',
  role: 'Doctor',
};
const recStandard: CallerContext = {
  userId: 'rec-std',
  clinicId: 'D-0100',
  role: 'Receptionist',
};

test('newly onboarded standard clinic defaults inventoryEnabled=false, blocking Pharmacy/Pharmacist until PlatformAdmin toggles ON', async () => {
  const db = new SettingsMockDynamo();
  const onboarded = (await handleOnboardingOperation(
    platformAdmin,
    'onboardClinicDoctor',
    {
      payloadJson: {
        clinicId: 'D-0100',
        doctorName: 'Dr Standard',
        clinicName: 'Standard Clinic',
        email: 'std@clinic.test',
        phone: '9800000100',
        regNumber: 'MH-100',
        qualification: 'MBBS',
        address: 'Pune',
        provisionCognito: false,
      },
    },
    db,
  )) as { clinic: Record<string, unknown> };
  assert.equal(onboarded.clinic.inventoryEnabled, false);

  // Doctor blocked from turning on their own Inventory add-on
  await assert.rejects(
    handleSettingsAddonOperation(
      docStandard,
      'setClinicInventoryAccess',
      { clinicId: 'D-0100', inventoryEnabled: true },
      db,
    ),
    ForbiddenError,
  );

  // Pharmacy ops and Pharmacist staff creation blocked while disabled
  await assert.rejects(
    handlePharmacyOperation(
      docStandard,
      'listClinicStockBatches',
      {},
      db as never,
    ),
    ForbiddenError,
  );
  await assert.rejects(
    handleAdminOperation(
      docStandard,
      'createClinicStaff',
      {
        payloadJson: {
          clinicId: 'D-0100',
          name: 'Pharm Test',
          email: 'pharm@std.test',
          role: 'Pharmacist',
          provisionCognito: false,
        },
      },
      db,
    ),
    ForbiddenError,
  );

  // PlatformAdmin enables Inventory add-on -> Pharmacy unlocks immediately
  await handleSettingsAddonOperation(
    platformAdmin,
    'setClinicInventoryAccess',
    { clinicId: 'D-0100', inventoryEnabled: true },
    db,
  );
  const batches = await handlePharmacyOperation(
    docStandard,
    'listClinicStockBatches',
    {},
    db as never,
  );
  assert.deepEqual(batches, []);
});

test('Doctor auto-learns prescribed custom medicines per clinic without duplicating identical medicine+strength', async () => {
  const db = new SettingsMockDynamo();
  const added1 = await autoLearnMedicinesToClinicCatalog(
    docStandard,
    [
      {
        medicineName: 'VeayosCetirizine',
        genericName: 'Cetirizine',
        strength: '10 mg',
        form: 'Tablet',
      },
    ],
    db,
  );
  const added2 = await autoLearnMedicinesToClinicCatalog(
    docStandard,
    [
      {
        medicineName: 'veayoscetirizine',
        strength: '10 MG',
      },
    ],
    db,
  );
  assert.equal(added1, 1);
  assert.equal(added2, 0);
  assert.equal(db.tables.TABLE_MEDICINE.size, 1);
});

test('Permits soft-delete & Profile Change Log require Doctor role and track history', async () => {
  const db = new SettingsMockDynamo();
  db.tables.TABLE_CLINIC.set('D-0100', {
    id: 'D-0100',
    clinicId: 'D-0100',
    name: 'Standard Clinic',
  });
  db.tables.TABLE_STAFF.set('s1', {
    id: 's1',
    clinicId: 'D-0100',
    authUserId: 'doc-std',
    role: 'Doctor',
    name: 'Dr Old',
  });

  await assert.rejects(
    handleSettingsAddonOperation(
      recStandard,
      'manageClinicPermit',
      {
        payloadJson: {
          action: 'add',
          permitName: 'State Reg',
          permitNumber: 'MH-123',
        },
      },
      db,
    ),
    ForbiddenError,
  );

  const afterAdd = (await handleSettingsAddonOperation(
    docStandard,
    'manageClinicPermit',
    {
      payloadJson: {
        action: 'add',
        permitName: 'State Medical Reg',
        permitNumber: 'MH-9988',
        expiresOn: '2028-01-01',
      },
    },
    db,
  )) as { permits: Array<Record<string, unknown>>; history: Array<Record<string, unknown>> };
  assert.equal(afterAdd.permits.length, 1);
  const permitId = String(afterAdd.permits[0].id);

  const afterRemove = (await handleSettingsAddonOperation(
    docStandard,
    'manageClinicPermit',
    { payloadJson: { action: 'remove', permitId } },
    db,
  )) as { permits: Array<Record<string, unknown>>; history: Array<Record<string, unknown>> };
  assert.equal(afterRemove.permits[0].status, 'removed');
  assert.equal(afterRemove.history.length, 2);

  const profRes = (await handleSettingsAddonOperation(
    docStandard,
    'saveDoctorProfileAndClinic',
    {
      payloadJson: {
        doctorName: 'Dr Ananya Rao',
        qualification: 'MBBS, MD',
        regNumber: 'MH-9988',
        clinicName: 'Standard Clinic Updated',
        city: 'Pune',
        state: 'Maharashtra',
        pincode: '411001',
        phone: '9800000100',
        whatsapp: '9800000100',
      },
    },
    db,
  )) as { changeLog: Array<Record<string, unknown>> };
  assert.equal(profRes.changeLog.length >= 1, true);
});

test('Print Rx listPrintableFinalisedItems includes Signed Visits even with 0 prescribed medicines', async () => {
  const db = new SettingsMockDynamo();
  db.tables.TABLE_CLINIC.set('D-0100', {
    id: 'D-0100',
    clinicId: 'D-0100',
    name: 'Standard Clinic',
  });
  db.tables.TABLE_STAFF.set('s1', {
    id: 's1',
    clinicId: 'D-0100',
    role: 'Doctor',
    name: 'Dr Standard',
    regNumber: 'MH-100',
  });
  db.tables.TABLE_PATIENT.set('pat-1', {
    id: 'pat-1',
    clinicId: 'D-0100',
    uhid: 'P-1',
    name: 'Harshit',
    ageYears: 22,
    sex: 'Male',
    phone: '7015317143',
  });
  db.tables.TABLE_VISIT.set('vis-0med', {
    id: 'vis-0med',
    clinicId: 'D-0100',
    patientId: 'pat-1',
    status: 'Signed',
    advice: 'Hydration only',
    signedAt: '2026-12-31T10:00:00Z',
  });

  const bundle = (await handlePrintOperation(
    recStandard,
    'listPrintableFinalisedItems',
    {},
    db,
  )) as { prescriptions: Array<Record<string, unknown>> };
  assert.equal(bundle.prescriptions.length, 1);
  assert.equal(bundle.prescriptions[0].resourceType, 'Visit');
  assert.equal(bundle.prescriptions[0].prescriptionId, 'vis-0med');
  assert.deepEqual(bundle.prescriptions[0].rxLines, []);

  // Printing a Visit-only finalised Rx logs cleanly
  const logged = (await handlePrintOperation(
    recStandard,
    'recordPrintAuditEvent',
    { resourceType: 'Visit', resourceId: 'vis-0med', actionDetail: 'A4 EN' },
    db,
  )) as { recorded: boolean };
  assert.equal(logged.recorded, true);
});
