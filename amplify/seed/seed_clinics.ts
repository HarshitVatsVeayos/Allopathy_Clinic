// File: amplify/seed/seed_clinics.ts
// Purpose: Fake seed data for Clinic A and Clinic B for isolated security and functional tests.

import { InMemoryClinicalStore } from '../functions/clinical-ops/store.ts';
import type { CallerContext, Role } from '../functions/clinical-ops/types.ts';

/** Fake callers for clinic roles across Clinic A and Clinic B, plus global PlatformAdmin. */
export const SEED_PLATFORM_ADMIN: CallerContext = {
  userId: 'user-platform-admin',
  clinicId: 'VEAYOS',
  role: 'PlatformAdmin',
  assignedBranchIds: [],
};

export const SEED_CALLERS = {
  clinicA: {
    Admin: { userId: 'user-a-admin', clinicId: 'clinic-a', role: 'Admin' as Role },
    Doctor: { userId: 'user-a-doc', clinicId: 'clinic-a', role: 'Doctor' as Role },
    Receptionist: {
      userId: 'user-a-rec',
      clinicId: 'clinic-a',
      role: 'Receptionist' as Role,
    },
    Nurse: { userId: 'user-a-nurse', clinicId: 'clinic-a', role: 'Nurse' as Role },
    Pharmacist: {
      userId: 'user-a-pharm',
      clinicId: 'clinic-a',
      role: 'Pharmacist' as Role,
    },
  },
  clinicB: {
    Admin: { userId: 'user-b-admin', clinicId: 'clinic-b', role: 'Admin' as Role },
    Doctor: { userId: 'user-b-doc', clinicId: 'clinic-b', role: 'Doctor' as Role },
    Receptionist: {
      userId: 'user-b-rec',
      clinicId: 'clinic-b',
      role: 'Receptionist' as Role,
    },
    Nurse: { userId: 'user-b-nurse', clinicId: 'clinic-b', role: 'Nurse' as Role },
    Pharmacist: {
      userId: 'user-b-pharm',
      clinicId: 'clinic-b',
      role: 'Pharmacist' as Role,
    },
  },
} satisfies Record<string, Record<Exclude<Role, 'PlatformAdmin'>, CallerContext>>;

/**
 * Populates an [InMemoryClinicalStore] with synthetic Clinic A and Clinic B records.
 * Why: Uses fake test records only; never includes real patient or clinic data.
 */
export function seedFakeClinics(): InMemoryClinicalStore {
  const store = new InMemoryClinicalStore();

  // Clinics
  store.clinics.set('clinic-a', {
    id: 'clinic-a',
    clinicId: 'clinic-a',
    name: 'Test Clinic A',
    defaultConsultFeePaise: 50000,
    isActive: true,
  });
  store.clinics.set('clinic-b', {
    id: 'clinic-b',
    clinicId: 'clinic-b',
    name: 'Test Clinic B',
    defaultConsultFeePaise: 60000,
    isActive: true,
  });

  // Staff
  for (const [clinicKey, roles] of Object.entries(SEED_CALLERS)) {
    const clinicId = clinicKey === 'clinicA' ? 'clinic-a' : 'clinic-b';
    for (const [role, ctx] of Object.entries(roles)) {
      store.staff.set(ctx.userId, {
        id: ctx.userId,
        clinicId,
        authUserId: ctx.userId,
        name: `Test ${role} (${clinicId})`,
        email: `${role.toLowerCase()}@${clinicId}.test`,
        role: ctx.role,
        regNumber: role === 'Doctor' ? `TEST-REG-${clinicId.toUpperCase()}` : undefined,
        isActive: true,
      });
    }
  }

  // Patients
  store.patients.set('pat-a1', {
    id: 'pat-a1',
    clinicId: 'clinic-a',
    uhid: 'TEST-A-001',
    name: 'Test Patient A1',
    ageYears: 34,
    sex: 'Female',
    phone: '9000000001',
    address: '10 Test Lane',
    abhaNumber: '99-0000-0000-0001',
  });
  store.patients.set('pat-b1', {
    id: 'pat-b1',
    clinicId: 'clinic-b',
    uhid: 'TEST-B-001',
    name: 'Test Patient B1',
    ageYears: 45,
    sex: 'Male',
    phone: '9000000002',
    address: '20 Test Road',
    abhaNumber: '99-0000-0000-0002',
  });

  // Allergies (Clinic A patient allergic to Penicillin)
  store.allergies.set('alg-a1', {
    id: 'alg-a1',
    clinicId: 'clinic-a',
    patientId: 'pat-a1',
    allergen: 'Penicillin',
    type: 'Drug',
    severity: 'Severe',
    recordedById: 'user-a-doc',
  });

  // Visits (Draft + Signed) & Doctor-only Private Notes
  store.visits.set('visit-a-signed', {
    id: 'visit-a-signed',
    clinicId: 'clinic-a',
    patientId: 'pat-a1',
    doctorId: 'user-a-doc',
    version: 1,
    status: 'Signed',
    chiefComplaint: 'Fever for 3 days',
    signedAt: '2026-12-29T09:00:00Z',
  });
  store.visits.set('visit-b-signed', {
    id: 'visit-b-signed',
    clinicId: 'clinic-b',
    patientId: 'pat-b1',
    doctorId: 'user-b-doc',
    version: 1,
    status: 'Signed',
    chiefComplaint: 'Headache',
    signedAt: '2026-12-29T09:00:00Z',
  });
  store.privateNotes.set('pnote-a1', {
    id: 'pnote-a1',
    clinicId: 'clinic-a',
    visitId: 'visit-a-signed',
    doctorId: 'user-a-doc',
    noteText: 'Doctor private observation (TEST)',
  });

  // Medicines & Stock Batches (Clinic A)
  store.medicines.set('med-amox', {
    id: 'med-amox',
    clinicId: 'clinic-a',
    genericName: 'Amoxicillin',
    brandName: 'TestAmox 500',
    drugClass: 'Penicillin',
  });
  store.medicines.set('med-para', {
    id: 'med-para',
    clinicId: 'clinic-a',
    genericName: 'Paracetamol',
    brandName: 'TestPara 650',
    drugClass: 'Analgesic',
  });

  store.stockBatches.set('batch-para-valid', {
    id: 'batch-para-valid',
    clinicId: 'clinic-a',
    medicineId: 'med-para',
    batchNumber: 'B-VALID-01',
    expiryDate: '2028-12-31',
    quantityOnHand: 20,
    mrpPaise: 500,
  });
  store.stockBatches.set('batch-para-expired', {
    id: 'batch-para-expired',
    clinicId: 'clinic-a',
    medicineId: 'med-para',
    batchNumber: 'B-EXP-01',
    expiryDate: '2024-01-01',
    quantityOnHand: 50,
    mrpPaise: 500,
  });

  // Prescriptions (Clinic A: Signed + Draft + Allergic Draft; Clinic B: Signed)
  store.prescriptions.set('rx-a-signed', {
    id: 'rx-a-signed',
    clinicId: 'clinic-a',
    visitId: 'visit-a-signed',
    patientId: 'pat-a1',
    doctorId: 'user-a-doc',
    status: 'Signed',
    dispenseStatus: 'Pending',
    items: [
      {
        medicineId: 'med-para',
        medicineName: 'TestPara 650',
        genericName: 'Paracetamol',
        drugClass: 'Analgesic',
        dose: '650 mg',
        frequency: '1-0-1',
        durationDays: 5,
        quantity: 10,
        dispensedQuantity: 0,
      },
    ],
  });
  store.prescriptions.set('rx-a-draft-allergic', {
    id: 'rx-a-draft-allergic',
    clinicId: 'clinic-a',
    visitId: 'visit-a-signed',
    patientId: 'pat-a1',
    doctorId: 'user-a-doc',
    status: 'Draft',
    dispenseStatus: 'Pending',
    items: [
      {
        medicineId: 'med-amox',
        medicineName: 'TestAmox 500',
        genericName: 'Amoxicillin',
        drugClass: 'Penicillin',
        dose: '500 mg',
        frequency: '1-1-1',
        durationDays: 5,
        quantity: 15,
        dispensedQuantity: 0,
      },
    ],
  });
  store.prescriptions.set('rx-b-signed', {
    id: 'rx-b-signed',
    clinicId: 'clinic-b',
    visitId: 'visit-b-signed',
    patientId: 'pat-b1',
    doctorId: 'user-b-doc',
    status: 'Signed',
    dispenseStatus: 'Pending',
    items: [],
  });

  // Lab Results
  store.labResults.set('labres-a1', {
    id: 'labres-a1',
    clinicId: 'clinic-a',
    labOrderId: 'lab-a1',
    patientId: 'pat-a1',
    testName: 'CBC',
    valueText: '12.4',
    abnormalFlag: 'Normal',
    uploadedById: 'user-a-nurse',
  });

  return store;
}
