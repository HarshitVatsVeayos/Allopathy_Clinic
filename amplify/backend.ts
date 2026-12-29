// File: amplify/backend.ts
// Purpose: Amplify Gen 2 backend entry point configuring encryption, PITR, self sign-up off, and IAM.

import { defineBackend } from '@aws-amplify/backend';
import * as cdk from 'aws-cdk-lib';
import * as dynamodb from 'aws-cdk-lib/aws-dynamodb';
import * as s3 from 'aws-cdk-lib/aws-s3';

import { auth } from './auth/resource.js';
import { clinicalOpsHandler, data } from './data/resource.js';
import { storage } from './storage/resource.js';

/**
 * Root Amplify Gen 2 backend definition for VEAYOS Allopathy ClinicalOS (`ap-south-1`).
 */
const backend = defineBackend({
  auth,
  data,
  storage,
  clinicalOpsHandler,
});

// Why: Self sign-up must be disabled so only clinic Admins can provision staff accounts.
const { cfnUserPool } = backend.auth.resources.cfnResources;
cfnUserPool.adminCreateUserConfig = {
  allowAdminCreateUserOnly: true,
};

// Why: Healthcare records require encryption at rest and point-in-time recovery (PITR).
for (const table of Object.values(backend.data.resources.tables)) {
  const cfnTable = table.node.defaultChild as dynamodb.CfnTable | undefined;
  if (cfnTable) {
    cfnTable.pointInTimeRecoverySpecification = {
      pointInTimeRecoveryEnabled: true,
    };
    cfnTable.sseSpecification = {
      sseEnabled: true,
    };
  }
}

// Why: Lab report files in S3 must be encrypted at rest and never publicly accessible.
const cfnBucket = backend.storage.resources.bucket.node.defaultChild as
  | s3.CfnBucket
  | undefined;
if (cfnBucket) {
  cfnBucket.bucketEncryption = {
    serverSideEncryptionConfiguration: [
      {
        serverSideEncryptionByDefault: {
          sseAlgorithm: 'AES256',
        },
      },
    ],
  };
  cfnBucket.publicAccessBlockConfiguration = {
    blockPublicAcls: true,
    blockPublicPolicy: true,
    ignorePublicAcls: true,
    restrictPublicBuckets: true,
  };
}

// Tag all resources for isolated testing environment tracking in ap-south-1.
cdk.Tags.of(backend.stack).add('Project', 'VEAYOS-Allopathy-ClinicalOS');
cdk.Tags.of(backend.stack).add('Environment', 'testing');

// Wire DynamoDB table names and least-privilege IAM grants to clinicalOpsHandler.
const tables = backend.data.resources.tables;
const lambda = backend.clinicalOpsHandler.resources.lambda;
const fnResource = backend.clinicalOpsHandler as unknown as {
  addEnvironment: (key: string, value: string) => void;
};

const tableEnvMap: Array<[string, string, 'read' | 'write' | 'readwrite']> = [
  ['TABLE_CLINIC', 'Clinic', 'readwrite'],
  ['TABLE_STAFF', 'Staff', 'readwrite'],
  ['TABLE_PATIENT', 'Patient', 'readwrite'],
  ['TABLE_ALLERGY', 'Allergy', 'readwrite'],
  ['TABLE_CHRONIC_CONDITION', 'ChronicCondition', 'readwrite'],
  ['TABLE_FAMILY_HISTORY', 'FamilyHistory', 'readwrite'],
  ['TABLE_CURRENT_MEDICINE', 'CurrentMedicine', 'readwrite'],
  ['TABLE_APPOINTMENT', 'Appointment', 'readwrite'],
  ['TABLE_QUEUE_ENTRY', 'QueueEntry', 'readwrite'],
  ['TABLE_VITALS', 'Vitals', 'readwrite'],
  ['TABLE_VISIT', 'Visit', 'readwrite'],
  ['TABLE_PRIVATE_NOTE', 'VisitPrivateNote', 'readwrite'],
  ['TABLE_PRESCRIPTION', 'Prescription', 'readwrite'],
  ['TABLE_STOCK_BATCH', 'StockBatch', 'readwrite'],
  ['TABLE_DISPENSE', 'Dispense', 'write'],
  ['TABLE_BILL', 'Bill', 'readwrite'],
  ['TABLE_AUDIT_LOG', 'AuditLog', 'readwrite'],
];

for (const [envKey, modelName, access] of tableEnvMap) {
  const tbl = tables[modelName];
  if (!tbl) continue;
  fnResource.addEnvironment(envKey, tbl.tableName);
  if (access === 'read') tbl.grantReadData(lambda);
  else if (access === 'write') tbl.grantWriteData(lambda);
  else tbl.grantReadWriteData(lambda);
}
