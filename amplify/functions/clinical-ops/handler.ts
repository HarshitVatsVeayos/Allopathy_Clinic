// File: amplify/functions/clinical-ops/handler.ts
// Purpose: AWS AppSync Lambda resolver extracting Cognito clinicId/role and calling ClinicalOpsService.

import { handleDynamoMutation } from './dynamo_handler.ts';
import { ClinicalOpsService } from './service.ts';
import { InMemoryClinicalStore } from './store.ts';
import { type CallerContext, ForbiddenError, type Role } from './types.ts';

interface AppSyncIdentity {
  sub?: string;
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

/**
 * Extracts verified [CallerContext] strictly from Cognito identity claims.
 * Why: Never accept `clinicId` or `role` from client-supplied `event.arguments`.
 */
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

/** Lambda entrypoint for Amplify Gen 2 custom clinical operations. */
export const handler = async (event: AppSyncEvent): Promise<unknown> => {
  const caller = extractCallerFromIdentity(event.identity);
  if (!caller) {
    throw new ForbiddenError('Signed-in Cognito user with clinicId and role is required.');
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
