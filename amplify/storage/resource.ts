// File: amplify/storage/resource.ts
// Purpose: Defines private S3 bucket for lab reports; access is strictly via server pre-signed URLs.

import { defineStorage } from '@aws-amplify/backend';

/**
 * Private S3 bucket (`veayosLabReports`) for uploaded PDF/JPEG/PNG lab reports.
 * Why: Omitting direct Cognito group S3 rules ensures clients never hold wildcard clinic S3 policies;
 * `clinicalOpsHandler` validates clinicId and role before issuing short-lived pre-signed URLs.
 */
export const storage = defineStorage({
  name: 'veayosLabReports',
});
