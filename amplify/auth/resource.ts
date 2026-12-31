// File: amplify/auth/resource.ts
// Purpose: Cognito email + password authentication with 5 clinic role groups and immutable clinicId.

import { defineAuth } from '@aws-amplify/backend';

/**
 * Cognito authentication configuration for VEAYOS Allopathy ClinicalOS.
 * - Uses email + password login (mobile OTP is Later).
 * - Defines 4 role groups: `PlatformAdmin` (VEAYOS global platform operator, zero patient data)
 *   plus 3 clinic roles (`Doctor`, `Receptionist`, `Pharmacist`).
 * - Clinic admin capabilities belong to `Doctor` for their own clinic; no separate Admin or Nurse login.
 * - Stores immutable `custom:clinicId` so the server never trusts client-supplied clinic IDs.
 * - Self sign-up is disabled in `amplify/backend.ts` so only authorized Admins/Doctors can provision accounts.
 */
export const auth = defineAuth({
  loginWith: {
    email: true,
  },
  groups: [
    'PlatformAdmin',
    'Doctor',
    'Receptionist',
    'Pharmacist',
  ],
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
