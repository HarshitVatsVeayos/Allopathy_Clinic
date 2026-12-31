// File: amplify/functions/clinical-ops/handler.ts
// Purpose: AWS AppSync Lambda resolver resolving verified Cognito role, clinicId, and Staff branch assignments.

import {
  AdminGetUserCommand,
  CognitoIdentityProviderClient,
} from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, ScanCommand } from '@aws-sdk/lib-dynamodb';

import { defaultBranchIdForClinic } from './authz.ts';
import { handleDynamoMutation } from './dynamo_handler.ts';
import { ClinicalOpsService } from './service.ts';
import { InMemoryClinicalStore } from './store.ts';
import {
  type CallerContext,
  ForbiddenError,
  type Role,
  type StaffRecord,
} from './types.ts';

interface AppSyncIdentity {
  sub?: string;
  username?: string;
  groups?: string[];
  claims?: Record<string, unknown>;
}

interface AppSyncEvent {
  fieldName?: string;
  info?: { fieldName?: string };
  identity?: AppSyncIdentity;
  arguments?: Record<string, unknown>;
}

const VALID_ROLES: readonly Role[] = [
  'PlatformAdmin',
  'Doctor',
  'Receptionist',
  'Pharmacist',
];

const service = new ClinicalOpsService(new InMemoryClinicalStore());
const cognito = new CognitoIdentityProviderClient({});
const doc = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const cognitoClinicCache = new Map<string, { clinicId: string; staffId?: string }>();

/** Synchronous extraction used when IdToken claims are present (e.g. unit/direct tests). */
export function extractCallerFromIdentity(
  identity?: AppSyncIdentity,
): CallerContext | null {
  if (!identity?.sub) return null;
  const clinicId = identity.claims?.['custom:clinicId'];
  if (typeof clinicId !== 'string' || !clinicId) return null;
  const group = identity.groups?.find((g): g is Role =>
    VALID_ROLES.includes(g as Role),
  );
  if (!group) return null;
  // Why: Only PlatformAdmin belongs to the global VEAYOS tenant; clinic staff must stay scoped to a clinic.
  if (group === 'PlatformAdmin' && clinicId !== 'VEAYOS') return null;
  if (group !== 'PlatformAdmin' && clinicId === 'VEAYOS') return null;
  const rawBranches = identity.claims?.['custom:assignedBranchIds'];
  const assignedBranchIds = Array.isArray(rawBranches)
    ? rawBranches.map((b) => String(b))
    : group === 'PlatformAdmin'
      ? []
      : [defaultBranchIdForClinic(clinicId)];
  return {
    userId: identity.sub,
    clinicId,
    role: group,
    assignedBranchIds,
    defaultBranchId: assignedBranchIds[0],
  };
}

async function resolveStaffBranches(
  clinicId: string,
  role: Role,
  sub: string,
  staffIdAttr?: string,
  username?: string,
): Promise<{ staffId?: string; assignedBranchIds: string[]; defaultBranchId?: string }> {
  if (role === 'PlatformAdmin') {
    return { staffId: staffIdAttr, assignedBranchIds: [] };
  }
  const staffTable = process.env.TABLE_STAFF;
  if (!staffTable) {
    const def = defaultBranchIdForClinic(clinicId);
    return { staffId: staffIdAttr, assignedBranchIds: [def], defaultBranchId: def };
  }

  let staff: StaffRecord | undefined;
  if (staffIdAttr) {
    const getRes = await doc.send(
      new GetCommand({ TableName: staffTable, Key: { id: staffIdAttr } }),
    );
    const candidate = getRes.Item as StaffRecord | undefined;
    if (candidate && candidate.clinicId === clinicId) staff = candidate;
  }
  if (!staff) {
    const scanRes = await doc.send(
      new ScanCommand({
        TableName: staffTable,
        FilterExpression: 'clinicId = :c',
        ExpressionAttributeValues: { ':c': clinicId },
      }),
    );
    const rows = (scanRes.Items ?? []) as unknown as StaffRecord[];
    staff = rows.find(
      (r) => r.authUserId === sub || (username && r.authUserId === username),
    );
  }

  if (staff) {
    if (staff.isActive === false) {
      throw new ForbiddenError('Staff account is disabled.');
    }
    const rawList = Array.isArray(staff.assignedBranchIds)
      ? staff.assignedBranchIds.map((b) => String(b).trim()).filter(Boolean)
      : [];
    // Why: Explicitly honor Staff.assignedBranchIds once present; fallback only if Staff record predates migration.
    const branchList = Array.isArray(staff.assignedBranchIds)
      ? rawList
      : [defaultBranchIdForClinic(clinicId)];
    const defBranch =
      staff.defaultBranchId && branchList.includes(staff.defaultBranchId)
        ? staff.defaultBranchId
        : branchList[0];
    return {
      staffId: staff.id,
      assignedBranchIds: branchList,
      defaultBranchId: defBranch,
    };
  }

  const def = defaultBranchIdForClinic(clinicId);
  return { staffId: staffIdAttr, assignedBranchIds: [def], defaultBranchId: def };
}

/**
 * Resolves verified [CallerContext] from AppSync identity + Cognito + DynamoDB Staff.
 * Why: AccessTokens omit custom attributes and Staff.assignedBranchIds can change immediately,
 * so the server resolves both clinicId and branch assignments authoritatively on every call.
 */
async function resolveCaller(
  identity?: AppSyncIdentity,
): Promise<CallerContext | null> {
  if (!identity?.sub) return null;
  const group = identity.groups?.find((g): g is Role =>
    VALID_ROLES.includes(g as Role),
  );
  if (!group) return null;

  let clinicId =
    typeof identity.claims?.['custom:clinicId'] === 'string'
      ? identity.claims['custom:clinicId']
      : '';
  let staffIdAttr =
    typeof identity.claims?.['custom:staffId'] === 'string'
      ? identity.claims['custom:staffId']
      : undefined;

  if (!clinicId) {
    const cached = cognitoClinicCache.get(identity.sub);
    if (cached) {
      clinicId = cached.clinicId;
      staffIdAttr = cached.staffId;
    } else if (process.env.USER_POOL_ID) {
      const user = await cognito.send(
        new AdminGetUserCommand({
          UserPoolId: process.env.USER_POOL_ID,
          Username: identity.username ?? identity.sub,
        }),
      );
      clinicId =
        user.UserAttributes?.find((a) => a.Name === 'custom:clinicId')?.Value ?? '';
      staffIdAttr =
        user.UserAttributes?.find((a) => a.Name === 'custom:staffId')?.Value ??
        undefined;
      if (clinicId) cognitoClinicCache.set(identity.sub, { clinicId, staffId: staffIdAttr });
    }
  }

  if (!clinicId) return null;
  // Why: Never elevate clinic staff to VEAYOS platform identity or let PlatformAdmin run inside a clinic.
  if (group === 'PlatformAdmin' && clinicId !== 'VEAYOS') return null;
  if (group !== 'PlatformAdmin' && clinicId === 'VEAYOS') return null;

  const staffBranches = await resolveStaffBranches(
    clinicId,
    group,
    identity.sub,
    staffIdAttr,
    identity.username,
  );
  return {
    userId: identity.sub,
    clinicId,
    role: group,
    staffId: staffBranches.staffId,
    assignedBranchIds: staffBranches.assignedBranchIds,
    defaultBranchId: staffBranches.defaultBranchId,
  };
}

/** Lambda entrypoint for Amplify Gen 2 custom clinical operations. */
export const handler = async (event: AppSyncEvent): Promise<unknown> => {
  const caller = await resolveCaller(event.identity);
  if (!caller) {
    throw new ForbiddenError(
      'Signed-in Cognito user with verified clinicId, role, and branch access is required.',
    );
  }

  const field = event.fieldName ?? event.info?.fieldName;
  const args = event.arguments ?? {};

  if (process.env.TABLE_PATIENT) {
    return handleDynamoMutation(caller, field, args);
  }

  switch (field) {
    case 'createQueueToken':
      return service.createQueueToken(
        caller,
        String(args.patientId ?? ''),
        String(args.doctorId ?? ''),
      );
    case 'signPrescription':
      return service.signPrescription(
        caller,
        String(args.prescriptionId ?? ''),
        typeof args.allergyOverrideReason === 'string'
          ? args.allergyOverrideReason
          : undefined,
      );
    case 'createVisitCorrection':
      return service.createVisitCorrection(
        caller,
        String(args.visitId ?? ''),
        (args.changesJson as Record<string, string>) ?? {},
      );
    case 'dispensePrescription':
      return service.dispenseMedicine(
        caller,
        String(args.prescriptionId ?? ''),
        (args.itemsJson as Array<{
          medicineId: string;
          stockBatchId: string;
          quantityDispensed: number;
        }>) ?? [],
      );
    default:
      throw new ForbiddenError(`Unsupported local fallback op: ${String(field)}`);
  }
};
