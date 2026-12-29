// File: amplify/data/models_ops.ts
// Purpose: Amplify Gen 2 schema definitions for clinic ops, pharmacy, billing, and audit log.

import { a } from '@aws-amplify/backend';

/**
 * Operational, pharmacy, billing, and audit models.
 * Why: All money fields use integer paise (`a.integer()`) and totals are server-calculated.
 */
export const opsModels = {
  Clinic: a
    .model({
      clinicId: a.string().required(),
      name: a.string().required(),
      branchName: a.string(),
      address: a.string(),
      phone: a.string(),
      gstin: a.string(),
      defaultConsultFeePaise: a.integer().required(),
      letterheadText: a.string(),
      isActive: a.boolean().required(),
    })
    .authorization((allow) => [
      allow.group('Admin'),
      allow
        .groups(['Doctor', 'Receptionist', 'Nurse', 'Pharmacist'])
        .to(['read']),
    ]),

  Staff: a
    .model({
      clinicId: a.string().required(),
      authUserId: a.string().required(),
      name: a.string().required(),
      email: a.string().required(),
      phone: a.string(),
      role: a.enum(['Admin', 'Doctor', 'Receptionist', 'Nurse', 'Pharmacist']),
      regNumber: a.string(),
      isActive: a.boolean().required(),
    })
    .authorization((allow) => [
      allow.group('Admin'),
      allow
        .groups(['Doctor', 'Receptionist', 'Nurse', 'Pharmacist'])
        .to(['read']),
    ]),

  Appointment: a
    .model({
      clinicId: a.string().required(),
      patientId: a.id().required(),
      doctorId: a.string().required(),
      scheduledAt: a.datetime().required(),
      slotMinutes: a.integer().required(),
      reason: a.string(),
      status: a.enum(['Scheduled', 'CheckedIn', 'Cancelled', 'Completed']),
    })
    .authorization((allow) => [
      allow.group('Receptionist'),
      allow.groups(['Doctor', 'Nurse']).to(['read', 'update']),
    ]),

  QueueEntry: a
    .model({
      clinicId: a.string().required(),
      patientId: a.id().required(),
      doctorId: a.string().required(),
      appointmentId: a.id(),
      tokenNumber: a.string().required(),
      queueDate: a.string().required(),
      status: a.enum(['Waiting', 'InConsult', 'Done', 'NoShow']),
      checkedInAt: a.datetime().required(),
    })
    .authorization((allow) => [
      allow.group('Receptionist'),
      allow.groups(['Doctor', 'Nurse']).to(['read', 'update']),
    ]),

  Medicine: a
    .model({
      clinicId: a.string().required(),
      genericName: a.string().required(),
      brandName: a.string().required(),
      drugClass: a.string().required(),
      form: a.string().required(),
      strength: a.string().required(),
      unit: a.string().required(),
      isActive: a.boolean().required(),
    })
    .authorization((allow) => [
      allow.groups(['Doctor', 'Pharmacist']),
      allow.group('Nurse').to(['read']),
    ]),

  StockBatch: a
    .model({
      clinicId: a.string().required(),
      medicineId: a.id().required(),
      batchNumber: a.string().required(),
      expiryDate: a.string().required(),
      quantityOnHand: a.integer().required(),
      lowStockThreshold: a.integer().required(),
      mrpPaise: a.integer().required(),
      purchasePricePaise: a.integer().required(),
      supplierName: a.string(),
    })
    .authorization((allow) => [
      allow.group('Pharmacist'),
      allow.groups(['Admin', 'Doctor']).to(['read']),
    ]),

  Dispense: a
    .model({
      clinicId: a.string().required(),
      prescriptionId: a.id().required(),
      patientId: a.id().required(),
      pharmacistId: a.string().required(),
      dispensedAt: a.datetime().required(),
      isPartial: a.boolean().required(),
      itemsJson: a.json().required(),
    })
    .authorization((allow) => [
      allow.group('Pharmacist'),
      allow.groups(['Admin', 'Doctor']).to(['read']),
    ]),

  Bill: a
    .model({
      clinicId: a.string().required(),
      patientId: a.id().required(),
      visitId: a.id(),
      dispenseId: a.id(),
      billNumber: a.string().required(),
      itemsJson: a.json().required(),
      totalPaise: a.integer().required(),
      paidPaise: a.integer().required(),
      refundedPaise: a.integer().required(),
      duePaise: a.integer().required(),
      status: a.enum(['Unpaid', 'Partial', 'Paid', 'Refunded']),
    })
    .authorization((allow) => [
      allow.groups(['Admin', 'Receptionist']),
      allow.group('Pharmacist').to(['create', 'read']),
      allow.group('Doctor').to(['read']),
    ]),

  Payment: a
    .model({
      clinicId: a.string().required(),
      billId: a.id().required(),
      patientId: a.id().required(),
      type: a.enum(['Payment', 'Refund']),
      mode: a.enum(['Cash', 'UPI']),
      amountPaise: a.integer().required(),
      referenceNumber: a.string(),
      reason: a.string(),
      recordedById: a.string().required(),
      recordedAt: a.datetime().required(),
    })
    .authorization((allow) => [
      allow.groups(['Admin', 'Receptionist']),
      allow.group('Pharmacist').to(['create', 'read']),
    ]),

  // Append-only server-written audit log. No PII/PHI or tokens stored.
  AuditLog: a
    .model({
      clinicId: a.string().required(),
      actorId: a.string().required(),
      actorRole: a.string().required(),
      action: a.string().required(),
      resourceType: a.string().required(),
      resourceId: a.string().required(),
      outcome: a.enum(['Allowed', 'Denied']),
      summary: a.string().required(),
      timestamp: a.datetime().required(),
    })
    .authorization((allow) => [allow.group('Admin').to(['read'])]),
};
