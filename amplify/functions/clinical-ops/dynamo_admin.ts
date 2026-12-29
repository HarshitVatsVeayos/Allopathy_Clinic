// File: amplify/functions/clinical-ops/dynamo_admin.ts
// Purpose: Server-enforced VEAYOS Employee Admin operations for Clinics, Doctors/Staff, Cognito, and AuditLog.

import { randomUUID } from 'node:crypto';
import {
  AdminAddUserToGroupCommand,
  AdminCreateUserCommand,
  AdminDisableUserCommand,
  AdminEnableUserCommand,
  AdminRemoveUserFromGroupCommand,
  AdminSetUserPasswordCommand,
  AdminUpdateUserAttributesCommand,
  CognitoIdentityProviderClient,
} from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import {
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  ScanCommand,
} from '@aws-sdk/lib-dynamodb';

import { requireRole } from './authz.ts';
import { type CallerContext, ForbiddenError, ValidationError } from './types.ts';

const doc = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const cognito = new CognitoIdentityProviderClient({});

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
 * Handles VEAYOS Employee Admin operations across clinics (no clinical data access).
 * Why: VEAYOS Admins onboard clinics and register/edit Doctors & Staff across clinics,
 * while remaining blocked from clinical patient data.
 */
export async function handleAdminOperation(
  caller: CallerContext,
  field: string | undefined,
  args: Record<string, unknown>,
): Promise<unknown> {
  const now = new Date().toISOString();
  switch (field) {
    case 'listAllClinics': {
      requireRole(caller, ['Admin'], 'list all clinics');
      const res = await doc.send(new ScanCommand({ TableName: tbl('TABLE_CLINIC') }));
      return res.Items ?? [];
    }
    case 'createOrUpdateClinic': {
      requireRole(caller, ['Admin'], 'manage clinics');
      const p = parseJson(args.payloadJson);
      const clinicId = String(p.clinicId ?? '').trim();
      const name = String(p.name ?? '').trim();
      if (!clinicId || !name) throw new ValidationError('clinicId and name are required.');
      const fee = Number(p.defaultConsultFeePaise ?? 50000);
      if (!Number.isInteger(fee) || fee < 0) {
        throw new ValidationError('defaultConsultFeePaise must be a non-negative integer.');
      }
      const gstRatePct = Number(p.gstRatePct ?? 0);
      if (!Number.isInteger(gstRatePct) || gstRatePct < 0 || gstRatePct > 100) {
        throw new ValidationError('gstRatePct must be an integer between 0 and 100.');
      }
      const item = {
        ...p,
        id: clinicId,
        clinicId,
        name,
        branchName: typeof p.branchName === 'string' && p.branchName.trim() ? p.branchName.trim() : null,
        opdTimings: typeof p.opdTimings === 'string' && p.opdTimings.trim() ? p.opdTimings.trim() : null,
        gstRatePct,
        defaultConsultFeePaise: fee,
        isActive: p.isActive ?? true,
        updatedAt: now,
        createdAt: p.createdAt ?? now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_CLINIC'), Item: item }));
      return item;
    }
    case 'listClinicStaff': {
      requireRole(caller, ['Admin'], 'list staff');
      const filterClinic = typeof args.clinicId === 'string' && args.clinicId ? args.clinicId : null;
      const res = await doc.send(
        new ScanCommand(
          filterClinic
            ? {
                TableName: tbl('TABLE_STAFF'),
                FilterExpression: 'clinicId = :c',
                ExpressionAttributeValues: { ':c': filterClinic },
              }
            : { TableName: tbl('TABLE_STAFF') },
        ),
      );
      return res.Items ?? [];
    }
    case 'createClinicStaff': {
      requireRole(caller, ['Admin'], 'register doctor or staff');
      const p = parseJson(args.payloadJson);
      const targetClinic = String(p.clinicId ?? '').trim();
      const name = String(p.name ?? '').trim();
      const email = String(p.email ?? '').trim().toLowerCase();
      const role = String(p.role ?? '').trim();
      const regNumber = typeof p.regNumber === 'string' ? p.regNumber.trim() : '';
      if (!targetClinic || !name || !email || !role) {
        throw new ValidationError('clinicId, name, email, and role are required.');
      }
      if (role === 'Doctor' && !regNumber) {
        throw new ValidationError('Doctor registration number (regNumber) is required.');
      }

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
        isActive: p.isActive ?? true,
        createdAt: now,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_STAFF'), Item: item }));
      return item;
    }
    case 'updateClinicStaff': {
      requireRole(caller, ['Admin'], 'update doctor or staff');
      const staffId = String(args.staffId ?? '');
      const res = await doc.send(new GetCommand({ TableName: tbl('TABLE_STAFF'), Key: { id: staffId } }));
      const existing = res.Item;
      if (!existing) throw new ValidationError('Staff record not found.');

      const p = parseJson(args.payloadJson);
      const nextClinic = String(p.clinicId ?? existing.clinicId);
      const nextRole = String(p.role ?? existing.role);
      const nextReg = typeof p.regNumber === 'string' ? p.regNumber : existing.regNumber;
      const nextActive = typeof p.isActive === 'boolean' ? p.isActive : Boolean(existing.isActive);
      if (nextRole === 'Doctor' && !nextReg) {
        throw new ValidationError('Doctor registration number (regNumber) is required.');
      }

      const userPoolId = process.env.USER_POOL_ID;
      const username = String(existing.email ?? '');
      if (userPoolId && username && p.syncCognito !== false) {
        await cognito.send(
          new AdminUpdateUserAttributesCommand({
            UserPoolId: userPoolId,
            Username: username,
            UserAttributes: [{ Name: 'custom:clinicId', Value: nextClinic }],
          }),
        );
        if (nextRole !== existing.role) {
          await cognito.send(
            new AdminRemoveUserFromGroupCommand({
              UserPoolId: userPoolId,
              Username: username,
              GroupName: String(existing.role),
            }),
          );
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
      }

      const updated = {
        ...existing,
        ...p,
        id: staffId,
        clinicId: nextClinic,
        role: nextRole,
        regNumber: nextReg,
        isActive: nextActive,
        updatedAt: now,
      };
      await doc.send(new PutCommand({ TableName: tbl('TABLE_STAFF'), Item: updated }));
      return updated;
    }
    case 'listClinicAuditLogs': {
      requireRole(caller, ['Admin'], 'read audit log');
      const filterClinic = typeof args.clinicId === 'string' && args.clinicId ? args.clinicId : null;
      const res = await doc.send(
        new ScanCommand(
          filterClinic
            ? {
                TableName: tbl('TABLE_AUDIT_LOG'),
                FilterExpression: 'clinicId = :c',
                ExpressionAttributeValues: { ':c': filterClinic },
              }
            : { TableName: tbl('TABLE_AUDIT_LOG') },
        ),
      );
      return res.Items ?? [];
    }
    default:
      throw new ForbiddenError(`Unsupported admin operation: ${String(field)}`);
  }
}
