// File: amplify/functions/clinical-ops/handler.ts
// Purpose: AWS AppSync Lambda resolver resolving Cognito clinicId/role and delegating to DynamoDB.

import {
  AdminGetUserCommand,
  CognitoIdentityProviderClient,
} from '@aws-sdk/client-cognito-identity-provider';

import { handleDynamoMutation } from './dynamo_handler.ts';
import { ClinicalOpsService } from './service.ts';
import { InMemoryClinicalStore } from './store.ts';
import { type CallerContext, ForbiddenError, type Role } from './types.ts';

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
  'Admin',
  'Doctor',
  'Receptionist',
  'Nurse',
  'Pharmacist',
];

const service = new ClinicalOpsService(new InMemoryClinicalStore());
const cognito = new CognitoIdentityProviderClient({});
const clinicIdCache = new Map<string, string>();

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
  return { userId: identity.sub, clinicId, role: group };
}

/**
 * Resolves verified [CallerContext] from AppSync identity.
 * Why: Amplify Flutter sends Cognito AccessTokens by default, which omit custom attributes.
 * When `custom:clinicId` is missing from claims, we look it up server-side from Cognito
 * using the verified `sub` so the client can never supply or spoof clinicId.
 */
async function resolveCaller(
  identity?: AppSyncIdentity,
): Promise<CallerContext | null> {
  if (!identity?.sub) return null;
  const group = identity.groups?.find((g): g is Role =>
    VALID_ROLES.includes(g as Role),
  );
  if (!group) return null;

  const direct = identity.claims?.['custom:clinicId'];
  if (typeof direct === 'string' && direct) {
    return { userId: identity.sub, clinicId: direct, role: group };
  }

  // VEAYOS platform Admins operate globally across clinics; still cache Cognito lookup.
  const cached = clinicIdCache.get(identity.sub);
  if (cached) {
    return { userId: identity.sub, clinicId: cached, role: group };
  }

  const userPoolId = process.env.USER_POOL_ID;
  if (!userPoolId) {
    return group === 'Admin'
      ? { userId: identity.sub, clinicId: 'VEAYOS', role: group }
      : null;
  }

  const username = identity.username ?? identity.sub;
  const user = await cognito.send(
    new AdminGetUserCommand({ UserPoolId: userPoolId, Username: username }),
  );
  const clinicAttr = user.UserAttributes?.find(
    (a) => a.Name === 'custom:clinicId',
  )?.Value;
  const resolvedClinic = clinicAttr || (group === 'Admin' ? 'VEAYOS' : '');
  if (!resolvedClinic) return null;

  clinicIdCache.set(identity.sub, resolvedClinic);
  return { userId: identity.sub, clinicId: resolvedClinic, role: group };
}

/** Lambda entrypoint for Amplify Gen 2 custom clinical operations. */
export const handler = async (event: AppSyncEvent): Promise<unknown> => {
  const caller = await resolveCaller(event.identity);
  if (!caller) {
    throw new ForbiddenError(
      'Signed-in Cognito user with clinicId and role is required.',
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
    case 'createOrPayBill': {
      const payload = (args.payloadJson as {
        patientId?: string;
        items?: Array<{
          description: string;
          qty: number;
          unitPricePaise: number;
          discountPaise: number;
          gstPct: number;
        }>;
      }) ?? {};
      return service.createBill(
        caller,
        String(payload.patientId ?? ''),
        payload.items ?? [],
      );
    }
    default:
      throw new ForbiddenError(`Unsupported operation: ${String(field)}`);
  }
};
