// File: amplify/functions/clinical-ops/dynamo_admin.ts
// Purpose: Server-enforced PlatformAdmin & Clinic-Admin handlers (clinic isolation + branch assignment).

import { randomUUID } from 'node:crypto';
import {
  AdminAddUserToGroupCommand,
  AdminCreateUserCommand,
  AdminDisableUserCommand,
  AdminEnableUserCommand,
  AdminRemoveUserFromGroupCommand,
  AdminSetUserPasswordCommand,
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
  defaultBranchIdForClinic,
  requireAdminClinicScope,
  requireRole,
} from './authz.ts';
import type { CareDocClient } from './dynamo_chronic.ts';
import { validateClinicBranchIds } from './dynamo_branches.ts';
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

function parseStringArray(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  return raw.map((x) => String(x ?? '').trim()).filter(Boolean);
}

/**
 * Handles VEAYOS PlatformAdmin and clinic Doctor admin operations with zero cross-clinic exposure.
 * Why: PlatformAdmin manages all clinics/branches/staff; clinic Doctor manages only own clinicId.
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

      const item = {
        ...p,
        id: clinicId,
        clinicId,
        name,
        branchName:
          typeof p.branchName === 'string' && p.branchName.trim() ? p.branchName.trim() : null,
        opdTimings:
          typeof p.opdTimings === 'string' && p.opdTimings.trim() ? p.opdTimings.trim() : null,
        gstRatePct,
        defaultConsultFeePaise: fee,
        isActive: p.isActive ?? true,
        updatedAt: now,
        createdAt: existingClinic.Item?.createdAt ?? p.createdAt ?? now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_CLINIC'), Item: item }));

      // Ensure clinic always has a default Branch record on onboarding when TABLE_BRANCH exists.
      const branchTable = process.env.TABLE_BRANCH;
      if (branchTable && !existingClinic.Item) {
        const defBranchId = defaultBranchIdForClinic(clinicId);
        await doc.send(
          new PutCommand({
            TableName: branchTable,
            Item: {
              id: defBranchId,
              clinicId,
              name: item.branchName ?? 'Main Branch',
              code: 'MAIN',
              address: typeof p.address === 'string' ? p.address : null,
              phone: typeof p.phone === 'string' ? p.phone : null,
              opdTimings: item.opdTimings,
              isDefault: true,
              isActive: true,
              createdAt: now,
              updatedAt: now,
            },
          }),
        );
      }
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

      const rawBranches = parseStringArray(p.assignedBranchIds);
      const assignedBranchIds =
        role === 'PlatformAdmin'
          ? []
          : await validateClinicBranchIds(
              doc,
              targetClinic,
              rawBranches.length > 0 ? rawBranches : [defaultBranchIdForClinic(targetClinic)],
            );
      const requestedDefault =
        typeof p.defaultBranchId === 'string' ? p.defaultBranchId.trim() : '';
      const defaultBranchId =
        role === 'PlatformAdmin'
          ? null
          : requestedDefault && assignedBranchIds.includes(requestedDefault)
            ? requestedDefault
            : assignedBranchIds[0];

      const staffId = randomUUID();
      let authUserId = String(p.authUserId ?? staffId);
      const userPoolId = process.env.USER_POOL_ID;
      const tempPassword = typeof p.tempPassword === 'string' ? p.tempPassword : '';
      if (userPoolId && p.provisionCognito !== false) {
        const created = await cognito.send(
          new AdminCreateUserCommand({
            UserPoolId: userPoolId,
            Username: email,
            MessageAction: 'SUPPRESS',
            UserAttributes: [
              { Name: 'email', Value: email },
              { Name: 'email_verified', Value: 'true' },
              { Name: 'custom:clinicId', Value: targetClinic },
              { Name: 'custom:staffId', Value: staffId },
            ],
          }),
        );
        authUserId = created.User?.Username ?? email;
        if (tempPassword) {
          await cognito.send(
            new AdminSetUserPasswordCommand({
              UserPoolId: userPoolId,
              Username: email,
              Password: tempPassword,
              Permanent: true,
            }),
          );
        }
        await cognito.send(
          new AdminAddUserToGroupCommand({
            UserPoolId: userPoolId,
            Username: email,
            GroupName: role,
          }),
        );
      }

      const item = {
        id: staffId,
        clinicId: targetClinic,
        authUserId,
        name,
        email,
        phone: typeof p.phone === 'string' ? p.phone : undefined,
        role,
        regNumber: regNumber || undefined,
        assignedBranchIds,
        defaultBranchId,
        isActive: p.isActive ?? true,
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_STAFF'), Item: item }));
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

      const hasBranchesInPayload = Array.isArray(p.assignedBranchIds);
      const existingBranches = parseStringArray(existing.assignedBranchIds);
      const assignedBranchIds =
        nextRole === 'PlatformAdmin'
          ? []
          : await validateClinicBranchIds(
              doc,
              nextClinic,
              hasBranchesInPayload
                ? parseStringArray(p.assignedBranchIds)
                : existingBranches.length > 0
                  ? existingBranches
                  : [defaultBranchIdForClinic(nextClinic)],
            );
      const reqDefault = typeof p.defaultBranchId === 'string' ? p.defaultBranchId.trim() : '';
      const defaultBranchId =
        nextRole === 'PlatformAdmin'
          ? null
          : reqDefault && assignedBranchIds.includes(reqDefault)
            ? reqDefault
            : assignedBranchIds[0];

      const userPoolId = process.env.USER_POOL_ID;
      const username = String(existing.email ?? '');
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
      const updated = {
        ...existing,
        ...cleanPayload,
        id: staffId,
        clinicId: nextClinic,
        role: nextRole,
        regNumber: nextReg,
        assignedBranchIds,
        defaultBranchId,
        isActive: nextActive,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_STAFF'), Item: updated }));
      return updated;
    }

    case 'listClinicAuditLogs': {
      const requestedClinic =
        typeof args.clinicId === 'string' && args.clinicId.trim() ? args.clinicId.trim() : null;
      const requestedBranch =
        typeof args.branchId === 'string' && args.branchId.trim() ? args.branchId.trim() : null;
      if (caller.role === 'Doctor') {
        if (requestedClinic && requestedClinic !== caller.clinicId) {
          throw new ForbiddenError('Cross-clinic access is forbidden.');
        }
      }
      const targetClinic = caller.role === 'Doctor' ? caller.clinicId : requestedClinic;
      const res = await doc.send(
        new ScanCommand(
          targetClinic
            ? {
                TableName: tbl('TABLE_AUDIT_LOG'),
                FilterExpression: 'clinicId = :c',
                ExpressionAttributeValues: { ':c': targetClinic },
              }
            : { TableName: tbl('TABLE_AUDIT_LOG') },
        ),
      );
      const rows = (res.Items ?? []) as Array<Record<string, unknown>>;
      return requestedBranch
        ? rows.filter((r) => r.branchId === requestedBranch)
        : rows;
    }

    default:
      throw new ForbiddenError(`Unsupported admin operation: ${String(field)}`);
  }
}
