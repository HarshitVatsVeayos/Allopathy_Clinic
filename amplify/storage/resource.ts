// File: amplify/storage/resource.ts
// Purpose: S3 storage for lab reports with strict clinical role access and no guest access.

import { defineStorage } from '@aws-amplify/backend';

/**
 * Private S3 bucket for uploaded lab report PDFs and images.
 * Why: Only Doctors and Nurses may read or write lab reports;
 * Admin, Receptionist, Pharmacist, and signed-out guests have zero S3 access.
 */
export const storage = defineStorage({
  name: 'veayosLabReports',
  access: (allow) => ({
    'lab-reports/{clinicId}/*': [
      allow.groups(['Doctor', 'Nurse']).to(['read', 'write']),
    ],
  }),
});
