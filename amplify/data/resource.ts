// File: amplify/data/resource.ts
// Purpose: Combines clinical & operational models and exposes server-enforced Lambda operations.

import { a, defineData, defineFunction, type ClientSchema } from '@aws-amplify/backend';

import { clinicalModels } from './models_clinical.js';
import { opsModels } from './models_ops.js';

/**
 * Server-side Lambda handler enforcing clinicId isolation, DPDP masking,
 * atomic dispensing, visit versioning, server billing totals, and audit logging.
 */
export const clinicalOpsHandler = defineFunction({
  name: 'clinical-ops-handler',
  entry: '../functions/clinical-ops/handler.ts',
  resourceGroupName: 'data',
});

const schema = a
  .schema({
    ...clinicalModels,
    ...opsModels,

    // Server-enforced custom operations (clinicId comes from Cognito claims, never client args).
    createQueueToken: a
      .mutation()
      .arguments({
        patientId: a.id().required(),
        doctorId: a.string().required(),
        appointmentId: a.id(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Receptionist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    signPrescription: a
      .mutation()
      .arguments({
        prescriptionId: a.id().required(),
        allergyOverrideReason: a.string(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    createVisitCorrection: a
      .mutation()
      .arguments({
        visitId: a.id().required(),
        changesJson: a.json().required(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    dispensePrescription: a
      .mutation()
      .arguments({
        prescriptionId: a.id().required(),
        itemsJson: a.json().required(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('Pharmacist')])
      .handler(a.handler.function(clinicalOpsHandler)),

    createOrPayBill: a
      .mutation()
      .arguments({
        payloadJson: a.json().required(),
      })
      .returns(a.json())
      .authorization((allow) => [
        allow.groups(['Admin', 'Receptionist', 'Pharmacist']),
      ])
      .handler(a.handler.function(clinicalOpsHandler)),
  })
  .authorization((allow) => [allow.resource(clinicalOpsHandler)]);

export type Schema = ClientSchema<typeof schema>;

export const data = defineData({
  schema,
  authorizationModes: {
    defaultAuthorizationMode: 'userPool',
  },
});
