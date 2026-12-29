// File: amplify/auth/resource.ts
// Purpose: Cognito email + password authentication with 5 clinic role groups and immutable clinicId.

import { defineAuth } from '@aws-amplify/backend';

/**
 * Cognito authentication configuration for VEAYOS Allopathy ClinicalOS.
 * - Uses email + password login (mobile OTP is Later).
 * - Defines the 5 clinic roles as Cognito groups.
 * - Stores immutable `custom:clinicId` so the server never trusts client-supplied clinic IDs.
 * - Self sign-up is disabled in `amplify/backend.ts` so only Admins can provision staff accounts.
 */
export const auth = defineAuth({
  loginWith: {
    email: true,
  },
  groups: ['Admin', 'Doctor', 'Receptionist', 'Nurse', 'Pharmacist'],
  userAttributes: {
    'custom:clinicId': {
      dataType: 'String',
      mutable: false,
    },
    'custom:staffId': {
      dataType: 'String',
      mutable: false,
    },
  },
});
