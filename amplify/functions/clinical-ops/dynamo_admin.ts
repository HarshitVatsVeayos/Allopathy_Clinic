// File: amplify/functions/clinical-ops/dynamo_admin.ts
// Purpose: Server-enforced PlatformAdmin & Clinic-Admin handlers with strict clinicId isolation.

import { randomUUID } from 'node:crypto';
import {
  AdminAddUserToGroupCommand,
  AdminCreateUserCommand,
  AdminDeleteUserCommand,
  AdminDisableUserCommand,
  AdminEnableUserCommand,
  AdminRemoveUserFromGroupCommand,
  AdminSetUserPasswordCommand,
  AdminUserGlobalSignOutCommand,
  CognitoIdentityProviderClient,
} from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
} from '@aws-sdk/lib-dynamodb';

import {
  requireAdminClinicScope,
  requireRole,
} from './authz.ts';
import type { CareDocClient } from './dynamo_chronic.ts';
import { requireInventoryAddonEnabled } from './dynamo_settings.ts';
import { type CallerContext, ForbiddenError, ValidationError } from './types.ts';

const defaultDoc: CareDocClient = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const cognito = new CognitoIdentityProviderClient({});
const CLINIC_ROLES = new Set(['Doctor', 'Receptionist', 'Pharmacist']);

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

/**
 * Handles VEAYOS PlatformAdmin and clinic Doctor admin operations with zero cross-clinic exposure.
 * Why: PlatformAdmin manages all clinics/staff; clinic Doctor manages only own clinicId.
 */
export async function handleAdminOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
  doc: CareDocClient = defaultDoc,
): Promise<unknown> {
  requireRole(caller, ['PlatformAdmin', 'Doctor'], `execute ${String(field)}`);
  const now = new Date().toISOString();

  switch (field) {
    case 'listAllClinics': {
      if (caller.role === 'Doctor') {
        // Why: A clinic Doctor managing own clinic must never enumerate or read other clinics.
        const ownRes = await doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_CLINIC'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': caller.clinicId },
          }),
        );
        return ownRes.Items ?? [];
      }
      const res = await doc.send(new ScanCommand({ TableName: tbl('TABLE_CLINIC') }));
      return res.Items ?? [];
    }

    case 'createOrUpdateClinic': {
      const p = parseJson(args.payloadJson);
      const clinicId =
        caller.role === 'Doctor'
          ? String(p.clinicId ?? caller.clinicId).trim()
          : String(p.clinicId ?? '').trim();
      const name = String(p.name ?? '').trim();
      if (!clinicId || !name) throw new ValidationError('clinicId and name are required.');
      // Why: Clinic Doctor can only update own clinic; PlatformAdmin can onboard any clinic.
      requireAdminClinicScope(caller, clinicId);
      if (clinicId === 'VEAYOS') {
        throw new ValidationError('VEAYOS is reserved for platform identity.');
      }

      const fee = Number(p.defaultConsultFeePaise ?? 50000);
      if (!Number.isInteger(fee) || fee < 0) {
        throw new ValidationError('defaultConsultFeePaise must be a non-negative integer.');
      }
      const gstRatePct = Number(p.gstRatePct ?? 0);
      if (!Number.isInteger(gstRatePct) || gstRatePct < 0 || gstRatePct > 100) {
        throw new ValidationError('gstRatePct must be an integer between 0 and 100.');
      }

      const existingClinic = await doc.send(
        new GetCommand({ TableName: tbl('TABLE_CLINIC'), Key: { id: clinicId } }),
      );
      if (caller.role === 'Doctor' && !existingClinic.Item) {
        throw new ForbiddenError('Only PlatformAdmin can onboard new clinics.');
      }

      const prevClinic = (existingClinic.Item ?? {}) as Record<string, unknown>;
      const cleanClinic = { ...p };
      delete cleanClinic.branchName;
      const item = {
        ...prevClinic,
        ...cleanClinic,
        id: clinicId,
        clinicId,
        name,
        opdTimings:
          typeof p.opdTimings === 'string' && p.opdTimings.trim()
            ? p.opdTimings.trim()
            : prevClinic.opdTimings ?? null,
        inventoryEnabled:
          typeof p.inventoryEnabled === 'boolean' &&
          caller.role === 'PlatformAdmin'
            ? p.inventoryEnabled
            : prevClinic.inventoryEnabled ?? false,
        gstRatePct,
        defaultConsultFeePaise: fee,
        isActive: p.isActive ?? prevClinic.isActive ?? true,
        updatedAt: now,
        createdAt: prevClinic.createdAt ?? p.createdAt ?? now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_CLINIC'), Item: item }));
      return item;
    }

    case 'listClinicStaff': {
      const requestedClinic =
        typeof args.clinicId === 'string' && args.clinicId.trim() ? args.clinicId.trim() : null;
      if (caller.role === 'Doctor') {
        if (requestedClinic && requestedClinic !== caller.clinicId) {
          throw new ForbiddenError('Cross-clinic access is forbidden.');
        }
        const res = await doc.send(
          new ScanCommand({
            TableName: tbl('TABLE_STAFF'),
            FilterExpression: 'clinicId = :c',
            ExpressionAttributeValues: { ':c': caller.clinicId },
          }),
        );
        return (res.Items ?? []).filter(
          (s) =>
            s.role !== 'PlatformAdmin' &&
            s.role !== 'Admin' &&
            s.role !== 'Nurse',
        );
      }
      const res = await doc.send(
        new ScanCommand(
          requestedClinic
            ? {
                TableName: tbl('TABLE_STAFF'),
                FilterExpression: 'clinicId = :c',
                ExpressionAttributeValues: { ':c': requestedClinic },
              }
            : { TableName: tbl('TABLE_STAFF') },
        ),
      );
      return (res.Items ?? []).filter(
        (s) => s.role !== 'Admin' && s.role !== 'Nurse',
      );
    }

    case 'createClinicStaff': {
      const p = parseJson(args.payloadJson);
      const targetClinic =
        caller.role === 'Doctor'
          ? String(p.clinicId ?? caller.clinicId).trim()
          : String(p.clinicId ?? '').trim();
      requireAdminClinicScope(caller, targetClinic);

      const name = String(p.name ?? '').trim();
      const email = String(p.email ?? '').trim().toLowerCase();
      const role = String(p.role ?? '').trim();
      const regNumber = typeof p.regNumber === 'string' ? p.regNumber.trim() : '';
      if (!targetClinic || !name || !email || !role) {
        throw new ValidationError('clinicId, name, email, and role are required.');
      }
      if (role === 'PlatformAdmin') {
        // Why: Clinic Doctors can never elevate or provision platform-wide VEAYOS accounts.
        if (caller.role !== 'PlatformAdmin') {
          throw new ForbiddenError('Only PlatformAdmin can create PlatformAdmin accounts.');
        }
        if (targetClinic !== 'VEAYOS') {
          throw new ValidationError('PlatformAdmin must belong to clinicId "VEAYOS".');
        }
      } else {
        if (!CLINIC_ROLES.has(role)) throw new ValidationError('Invalid clinic role.');
        if (targetClinic === 'VEAYOS') {
          throw new ValidationError('Clinic staff cannot use reserved clinicId "VEAYOS".');
        }
      }
      if (role === 'Doctor' && !regNumber) {
        throw new ValidationError('Doctor registration number (regNumber) is required.');
      }
      if (role === 'Pharmacist') {
        await requireInventoryAddonEnabled(
          { ...caller, clinicId: targetClinic },
          doc,
        );
      }

      const staffId = randomUUID();
      const existingByEmail = await doc.send(new ScanCommand({ TableName: tbl('TABLE_STAFF') }));
      if ((existingByEmail.Items ?? []).some((s) => String(s.email ?? '').trim().toLowerCase() === email)) {
        throw new ValidationError('A staff account with this email already exists.');
      }

      let authUserId = String(p.authUserId ?? staffId);
      const userPoolId = process.env.USER_POOL_ID;
      const tempPassword = typeof p.tempPassword === 'string' ? p.tempPassword : '';
      const useInviteEmail = p.provisionCognito !== false && !tempPassword && p.suppressEmail !== true;
      let createdCognitoUsername: string | null = null;
      if (userPoolId && p.provisionCognito !== false) {
        // Why: UI staff creation omits tempPassword so Cognito sends its built-in invitation email directly
        // without exposing any temporary password to admins. Tests passing tempPassword stay silent.
        const created = await cognito.send(
          new AdminCreateUserCommand({
            UserPoolId: userPoolId,
            Username: email,
            ...(useInviteEmail
              ? { DesiredDeliveryMediums: ['EMAIL'] }
              : { MessageAction: 'SUPPRESS' }),
            UserAttributes: [
              { Name: 'email', Value: email },
              { Name: 'email_verified', Value: 'true' },
              { Name: 'custom:clinicId', Value: targetClinic },
              { Name: 'custom:staffId', Value: staffId },
            ],
          }),
        );
        createdCognitoUsername = created.User?.Username ?? email;
        authUserId = createdCognitoUsername;
        try {
          if (tempPassword) {
            await cognito.send(
              new AdminSetUserPasswordCommand({
                UserPoolId: userPoolId,
                Username: authUserId,
                Password: tempPassword,
                Permanent: true,
              }),
            );
          }
          await cognito.send(
            new AdminAddUserToGroupCommand({
              UserPoolId: userPoolId,
              Username: authUserId,
              GroupName: role,
            }),
          );
        } catch (err) {
          if (createdCognitoUsername) {
            try {
              await cognito.send(
                new AdminDeleteUserCommand({
                  UserPoolId: userPoolId,
                  Username: createdCognitoUsername,
                }),
              );
            } catch {
              // Best-effort compensating rollback
            }
          }
          throw err;
        }
      }

      const item = {
        id: staffId,
        clinicId: targetClinic,
        authUserId,
        name,
        email,
        phone: typeof p.phone === 'string' ? p.phone : undefined,
        role,
        qualification: typeof p.qualification === 'string' ? p.qualification.trim() : undefined,
        regNumber: regNumber || undefined,
        hasSeenWelcome: role === 'Doctor' && p.hasSeenWelcome === false ? false : true,
        dashboardLayout: role === 'Doctor' ? 'practice_overview' : undefined,
        dashboardPeriod: role === 'Doctor' ? 'Weekly' : undefined,
        isActive: p.isActive ?? true,
        createdAt: now,
        updatedAt: now,
      };
      try {
        await doc.send(new PutCommand({ TableName: tbl('TABLE_STAFF'), Item: item }));
      } catch (err) {
        if (userPoolId && createdCognitoUsername) {
          try {
            await cognito.send(
              new AdminDeleteUserCommand({
                UserPoolId: userPoolId,
                Username: createdCognitoUsername,
              }),
            );
          } catch {
            // Best-effort compensating rollback
          }
        }
        throw err;
      }
      return item;
    }

    case 'updateClinicStaff': {
      const staffId = String(args.staffId ?? '');
      const res = await doc.send(new GetCommand({ TableName: tbl('TABLE_STAFF'), Key: { id: staffId } }));
      const existing = res.Item;
      if (!existing) throw new ValidationError('Staff record not found.');
      requireAdminClinicScope(caller, String(existing.clinicId));
      if (existing.role === 'PlatformAdmin' && caller.role !== 'PlatformAdmin') {
        throw new ForbiddenError('Clinic Admin cannot modify PlatformAdmin accounts.');
      }

      const p = parseJson(args.payloadJson);
      const nextClinic = String(p.clinicId ?? existing.clinicId).trim();
      requireAdminClinicScope(caller, nextClinic);
      const nextRole = String(p.role ?? existing.role).trim();
      if (nextRole === 'PlatformAdmin' && caller.role !== 'PlatformAdmin') {
        throw new ForbiddenError('Clinic Doctor cannot assign PlatformAdmin role.');
      }
      if (nextRole !== 'PlatformAdmin' && !CLINIC_ROLES.has(nextRole)) {
        throw new ValidationError('Invalid clinic role.');
      }
      const nextReg = typeof p.regNumber === 'string' ? p.regNumber : existing.regNumber;
      const nextActive = typeof p.isActive === 'boolean' ? p.isActive : Boolean(existing.isActive);
      if (nextRole === 'Doctor' && !nextReg) {
        throw new ValidationError('Doctor registration number (regNumber) is required.');
      }

      const userPoolId = process.env.USER_POOL_ID;
      const username = String(existing.authUserId || existing.email || '');
      if (nextClinic !== existing.clinicId && userPoolId && username && p.syncCognito !== false) {
        // Why: custom:clinicId is marked mutable: false in Cognito and cannot be moved across clinics in place.
        throw new ValidationError('Clinic ID cannot be changed for an existing Cognito staff user.');
      }
      if (userPoolId && username && p.syncCognito !== false) {
        try {
          if (nextRole !== existing.role) {
            try {
              await cognito.send(
                new AdminRemoveUserFromGroupCommand({
                  UserPoolId: userPoolId,
                  Username: username,
                  GroupName: String(existing.role),
                }),
              );
            } catch {
              // Ignore if the user was not previously in the prior group.
            }
            await cognito.send(
              new AdminAddUserToGroupCommand({
                UserPoolId: userPoolId,
                Username: username,
                GroupName: nextRole,
              }),
            );
          }
          if (nextActive !== existing.isActive) {
            if (!nextActive) {
              await cognito.send(
                new AdminUserGlobalSignOutCommand({ UserPoolId: userPoolId, Username: username }),
              );
            }
            await cognito.send(
              nextActive
                ? new AdminEnableUserCommand({ UserPoolId: userPoolId, Username: username })
                : new AdminDisableUserCommand({ UserPoolId: userPoolId, Username: username }),
            );
          }
        } catch (err: unknown) {
          const errName = (err as { name?: string })?.name;
          // Why: Tests using provisionCognito: false store DB-only Staff rows without Cognito users.
          if (errName !== 'UserNotFoundException') throw err;
        }
      }

      const cleanPayload = { ...p };
      delete cleanPayload.syncCognito;
      delete cleanPayload.assignedBranchIds;
      delete cleanPayload.defaultBranchId;
      const updated = {
        ...existing,
        ...cleanPayload,
        id: staffId,
        clinicId: nextClinic,
        role: nextRole,
        regNumber: nextReg,
        isActive: nextActive,
        updatedAt: now,
      };
      delete (updated as Record<string, unknown>).assignedBranchIds;
      delete (updated as Record<string, unknown>).defaultBranchId;
      await doc.send(new PutCommand({ TableName: tbl('TABLE_STAFF'), Item: updated }));
      return updated;
    }

    case 'listClinicAuditLogs': {
      const requestedClinic =
        typeof args.clinicId === 'string' && args.clinicId.trim() ? args.clinicId.trim() : null;
      if (caller.role === 'Doctor') {
        if (requestedClinic && requestedClinic !== caller.clinicId) {
          throw new ForbiddenError('Cross-clinic access is forbidden.');
        }
      }
      const targetClinic = caller.role === 'Doctor' ? caller.clinicId : requestedClinic;
      const items: Array<Record<string, unknown>> = [];
      let exclusiveStartKey: Record<string, unknown> | undefined;
      do {
        const res = await doc.send(
          new ScanCommand(
            targetClinic
              ? {
                  TableName: tbl('TABLE_AUDIT_LOG'),
                  FilterExpression: 'clinicId = :c',
                  ExpressionAttributeValues: { ':c': targetClinic },
                  ExclusiveStartKey: exclusiveStartKey,
                }
              : {
                  TableName: tbl('TABLE_AUDIT_LOG'),
                  ExclusiveStartKey: exclusiveStartKey,
                },
          ),
        );
        items.push(...((res.Items ?? []) as Array<Record<string, unknown>>));
        exclusiveStartKey = (
          res as { LastEvaluatedKey?: Record<string, unknown> }
        ).LastEvaluatedKey;
      } while (exclusiveStartKey);
      items.sort((a, b) =>
        String(b.timestamp ?? '').localeCompare(String(a.timestamp ?? '')),
      );
      return items;
    }

    default:
      throw new ForbiddenError(`Unsupported admin operation: ${String(field)}`);
  }
}
