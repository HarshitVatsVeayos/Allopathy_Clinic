// File: amplify/backend.ts
// Purpose: Amplify Gen 2 backend configuring encryption, PITR, self sign-up off, Cognito, and least-privilege IAM.

import { defineBackend } from '@aws-amplify/backend';
import * as cdk from 'aws-cdk-lib';
import * as iam from 'aws-cdk-lib/aws-iam';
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

// Why: Self sign-up must be disabled so only VEAYOS Admins can provision staff accounts.
const { cfnUserPool, cfnUserPoolClient } = backend.auth.resources.cfnResources;
cfnUserPool.adminCreateUserConfig = {
  allowAdminCreateUserOnly: true,
};

// Why: Allow authenticated clients to read custom:clinicId and custom:staffId attributes,
// and keep USER_PASSWORD_AUTH available alongside SRP for testing scripts.
cfnUserPoolClient.readAttributes = [
  'email',
  'email_verified',
  'custom:clinicId',
  'custom:staffId',
];
cfnUserPoolClient.explicitAuthFlows = [
  'ALLOW_CUSTOM_AUTH',
  'ALLOW_USER_PASSWORD_AUTH',
  'ALLOW_ADMIN_USER_PASSWORD_AUTH',
  'ALLOW_USER_SRP_AUTH',
  'ALLOW_REFRESH_TOKEN_AUTH',
];

// Why: Healthcare records require continuous backups / point-in-time recovery (PITR).
// Amplify Gen 2 exposes DynamoDB wrappers via cfnResources.amplifyDynamoDbTables; default AWS-owned
// SSE encryption at rest stays active without extra AWS KMS CMK charges.
for (const table of Object.values(backend.data.resources.cfnResources.amplifyDynamoDbTables)) {
  table.pointInTimeRecoverySpecification = {
    pointInTimeRecoveryEnabled: true,
  };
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

cdk.Tags.of(backend.stack).add('Project', 'VEAYOS-Allopathy-ClinicalOS');
cdk.Tags.of(backend.stack).add('Environment', 'testing');

// Wire DynamoDB table names and least-privilege IAM grants to clinicalOpsHandler.
const tables = backend.data.resources.tables;
const lambda = backend.clinicalOpsHandler.resources.lambda;
const fnResource = backend.clinicalOpsHandler as unknown as {
  addEnvironment: (key: string, value: string) => void;
};

fnResource.addEnvironment('USER_POOL_ID', backend.auth.resources.userPool.userPoolId);

const labBucket = backend.storage.resources.bucket;
fnResource.addEnvironment('BUCKET_LAB_REPORTS', labBucket.bucketName);
labBucket.grantReadWrite(lambda);
// Why: Flutter Web clients upload and view PDF/image files via short-lived pre-signed URLs,
// so browser CORS is configured while BlockPublicAccess and SigV4 keep all objects private.
backend.storage.resources.cfnResources.cfnBucket.corsConfiguration = {
  corsRules: [
    {
      allowedMethods: ['GET', 'PUT', 'HEAD'],
      allowedOrigins: ['*'],
      allowedHeaders: ['*'],
      maxAge: 3000,
    },
  ],
};

// Least-privilege Cognito permissions scoped to this single UserPool so the server can
// resolve clinicId for AccessTokens and VEAYOS Admin can provision Doctors/Staff.
lambda.addToRolePolicy(
  new iam.PolicyStatement({
    actions: [
      'cognito-idp:AdminGetUser',
      'cognito-idp:AdminCreateUser',
      'cognito-idp:AdminDeleteUser',
      'cognito-idp:AdminUpdateUserAttributes',
      'cognito-idp:AdminAddUserToGroup',
      'cognito-idp:AdminRemoveUserFromGroup',
      'cognito-idp:AdminSetUserPassword',
      'cognito-idp:AdminEnableUser',
      'cognito-idp:AdminDisableUser',
      'cognito-idp:AdminUserGlobalSignOut',
    ],
    resources: [backend.auth.resources.userPool.userPoolArn],
  }),
);

const tableEnvMap: Array<[string, string, 'read' | 'write' | 'readwrite']> = [
  ['TABLE_CLINIC', 'Clinic', 'readwrite'],
  ['TABLE_STAFF', 'Staff', 'readwrite'],
  ['TABLE_PATIENT', 'Patient', 'readwrite'],
  ['TABLE_ALLERGY', 'Allergy', 'readwrite'],
  ['TABLE_CHRONIC_CONDITION', 'ChronicCondition', 'readwrite'],
  ['TABLE_FAMILY_HISTORY', 'FamilyHistory', 'readwrite'],
  ['TABLE_CURRENT_MEDICINE', 'CurrentMedicine', 'readwrite'],
  ['TABLE_PAST_HISTORY', 'PastHistory', 'readwrite'],
  ['TABLE_APPOINTMENT', 'Appointment', 'readwrite'],
  ['TABLE_QUEUE_ENTRY', 'QueueEntry', 'readwrite'],
  ['TABLE_VITALS', 'Vitals', 'readwrite'],
  ['TABLE_VISIT', 'Visit', 'readwrite'],
  ['TABLE_PRIVATE_NOTE', 'VisitPrivateNote', 'readwrite'],
  ['TABLE_DIAGNOSIS', 'Diagnosis', 'readwrite'],
  ['TABLE_MEDICINE', 'Medicine', 'readwrite'],
  ['TABLE_PRESCRIPTION', 'Prescription', 'readwrite'],
  ['TABLE_PRESCRIPTION_TEMPLATE', 'PrescriptionTemplate', 'readwrite'],
  ['TABLE_STOCK_BATCH', 'StockBatch', 'readwrite'],
  ['TABLE_SUPPLIER', 'Supplier', 'readwrite'],
  ['TABLE_PURCHASE_ENTRY', 'PurchaseEntry', 'readwrite'],
  ['TABLE_PURCHASE_RETURN', 'PurchaseReturn', 'readwrite'],
  ['TABLE_DISPENSE', 'Dispense', 'readwrite'],
  ['TABLE_LAB_ORDER', 'LabOrder', 'readwrite'],
  ['TABLE_LAB_RESULT', 'LabResult', 'readwrite'],
  ['TABLE_LAB_IMPORT', 'LabImportRecord', 'readwrite'],
  ['TABLE_CHRONIC_FOLLOW_UP', 'ChronicFollowUpPlan', 'readwrite'],
  ['TABLE_CLINIC_VACCINE_SCHEDULE', 'ClinicVaccineSchedule', 'readwrite'],
  ['TABLE_PATIENT_VACCINATION', 'PatientVaccination', 'readwrite'],
  ['TABLE_DOCUMENT_TEMPLATE', 'DocumentTemplate', 'readwrite'],
  ['TABLE_CLINICAL_DOCUMENT', 'ClinicalDocument', 'readwrite'],
  ['TABLE_CLINIC_LETTERHEAD', 'ClinicLetterhead', 'readwrite'],
  ['TABLE_BILL', 'Bill', 'readwrite'],
  ['TABLE_PAYMENT', 'Payment', 'readwrite'],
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

// Why: Read-only DynamoDB PITR backup status check for Admin without creating paid AWS Backup vaults.
const allTableArns = Object.values(tables).map((tbl) => tbl.tableArn);
if (allTableArns.length > 0) {
  lambda.addToRolePolicy(
    new iam.PolicyStatement({
      actions: ['dynamodb:DescribeContinuousBackups'],
      resources: allTableArns,
    }),
  );
}

// Why: Share one AppSync Lambda data source for JS custom resolvers outside FunctionDirectiveStack.
const clinicalDs = backend.data.addLambdaDataSource(
  'ClinicalOpsLambdaDs',
  backend.clinicalOpsHandler.resources.lambda,
);
for (const child of backend.data.node.findAll()) {
  if (
    child instanceof cdk.CfnResource &&
    child.cfnResourceType === 'AWS::AppSync::FunctionConfiguration' &&
    String(child.node.id).startsWith('Fn_')
  ) {
    child.node.addDependency(clinicalDs);
  }
}
