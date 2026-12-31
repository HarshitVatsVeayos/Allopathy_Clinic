// File: amplify/functions/clinical-ops/dynamo_onboarding.ts
// Purpose: Idempotent atomic Doctor onboarding with Cognito rollback, email invites/resends, Access suspend/recovery, CSV presets, and first-login flow.

import { randomUUID } from 'node:crypto';
import {
  AdminAddUserToGroupCommand,
  AdminCreateUserCommand,
  AdminDeleteUserCommand,
  AdminDisableUserCommand,
  AdminEnableUserCommand,
  AdminGetUserCommand,
  AdminUpdateUserAttributesCommand,
  AdminUserGlobalSignOutCommand,
  CognitoIdentityProviderClient,
} from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
  TransactWriteCommand,
  UpdateCommand,
} from '@aws-sdk/lib-dynamodb';

import { buildAuditEntry, maskEmail, maskPhone } from './audit.ts';
import { requirePlatformAdmin, requireRole } from './authz.ts';
import type { CareDocClient } from './dynamo_chronic.ts';
import { parseCodeNamePresetsCsv, parseMedicinesPresetsCsv } from './preset_csv.ts';
import { type CallerContext, ForbiddenError, ValidationError } from './types.ts';

export interface CognitoAdminClient {
  send(cmd: unknown): Promise<Record<string, unknown>>;
}

const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const defaultCognito: CognitoAdminClient = new CognitoIdentityProviderClient({});

export const DASHBOARD_LAYOUTS = new Set([
  'practice_overview',
  'front_desk_handoff',
  'consult_focus',
  'collections_desk',
  'quarterly_review',
  'compact_day_list',
]);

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

async function resolveCognitoUsername(
  cognito: CognitoAdminClient,
  userPoolId: string,
  authUserId: string,
  email: string,
): Promise<{ username: string; userStatus?: string } | null> {
  for (const candidate of [...new Set([authUserId, email].filter(Boolean))]) {
    try {
      const res = await cognito.send(
        new AdminGetUserCommand({ UserPoolId: userPoolId, Username: candidate }),
      );
      return {
        username: String(res.Username ?? candidate),
        userStatus: typeof res.UserStatus === 'string' ? res.UserStatus : undefined,
      };
    } catch {
      // Try next identifier
    }
  }
  return null;
}

function buildWorkspaceItem(
  clinic: Record<string, unknown>,
  doctor: Record<string, unknown> | undefined,
  cognitoStatus?: string,
) {
  const docName = String(doctor?.name ?? '').trim();
  const cName = String(clinic.name ?? '').trim();
  return {
    clinicId: String(clinic.clinicId ?? clinic.id ?? ''),
    clinicName: cName || String(clinic.clinicId ?? 'Unnamed Clinic'),
    doctorStaffId: doctor?.id ? String(doctor.id) : null,
    doctorName: docName || 'Primary doctor pending',
    doctorEmail: doctor?.email ? String(doctor.email) : '',
    doctorRegNumber: doctor?.regNumber ? String(doctor.regNumber) : '',
    doctorQualification: doctor?.qualification ? String(doctor.qualification) : '',
    phone: String(clinic.phone ?? doctor?.phone ?? ''),
    address: String(clinic.address ?? ''),
    module: String(clinic.module ?? 'Allopathy'),
    queueOwnershipMode: String(clinic.queueOwnershipMode ?? 'ReceptionLed'),
    billingStatus: String(clinic.billingStatus ?? 'Paid'),
    suspensionReason: clinic.suspensionReason ? String(clinic.suspensionReason) : null,
    inventoryEnabled: clinic.inventoryEnabled !== false,
    isActive: clinic.isActive !== false,
    cognitoStatus: cognitoStatus ?? null,
    createdAt: clinic.createdAt ? String(clinic.createdAt) : '',
  };
}

/** Handles PlatformAdmin onboarding/presets/access operations & Doctor welcome/mode operations. */
export async function handleOnboardingOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
  cognito: CognitoAdminClient = defaultCognito,
): Promise<unknown> {
  const now = new Date().toISOString();
  const userPoolId = process.env.USER_POOL_ID;

  switch (field) {
    case 'suggestClinicId': {
      requirePlatformAdmin(caller, 'suggest unique clinic ID');
      const res = await doc.send(new ScanCommand({ TableName: tbl('TABLE_CLINIC') }));
      const existing = new Set(
        (res.Items ?? []).map((c) => String(c.clinicId ?? c.id ?? '').toUpperCase()),
      );
      let maxNum = 0;
      for (const id of existing) {
        const m = /^D-(\d+)$/.exec(id);
        if (m) {
          const n = Number.parseInt(m[1], 10);
          if (n > maxNum) maxNum = n;
        }
      }
      let next = maxNum + 1;
      let candidate = `D-${String(next).padStart(4, '0')}`;
      while (existing.has(candidate)) {
        next += 1;
        candidate = `D-${String(next).padStart(4, '0')}`;
      }
      return { clinicId: candidate };
    }

    case 'listProvisionedWorkspaces': {
      requirePlatformAdmin(caller, 'list provisioned workspaces');
      const [clinicsRes, staffRes] = await Promise.all([
        doc.send(new ScanCommand({ TableName: tbl('TABLE_CLINIC') })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_STAFF') })),
      ]);
      const staffByClinic = new Map<string, Array<Record<string, unknown>>>();
      for (const s of staffRes.Items ?? []) {
        const cid = String(s.clinicId ?? '').trim();
        if (!cid) continue;
        if (!staffByClinic.has(cid)) staffByClinic.set(cid, []);
        staffByClinic.get(cid)!.push(s);
      }

      const items = (clinicsRes.Items ?? [])
        .filter((c) => String(c.clinicId ?? '') !== 'VEAYOS')
        .sort((a, b) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? '')));

      return Promise.all(
        items.map(async (clinic) => {
          const cid = String(clinic.clinicId ?? clinic.id ?? '');
          const staffRows = staffByClinic.get(cid) ?? [];
          const primaryDoc =
            staffRows.find((s) => s.role === 'Doctor' && s.isActive !== false) ??
            staffRows.find((s) => s.role === 'Doctor');
          let cognitoStatus: string | undefined;
          if (userPoolId && primaryDoc) {
            const u = await resolveCognitoUsername(
              cognito,
              userPoolId,
              String(primaryDoc.authUserId ?? ''),
              String(primaryDoc.email ?? ''),
            );
            cognitoStatus = u?.userStatus;
          }
          return buildWorkspaceItem(clinic, primaryDoc, cognitoStatus);
        }),
      );
    }

    case 'onboardClinicDoctor': {
      requirePlatformAdmin(caller, 'onboard clinic doctor');
      const p = parseJson(args.payloadJson);
      const clinicId = String(p.clinicId ?? '').trim().toUpperCase();
      const doctorName = String(p.doctorName ?? '').trim();
      const clinicName = String(p.clinicName ?? '').trim();
      const email = String(p.email ?? '').trim().toLowerCase();
      const phone = String(p.phone ?? '').trim();
      const regNumber = String(p.regNumber ?? '').trim();
      const qualification = String(p.qualification ?? '').trim();
      const address = String(p.address ?? '').trim();
      const queueMode =
        p.queueOwnershipMode === 'DoctorLed' ? 'DoctorLed' : 'ReceptionLed';
      const onboardingKey = String(p.onboardingKey ?? `${clinicId}::${email}`).trim();

      if (p.module && String(p.module).trim() !== 'Allopathy') {
        throw new ValidationError('This system only provisions the Allopathy module.');
      }
      if (!/^D-\d{4,}$/.test(clinicId)) {
        throw new ValidationError('Clinic ID must follow D-XXXX format (e.g. D-0001).');
      }
      if (doctorName.length < 2 || clinicName.length < 2) {
        throw new ValidationError('Doctor name and Clinic name are required.');
      }
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        throw new ValidationError('Valid Doctor login email is required.');
      }
      if (regNumber.length < 2 || qualification.length < 2) {
        throw new ValidationError('Registration number and qualification are required.');
      }
      if (address.length < 3) {
        throw new ValidationError('Clinic address is required.');
      }
      if (phone.replace(/\D/g, '').length < 7) {
        throw new ValidationError('Valid contact phone is required.');
      }

      // Idempotency check BEFORE any Cognito or DynamoDB mutation
      const [existingClinicRes, existingStaffRes] = await Promise.all([
        doc.send(new GetCommand({ TableName: tbl('TABLE_CLINIC'), Key: { id: clinicId } })),
        doc.send(new ScanCommand({ TableName: tbl('TABLE_STAFF') })),
      ]);
      const allStaff = (existingStaffRes.Items ?? []) as Array<Record<string, unknown>>;
      const existingClinic = existingClinicRes.Item as Record<string, unknown> | undefined;
      if (existingClinic) {
        const sameClinicDoc = allStaff.find(
          (s) => String(s.clinicId ?? '') === clinicId && s.role === 'Doctor',
        );
        const sameReplay =
          (onboardingKey && existingClinic.onboardingKey === onboardingKey) ||
          (sameClinicDoc?.email === email &&
            sameClinicDoc?.name === doctorName &&
            existingClinic.name === clinicName);
        if (sameReplay && sameClinicDoc) {
          return {
            clinic: existingClinic,
            staff: sameClinicDoc,
            workspace: buildWorkspaceItem(existingClinic, sameClinicDoc, 'FORCE_CHANGE_PASSWORD'),
            idempotentReplay: true,
          };
        }
        throw new ValidationError(`Clinic ID ${clinicId} already exists.`);
      }

      if (allStaff.some((s) => String(s.email ?? '').trim().toLowerCase() === email)) {
        throw new ValidationError('A staff account with this login email already exists.');
      }

      const staffId = randomUUID();
      let authUserId: string = staffId;
      let createdCognitoUsername: string | null = null;

      if (userPoolId && p.provisionCognito !== false) {
        // Why: Never generate or return temp passwords to PlatformAdmin; Cognito emails one-time temp password directly.
        const created = await cognito.send(
          new AdminCreateUserCommand({
            UserPoolId: userPoolId,
            Username: email,
            DesiredDeliveryMediums: ['EMAIL'],
            UserAttributes: [
              { Name: 'email', Value: email },
              { Name: 'email_verified', Value: 'true' },
              { Name: 'custom:clinicId', Value: clinicId },
              { Name: 'custom:staffId', Value: staffId },
            ],
          }),
        );
        const uObj = (created.User ?? {}) as { Username?: string };
        createdCognitoUsername = String(uObj.Username ?? email);
        authUserId = createdCognitoUsername;
      }

      const clinicItem = {
        id: clinicId,
        clinicId,
        name: clinicName,
        module: 'Allopathy',
        address,
        phone,
        defaultConsultFeePaise: 50000,
        gstRatePct: 0,
        queueOwnershipMode: queueMode,
        inventoryEnabled: Boolean(p.inventoryEnabled ?? false),
        billingStatus: 'Paid',
        onboardingKey,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      };
      const staffItem = {
        id: staffId,
        clinicId,
        authUserId,
        name: doctorName,
        email,
        phone,
        role: 'Doctor',
        qualification,
        regNumber,
        hasSeenWelcome: false,
        dashboardLayout: 'practice_overview',
        dashboardPeriod: 'Weekly',
        onboardingKey,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      };
      const auditItem = buildAuditEntry({
        id: randomUUID(),
        caller,
        action: 'OnboardingCreated',
        resourceType: 'ClinicOnboarding',
        resourceId: clinicId,
        outcome: 'Allowed',
        summary: `Onboarded ${clinicId} (Allopathy, ${queueMode}) for ${maskEmail(email)} / ${maskPhone(phone)}`,
        timestamp: now,
      });

      try {
        if (userPoolId && createdCognitoUsername) {
          await cognito.send(
            new AdminAddUserToGroupCommand({
              UserPoolId: userPoolId,
              Username: createdCognitoUsername,
              GroupName: 'Doctor',
            }),
          );
        }
        await doc.send(
          new TransactWriteCommand({
            TransactItems: [
              {
                Put: {
                  TableName: tbl('TABLE_CLINIC'),
                  Item: clinicItem,
                  ConditionExpression: 'attribute_not_exists(id)',
                },
              },
              {
                Put: {
                  TableName: tbl('TABLE_STAFF'),
                  Item: staffItem,
                  ConditionExpression: 'attribute_not_exists(id)',
                },
              },
              {
                Put: {
                  TableName: tbl('TABLE_AUDIT_LOG'),
                  Item: auditItem as unknown as Record<string, unknown>,
                  ConditionExpression: 'attribute_not_exists(id)',
                },
              },
            ],
          }),
        );
      } catch (err) {
        // Compensating rollback: failure leaves zero Cognito user and zero DynamoDB rows.
        if (userPoolId && createdCognitoUsername) {
          try {
            await cognito.send(
              new AdminDeleteUserCommand({
                UserPoolId: userPoolId,
                Username: createdCognitoUsername,
              }),
            );
          } catch {
            // Preserve root failure
          }
        }
        throw err;
      }

      return {
        clinic: clinicItem,
        staff: staffItem,
        workspace: buildWorkspaceItem(clinicItem, staffItem, 'FORCE_CHANGE_PASSWORD'),
        idempotentReplay: false,
      };
    }

    case 'resendStaffInvitation': {
      requirePlatformAdmin(caller, 'resend Cognito invitation email');
      const staffId = String(args.staffId ?? '').trim();
      if (!staffId) throw new ValidationError('staffId is required.');
      const stRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_STAFF'), Key: { id: staffId } }),
      );
      const staff = stRes.Item as Record<string, unknown> | undefined;
      if (!staff) throw new ValidationError('Staff record not found.');
      const email = String(staff.email ?? '').trim().toLowerCase();

      if (userPoolId) {
        const cogUser = await resolveCognitoUsername(
          cognito,
          userPoolId,
          String(staff.authUserId ?? ''),
          email,
        );
        if (!cogUser) throw new ValidationError('Cognito user not found for this staff member.');
        if (cogUser.userStatus && cogUser.userStatus !== 'FORCE_CHANGE_PASSWORD') {
          throw new ValidationError(
            `Invitation cannot be resent (current status: ${cogUser.userStatus}).`,
          );
        }
        await cognito.send(
          new AdminCreateUserCommand({
            UserPoolId: userPoolId,
            Username: email,
            MessageAction: 'RESEND',
            DesiredDeliveryMediums: ['EMAIL'],
          }),
        );
      }
      await doc.send(
        new PutCommand({
          TableName: tbl('TABLE_AUDIT_LOG'),
          Item: buildAuditEntry({
            id: randomUUID(),
            caller,
            action: 'InvitationResent',
            resourceType: 'Staff',
            resourceId: staffId,
            outcome: 'Allowed',
            summary: `Resent invitation email for ${staff.clinicId} (${maskEmail(email)})`,
            timestamp: now,
          }),
        }),
      );
      return { staffId, clinicId: staff.clinicId, resentAt: now };
    }

    case 'publishClinicPresets': {
      requirePlatformAdmin(caller, 'publish clinic CSV presets');
      const clinicId = String(args.clinicId ?? '').trim();
      const presetType = String(args.presetType ?? '').trim();
      const csvText = String(args.csvText ?? '');
      if (!clinicId || !['Diagnosis', 'Procedures', 'Medicines'].includes(presetType)) {
        throw new ValidationError('Valid clinicId and presetType (Diagnosis, Procedures, Medicines) required.');
      }
      const cRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_CLINIC'), Key: { id: clinicId } }),
      );
      if (!cRes.Item) throw new ValidationError(`Clinic ${clinicId} not found.`);

      let importedCount = 0;
      if (presetType === 'Diagnosis' || presetType === 'Procedures') {
        const rows = parseCodeNamePresetsCsv(csvText, presetType);
        const serialized = JSON.stringify(rows);
        if (serialized.length > 250000) {
          throw new ValidationError(`${presetType} CSV exceeds 250 KB clinic storage limit.`);
        }
        importedCount = rows.length;
        const fieldName =
          presetType === 'Diagnosis' ? 'diagnosisPresetsJson' : 'procedurePresetsJson';
        await doc.send(
          new UpdateCommand({
            TableName: tbl('TABLE_CLINIC'),
            Key: { id: clinicId },
            UpdateExpression: `SET ${fieldName} = :v, updatedAt = :u`,
            ExpressionAttributeValues: { ':v': serialized, ':u': now },
          }),
        );
      } else {
        const meds = parseMedicinesPresetsCsv(csvText);
        importedCount = meds.length;
        const existingRes = await doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_MEDICINE'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': clinicId },
          }),
        );
        const byKey = new Map<string, string>();
        for (const m of existingRes.Items ?? []) {
          const k = `${String(m.brandName ?? '').toLowerCase()}::${String(m.form ?? '').toLowerCase()}::${String(m.strength ?? '').toLowerCase()}`;
          byKey.set(k, String(m.id));
        }
        for (const m of meds) {
          const k = `${m.brandName.toLowerCase()}::${m.form.toLowerCase()}::${m.strength.toLowerCase()}`;
          const id = byKey.get(k) ?? randomUUID();
          await doc.send(
            new PutCommand({
              TableName: tbl('TABLE_MEDICINE'),
              Item: { id, clinicId, ...m, isActive: true, updatedAt: now, createdAt: now },
            }),
          );
        }
      }

      await doc.send(
        new PutCommand({
          TableName: tbl('TABLE_AUDIT_LOG'),
          Item: buildAuditEntry({
            id: randomUUID(),
            caller,
            action: 'ConfigPublished',
            resourceType: 'ClinicPreset',
            resourceId: clinicId,
            outcome: 'Allowed',
            summary: `Published ${importedCount} ${presetType} preset(s) to ${clinicId}`,
            timestamp: now,
          }),
        }),
      );
      return { clinicId, presetType, importedCount, updatedAt: now };
    }

    case 'setClinicAccessStatus': {
      requirePlatformAdmin(caller, 'manage clinic access and billing');
      const p = parseJson(args.payloadJson);
      const clinicId = String(p.clinicId ?? '').trim();
      const action = String(p.action ?? 'billing').trim();
      const reason = String(p.reason ?? '').trim();
      const billingStatus = String(
        p.billingStatus ?? (action === 'suspend' ? 'Suspended' : 'Paid'),
      ).trim();
      if (!clinicId || !['Paid', 'Trial', 'Overdue', 'Suspended'].includes(billingStatus)) {
        throw new ValidationError('Valid clinicId and billingStatus required.');
      }
      if (!['suspend', 'reactivate', 'billing'].includes(action)) {
        throw new ValidationError('Invalid access action.');
      }
      const cRes = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_CLINIC'), Key: { id: clinicId } }),
      );
      if (!cRes.Item) throw new ValidationError(`Clinic ${clinicId} not found.`);

      const suspend = action === 'suspend' || billingStatus === 'Suspended';
      const nextActive = action === 'reactivate' ? true : suspend ? false : cRes.Item.isActive !== false;
      const nextBilling =
        action === 'reactivate' && billingStatus === 'Suspended' ? 'Paid' : billingStatus;

      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_CLINIC'),
          Key: { id: clinicId },
          UpdateExpression: 'SET isActive = :a, billingStatus = :b, suspensionReason = :r, updatedAt = :u',
          ExpressionAttributeValues: {
            ':a': nextActive,
            ':b': nextBilling,
            ':r': reason || null,
            ':u': now,
          },
        }),
      );

      if (userPoolId && (suspend || action === 'reactivate')) {
        const staffRes = await doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_STAFF'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': clinicId },
          }),
        );
        for (const st of staffRes.Items ?? []) {
          const u = await resolveCognitoUsername(
            cognito,
            userPoolId,
            String(st.authUserId ?? ''),
            String(st.email ?? ''),
          );
          if (!u) continue;
          if (suspend) {
            await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: userPoolId, Username: u.username }));
            await cognito.send(new AdminDisableUserCommand({ UserPoolId: userPoolId, Username: u.username }));
          } else if (st.isActive !== false) {
            await cognito.send(new AdminEnableUserCommand({ UserPoolId: userPoolId, Username: u.username }));
          }
        }
      }

      const auditAction = suspend
        ? 'ClinicSuspended'
        : action === 'reactivate'
          ? 'ClinicReactivated'
          : 'BillingStatusUpdated';
      await doc.send(
        new PutCommand({
          TableName: tbl('TABLE_AUDIT_LOG'),
          Item: buildAuditEntry({
            id: randomUUID(),
            caller,
            action: auditAction,
            resourceType: 'ClinicAccess',
            resourceId: clinicId,
            outcome: 'Allowed',
            summary: `${clinicId} status=${nextBilling}, active=${nextActive}${reason ? `, ref=${reason.slice(0, 60)}` : ''}`,
            timestamp: now,
          }),
        }),
      );
      return { clinicId, isActive: nextActive, billingStatus: nextBilling, updatedAt: now };
    }

    case 'recoverDoctorLoginEmail': {
      requirePlatformAdmin(caller, 'recover doctor login email');
      const p = parseJson(args.payloadJson);
      const clinicId = String(p.clinicId ?? '').trim();
      const newEmail = String(p.newEmail ?? '').trim().toLowerCase();
      const reason = String(p.reason ?? '').trim();
      if (!clinicId || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(newEmail)) {
        throw new ValidationError('Valid clinicId and newEmail are required.');
      }
      if (reason.length < 5) {
        throw new ValidationError('Recorded reason (>= 5 chars) is required for email recovery.');
      }
      if (/\b\d{12}\b/.test(reason)) {
        throw new ValidationError('Never enter Aadhaar numbers into audit reason fields.');
      }

      const staffRes = await doc.send(new ScanCommand({ TableName: tbl('TABLE_STAFF') }));
      const allStaff = (staffRes.Items ?? []) as Array<Record<string, unknown>>;
      const doctor = allStaff.find(
        (s) => String(s.clinicId ?? '') === clinicId && s.role === 'Doctor' && s.isActive !== false,
      );
      if (!doctor) throw new ValidationError(`Active Doctor not found for ${clinicId}.`);
      const oldEmail = String(doctor.email ?? '').trim().toLowerCase();
      if (oldEmail === newEmail) {
        throw new ValidationError('New email matches current login email.');
      }
      if (allStaff.some((s) => String(s.email ?? '').trim().toLowerCase() === newEmail)) {
        throw new ValidationError('Another staff account already uses this email.');
      }

      if (userPoolId) {
        const cogUser = await resolveCognitoUsername(
          cognito,
          userPoolId,
          String(doctor.authUserId ?? ''),
          oldEmail,
        );
        if (cogUser) {
          await cognito.send(
            new AdminUpdateUserAttributesCommand({
              UserPoolId: userPoolId,
              Username: cogUser.username,
              UserAttributes: [
                { Name: 'email', Value: newEmail },
                { Name: 'email_verified', Value: 'true' },
              ],
            }),
          );
          await cognito.send(
            new AdminUserGlobalSignOutCommand({
              UserPoolId: userPoolId,
              Username: cogUser.username,
            }),
          );
        }
      }

      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_STAFF'),
          Key: { id: doctor.id },
          UpdateExpression: 'SET email = :e, updatedAt = :u',
          ExpressionAttributeValues: { ':e': newEmail, ':u': now },
        }),
      );
      await doc.send(
        new PutCommand({
          TableName: tbl('TABLE_AUDIT_LOG'),
          Item: buildAuditEntry({
            id: randomUUID(),
            caller,
            action: 'DoctorEmailChanged',
            resourceType: 'Staff',
            resourceId: String(doctor.id),
            outcome: 'Allowed',
            summary: `Changed ${clinicId} doctor email ${maskEmail(oldEmail)} -> ${maskEmail(newEmail)} (${reason.slice(0, 80)})`,
            timestamp: now,
          }),
        }),
      );
      return { staffId: doctor.id, clinicId, newEmail, updatedAt: now };
    }

    case 'getClinicPresets': {
      requireRole(caller, ['Doctor', 'Receptionist', 'Pharmacist'], 'read clinic presets');
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_CLINIC'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      const clinic = (res.Items ?? [])[0] as Record<string, unknown> | undefined;
      const parseArr = (raw: unknown) => {
        if (typeof raw === 'string' && raw.trim()) return JSON.parse(raw);
        return Array.isArray(raw) ? raw : [];
      };
      return {
        diagnosisPresets: parseArr(clinic?.diagnosisPresetsJson),
        procedurePresets: parseArr(clinic?.procedurePresetsJson),
      };
    }

    case 'getDoctorOnboardingState': {
      requireRole(caller, ['Doctor'], 'read onboarding state');
      const [cRes, sRes] = await Promise.all([
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_CLINIC'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': caller.clinicId },
          }),
        ),
        doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_STAFF'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': caller.clinicId },
          }),
        ),
      ]);
      const clinic = (cRes.Items ?? [])[0] as Record<string, unknown> | undefined;
      const staff = (sRes.Items ?? []).find(
        (s) => s.id === caller.staffId || s.authUserId === caller.userId || s.role === 'Doctor',
      ) as Record<string, unknown> | undefined;
      return {
        clinicId: caller.clinicId,
        clinicName: String(clinic?.name ?? caller.clinicId),
        module: String(clinic?.module ?? 'Allopathy'),
        queueOwnershipMode: String(clinic?.queueOwnershipMode ?? 'ReceptionLed'),
        inventoryEnabled: clinic?.inventoryEnabled !== false,
        doctorName: String(staff?.name ?? 'Doctor'),
        // Why: Only newly onboarded doctors initialized with hasSeenWelcome=false trigger first-login flow.
        hasSeenWelcome: staff?.hasSeenWelcome !== false,
        dashboardLayout: String(staff?.dashboardLayout ?? 'practice_overview'),
        dashboardPeriod: String(staff?.dashboardPeriod ?? 'Weekly'),
      };
    }

    case 'completeDoctorWelcomeFlow': {
      requireRole(caller, ['Doctor'], 'complete welcome and dashboard layout setup');
      const layout = String(args.dashboardLayout ?? 'practice_overview').trim();
      if (!DASHBOARD_LAYOUTS.has(layout)) {
        throw new ValidationError('Invalid dashboard layout.');
      }
      const sRes = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_STAFF'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': caller.clinicId },
        }),
      );
      const staff = (sRes.Items ?? []).find(
        (s) => s.id === caller.staffId || s.authUserId === caller.userId || s.role === 'Doctor',
      );
      if (!staff) throw new ValidationError('Doctor Staff profile not found.');
      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_STAFF'),
          Key: { id: staff.id },
          UpdateExpression: 'SET hasSeenWelcome = :t, dashboardLayout = :l, updatedAt = :u',
          ExpressionAttributeValues: { ':t': true, ':l': layout, ':u': now },
        }),
      );
      return { hasSeenWelcome: true, dashboardLayout: layout, updatedAt: now };
    }

    case 'setClinicQueueMode': {
      requireRole(caller, ['Doctor', 'PlatformAdmin'], 'change clinic queue ownership mode');
      const mode = String(args.queueOwnershipMode ?? '').trim();
      if (mode !== 'ReceptionLed' && mode !== 'DoctorLed') {
        throw new ValidationError('queueOwnershipMode must be ReceptionLed or DoctorLed.');
      }
      const requestedClinicId =
        typeof args.clinicId === 'string' && args.clinicId.trim()
          ? args.clinicId.trim()
          : '';
      const targetClinicId =
        caller.role === 'PlatformAdmin' ? requestedClinicId : caller.clinicId;
      if (!targetClinicId) {
        throw new ValidationError('PlatformAdmin must specify clinicId to update queue mode.');
      }
      if (
        caller.role === 'Doctor' &&
        requestedClinicId &&
        requestedClinicId !== caller.clinicId
      ) {
        throw new ForbiddenError('Doctor cannot change queue mode for another clinic.');
      }
      const res = await doc.send(
        new ScanCommand({
          TableName: tbl('TABLE_CLINIC'),
          FilterExpression: 'clinicId = :c',
          ExpressionAttributeValues: { ':c': targetClinicId },
        }),
      );
      const clinic = (res.Items ?? [])[0];
      if (!clinic) throw new ValidationError('Clinic record not found.');
      await doc.send(
        new UpdateCommand({
          TableName: tbl('TABLE_CLINIC'),
          Key: { id: clinic.id },
          UpdateExpression: 'SET queueOwnershipMode = :m, updatedAt = :u',
          ExpressionAttributeValues: { ':m': mode, ':u': now },
        }),
      );
      await doc.send(
        new PutCommand({
          TableName: tbl('TABLE_AUDIT_LOG'),
          Item: buildAuditEntry({
            id: randomUUID(),
            caller,
            action: 'QueueModeUpdated',
            resourceType: 'Clinic',
            resourceId: targetClinicId,
            outcome: 'Allowed',
            summary: `${caller.role} switched ${targetClinicId} queue mode -> ${mode} (queue preserved)`,
            timestamp: now,
          }),
        }),
      );
      return { clinicId: targetClinicId, queueOwnershipMode: mode, updatedAt: now };
    }

    default:
      throw new ValidationError(`Unsupported onboarding op: ${String(field)}`);
  }
}
