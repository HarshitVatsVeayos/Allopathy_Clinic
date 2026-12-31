// File: amplify/functions/clinical-ops/dynamo_settings.ts
// Purpose: Inventory add-on entitlement enforcement, Doctor Profile & Clinic Change Log, Soft-deleted Permits, and auto-learning Clinic Medicines.

import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { buildAuditEntry } from './audit.ts';
import { requirePlatformAdmin, requireRole } from './authz.ts';
import type { CareDocClient } from './dynamo_chronic.ts';
import { type CallerContext, ForbiddenError, ValidationError } from './types.ts';

const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(new DynamoDBClient({}));

function tbl(envKey: string): string {
  const name = process.env[envKey];
  if (!name) throw new Error(`Missing table env var: ${envKey}`);
  return name;
}

function parseJson(raw: unknown): Record<string, unknown> {
  if (typeof raw === 'string') return JSON.parse(raw) as Record<string, unknown>;
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) {
    return raw as Record<string, unknown>;
  }
  return {};
}

function parsePermitsPayload(raw: unknown): {
  permits: Array<Record<string, unknown>>;
  history: Array<Record<string, unknown>>;
} {
  const parsed = typeof raw === 'string' ? JSON.parse(raw) : raw;
  if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
    const obj = parsed as Record<string, unknown>;
    return {
      permits: Array.isArray(obj.permits)
        ? obj.permits.map((e) => ({ ...(e as Record<string, unknown>) }))
        : [],
      history: Array.isArray(obj.history)
        ? obj.history.map((e) => ({ ...(e as Record<string, unknown>) }))
        : [],
    };
  }
  return { permits: [], history: [] };
}

function parseChangeLog(raw: unknown): Array<Record<string, unknown>> {
  const parsed = typeof raw === 'string' ? JSON.parse(raw) : raw;
  return Array.isArray(parsed)
    ? parsed.map((e) => ({ ...(e as Record<string, unknown>) }))
    : [];
}

/**
 * Enforces that the clinic has the Inventory & Pharmacy Add-on enabled.
 * Legacy test clinics without explicit `inventoryEnabled: false` stay enabled unless toggled off;
 * newly onboarded standard clinics initialize `inventoryEnabled: false`.
 */
export async function requireInventoryAddonEnabled(
  caller: CallerContext,
  doc: CareDocClient = defaultDoc,
): Promise<void> {
  if (caller.role === 'PlatformAdmin') return;
  if (!process.env.TABLE_CLINIC) return;
  let clinic: Record<string, unknown> | undefined;
  const direct = await doc.send(
    new GetCommand({ TableName: tbl('TABLE_CLINIC'), Key: { id: caller.clinicId } }),
  );
  clinic = direct.Item as Record<string, unknown> | undefined;
  if (!clinic) {
    const scanRes = await doc.send(
      new ScanCommand({
        TableName: tbl('TABLE_CLINIC'),
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': caller.clinicId },
      }),
    );
    clinic = (scanRes.Items ?? [])[0] as Record<string, unknown> | undefined;
  }
  if (clinic && clinic.inventoryEnabled === false) {
    throw new ForbiddenError(
      'Pharmacy & Inventory add-on is not enabled for this clinic. Ask VEAYOS Admin to enable it.',
    );
  }
}

/** Automatically saves custom prescribed medicines into the clinic catalog (`clinicId`-scoped). */
export async function autoLearnMedicinesToClinicCatalog(
  caller: CallerContext,
  items: Array<Record<string, unknown>>,
  doc: CareDocClient = defaultDoc,
): Promise<number> {
  if (!process.env.TABLE_MEDICINE || !Array.isArray(items) || items.length === 0) {
    return 0;
  }
  const existingRes = await doc.send(
    new ScanCommand({
      TableName: tbl('TABLE_MEDICINE'),
      FilterExpression: 'clinicId = :c',
      ExpressionAttributeValues: { ':c': caller.clinicId },
    }),
  );
  const existing = (existingRes.Items ?? []) as Array<Record<string, unknown>>;
  const knownKeys = new Set(
    existing.map(
      (m) =>
        `${String(m.brandName ?? '').trim().toLowerCase()}|${String(m.strength ?? '').trim().toLowerCase()}`,
    ),
  );

  let added = 0;
  const now = new Date().toISOString();
  for (const raw of items) {
    const brandName = String(raw.medicineName ?? raw.brandName ?? '').trim();
    if (brandName.length < 2) continue;
    const strength = String(raw.strength ?? raw.dose ?? '').trim();
    const key = `${brandName.toLowerCase()}|${strength.toLowerCase()}`;
    if (knownKeys.has(key)) continue;
    knownKeys.add(key);

    await doc.send(
      new PutCommand({
        TableName: tbl('TABLE_MEDICINE'),
        Item: {
          id: randomUUID(),
          clinicId: caller.clinicId,
          genericName: String(raw.genericName ?? brandName).trim() || brandName,
          brandName,
          drugClass: String(raw.drugClass ?? 'Clinic Preset').trim() || 'Clinic Preset',
          form: String(raw.form ?? 'Tablet').trim() || 'Tablet',
          strength: strength || 'Standard',
          unit: String(raw.form ?? raw.unit ?? 'Tab').trim() || 'Tab',
          isActive: true,
          createdAt: now,
          updatedAt: now,
        },
      }),
    );
    added++;
  }
  return added;
}

/** Handles Inventory Add-on toggle, Regulatory Permits (soft-delete), and Profile & Clinic settings. */
export async function handleSettingsAddonOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
): Promise<unknown> {
  const now = new Date().toISOString();

  switch (field) {
    case 'setClinicInventoryAccess': {
      requirePlatformAdmin(caller, 'manage Pharmacy & Inventory add-on access');
      const clinicId = String(args.clinicId ?? '').trim();
      const enabled = Boolean(args.inventoryEnabled);
      if (!clinicId) throw new ValidationError('clinicId is required.');

      const cRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_CLINIC'), Key: { id: clinicId } }),
      );
      const clinic = cRes.Item as Record<string, unknown> | undefined;
      if (!clinic) throw new ValidationError(`Clinic ${clinicId} not found.`);

      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_CLINIC'),
          Key: { id: clinicId },
          UpdateExpression: 'SET inventoryEnabled = :inv, updatedAt = :u',
          ExpressionAttributeValues: { ':inv': enabled, ':u': now },
        }),
      );
      await doc.send(
        new PutCommand({
          TableName: tbl('TABLE_AUDIT_LOG'),
          Item: buildAuditEntry({
            id: randomUUID(),
            caller,
            action: 'ClinicInventoryAddonUpdated',
            resourceType: 'ClinicAccess',
            resourceId: clinicId,
            outcome: 'Allowed',
            summary: `${clinicId} Pharmacy/Inventory add-on -> ${enabled ? 'ENABLED' : 'DISABLED'}`,
            timestamp: now,
          }),
        }),
      );
      return { clinicId, inventoryEnabled: enabled, updatedAt: now };
    }

    case 'manageClinicPermit': {
      requireRole(caller, ['Doctor'], 'manage regulatory permits');
      const p = parseJson(args.payloadJson);
      const action = String(p.action ?? 'add').trim();
      const cRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_CLINIC'), Key: { id: caller.clinicId } }),
      );
      const clinic = cRes.Item as Record<string, unknown> | undefined;
      if (!clinic) throw new ValidationError('Clinic record not found.');

      const state = parsePermitsPayload(clinic.permitsJson);
      if (action === 'add') {
        const permitName = String(p.permitName ?? '').trim();
        const permitNumber = String(p.permitNumber ?? '').trim();
        const expiresOn = String(p.expiresOn ?? '').trim();
        if (permitName.length < 2 || permitNumber.length < 2) {
          throw new ValidationError('Permit name and registration number are required.');
        }
        const entry = {
          id: randomUUID(),
          permitName,
          permitNumber,
          expiresOn: expiresOn || null,
          status: 'active',
          createdAt: now,
        };
        state.permits.unshift(entry);
        state.history.unshift({
          action: `Added permit ${permitName}`,
          timestamp: now,
        });
      } else if (action === 'remove') {
        const permitId = String(p.permitId ?? '').trim();
        const idx = state.permits.findIndex((item) => item.id === permitId);
        if (idx === -1) throw new ValidationError('Permit not found.');
        const target = state.permits[idx];
        state.permits[idx] = { ...target, status: 'removed', removedAt: now };
        state.history.unshift({
          action: `Removed permit ${String(target.permitName ?? permitId)}`,
          timestamp: now,
        });
      } else {
        throw new ValidationError('Unsupported permit action.');
      }

      const changelog = parseChangeLog(clinic.profileChangeLogJson);
      changelog.unshift({
        category: 'permits',
        summary: String(state.history[0]?.action ?? 'Updated permit'),
        timestamp: now,
      });

      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_CLINIC'),
          Key: { id: caller.clinicId },
          UpdateExpression:
            'SET permitsJson = :pj, profileChangeLogJson = :cl, updatedAt = :u',
          ExpressionAttributeValues: {
            ':pj': JSON.stringify(state),
            ':cl': JSON.stringify(changelog.slice(0, 60)),
            ':u': now,
          },
        }),
      );
      return state;
    }

    case 'saveDoctorProfileAndClinic': {
      requireRole(caller, ['Doctor'], 'update doctor profile & clinic details');
      const p = parseJson(args.payloadJson);
      const clinicName = String(p.clinicName ?? '').trim();
      const doctorName = String(p.doctorName ?? '').trim();
      if (clinicName.length < 2 || doctorName.length < 2) {
        throw new ValidationError('Doctor display name and Clinic name are required.');
      }

      const [cRes, sRes] = await Promise.all([
        doc.send(
          new GetCommand({ TableName: tbl('TABLE_CLINIC'), Key: { id: caller.clinicId } }),
        ),
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_STAFF'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': caller.clinicId },
          }),
        ),
      ]);
      const clinic = cRes.Item as Record<string, unknown> | undefined;
      if (!clinic) throw new ValidationError('Clinic record not found.');
      const staff = (sRes.Items ?? []).find(
        (s) =>
          s.id === caller.staffId ||
          s.authUserId === caller.userId ||
          s.role === 'Doctor',
      ) as Record<string, unknown> | undefined;

      const qualification = String(p.qualification ?? staff?.qualification ?? '').trim();
      const regNumber = String(p.regNumber ?? staff?.regNumber ?? '').trim();
      const address = String(p.address ?? clinic.address ?? '').trim();
      const city = String(p.city ?? clinic.city ?? '').trim();
      const stateName = String(p.state ?? clinic.state ?? '').trim();
      const pincode = String(p.pincode ?? clinic.pincode ?? '').trim();
      const phone = String(p.phone ?? clinic.phone ?? '').trim();
      const whatsapp = String(p.whatsapp ?? clinic.whatsapp ?? '').trim();

      const changed: string[] = [];
      if (doctorName !== String(staff?.name ?? '')) changed.push('doctorName');
      if (qualification !== String(staff?.qualification ?? '')) changed.push('qualification');
      if (regNumber !== String(staff?.regNumber ?? '')) changed.push('registrationNo');
      if (clinicName !== String(clinic.name ?? '')) changed.push('clinicName');
      if (address !== String(clinic.address ?? '')) changed.push('address');
      if (city !== String(clinic.city ?? '')) changed.push('city');
      if (stateName !== String(clinic.state ?? '')) changed.push('state');
      if (pincode !== String(clinic.pincode ?? '')) changed.push('pincode');
      if (phone !== String(clinic.phone ?? '')) changed.push('contactPhone');
      if (whatsapp !== String(clinic.whatsapp ?? '')) changed.push('whatsapp');

      const changelog = parseChangeLog(clinic.profileChangeLogJson);
      changelog.unshift({
        category: 'profile',
        summary:
          changed.length > 0
            ? `Updated ${changed.join(', ')}`
            : 'Reviewed profile & clinic details',
        timestamp: now,
      });

      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_CLINIC'),
          Key: { id: caller.clinicId },
          UpdateExpression:
            'SET #n = :cn, address = :addr, city = :ct, #st = :sn, pincode = :pin, phone = :ph, whatsapp = :wa, profileChangeLogJson = :cl, updatedAt = :u',
          ExpressionAttributeNames: { '#n': 'name', '#st': 'state' },
          ExpressionAttributeValues: {
            ':cn': clinicName,
            ':addr': address || null,
            ':ct': city || null,
            ':sn': stateName || null,
            ':pin': pincode || null,
            ':ph': phone || null,
            ':wa': whatsapp || null,
            ':cl': JSON.stringify(changelog.slice(0, 60)),
            ':u': now,
          },
        }),
      );

      if (staff) {
        await doc.send(
          new UpdateCommand({
            TableName: tbl('TABLE_STAFF'),
            Key: { id: String(staff.id) },
            UpdateExpression:
              'SET #n = :dn, qualification = :q, regNumber = :reg, updatedAt = :u',
            ExpressionAttributeNames: { '#n': 'name' },
            ExpressionAttributeValues: {
              ':dn': doctorName,
              ':q': qualification || null,
              ':reg': regNumber || null,
              ':u': now,
            },
          }),
        );
      }

      return {
        clinicId: caller.clinicId,
        clinicName,
        doctorName,
        qualification,
        regNumber,
        address,
        city,
        state: stateName,
        pincode,
        phone,
        whatsapp,
        changeLog: changelog.slice(0, 60),
      };
    }

    default:
      throw new ValidationError(`Unsupported settings op: ${String(field)}`);
  }
}
