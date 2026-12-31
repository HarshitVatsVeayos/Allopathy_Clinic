// File: amplify/data/models_ops.ts
// Purpose: Amplify Gen 2 schema definitions for clinic ops, pharmacy, billing, and audit log.

import { a } from '@aws-amplify/backend';

/**
 * Operational, pharmacy, billing, and audit models.
 * Why: Raw auto-generated CRUD is disabled so `clinicId` isolation, integer paise totals,
 * atomic stock updates, and server-written audit logs are strictly enforced.
 */
export const opsModels = {
  Clinic: a.model({
    clinicId: a.string().required(),
    name: a.string().required(),
    branchName: a.string(),
    address: a.string(),
    phone: a.string(),
    gstin: a.string(),
    gstRatePct: a.integer(),
    defaultConsultFeePaise: a.integer().required(),
    letterheadText: a.string(),
    opdTimings: a.string(),
    isActive: a.boolean().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Branch: a.model({
    clinicId: a.string().required(),
    name: a.string().required(),
    code: a.string().required(),
    address: a.string(),
    phone: a.string(),
    opdTimings: a.string(),
    isDefault: a.boolean().required(),
    isActive: a.boolean().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Staff: a.model({
    clinicId: a.string().required(),
    authUserId: a.string().required(),
    name: a.string().required(),
    email: a.string().required(),
    phone: a.string(),
    role: a.enum([
      'PlatformAdmin',
      'Doctor',
      'Receptionist',
      'Pharmacist',
    ]),
    regNumber: a.string(),
    assignedBranchIds: a.string().array(),
    defaultBranchId: a.string(),
    isActive: a.boolean().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Appointment: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    patientId: a.id().required(),
    doctorId: a.string().required(),
    scheduledAt: a.datetime().required(),
    slotMinutes: a.integer().required(),
    reason: a.string(),
    status: a.enum(['Scheduled', 'CheckedIn', 'Cancelled', 'Completed']),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  QueueEntry: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    patientId: a.id().required(),
    doctorId: a.string().required(),
    appointmentId: a.id(),
    tokenNumber: a.string().required(),
    queueDate: a.string().required(),
    status: a.enum(['Waiting', 'InConsult', 'Done', 'NoShow']),
    checkedInAt: a.datetime().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Medicine: a.model({
    clinicId: a.string().required(),
    genericName: a.string().required(),
    brandName: a.string().required(),
    drugClass: a.string().required(),
    form: a.string().required(),
    strength: a.string().required(),
    unit: a.string().required(),
    isActive: a.boolean().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  StockBatch: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    medicineId: a.id().required(),
    batchNumber: a.string().required(),
    expiryDate: a.string().required(),
    quantityOnHand: a.integer().required(),
    lowStockThreshold: a.integer().required(),
    mrpPaise: a.integer().required(),
    purchasePricePaise: a.integer().required(),
    supplierId: a.id(),
    supplierName: a.string(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Supplier: a.model({
    clinicId: a.string().required(),
    name: a.string().required(),
    contactPerson: a.string(),
    phone: a.string(),
    email: a.string(),
    gstin: a.string(),
    drugLicenseNo: a.string(),
    address: a.string(),
    isActive: a.boolean().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  PurchaseEntry: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    supplierId: a.id().required(),
    supplierName: a.string().required(),
    invoiceNumber: a.string().required(),
    invoiceDate: a.string().required(),
    itemsJson: a.json().required(),
    subtotalPaise: a.integer().required(),
    gstPaise: a.integer().required(),
    totalPaise: a.integer().required(),
    notes: a.string(),
    recordedById: a.string().required(),
    recordedAt: a.datetime().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  PurchaseReturn: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    supplierId: a.id().required(),
    supplierName: a.string().required(),
    purchaseEntryId: a.id(),
    returnNumber: a.string().required(),
    returnDate: a.string().required(),
    reason: a.string().required(),
    itemsJson: a.json().required(),
    totalCreditPaise: a.integer().required(),
    recordedById: a.string().required(),
    recordedAt: a.datetime().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Dispense: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    prescriptionId: a.id().required(),
    patientId: a.id().required(),
    pharmacistId: a.string().required(),
    dispensedAt: a.datetime().required(),
    isPartial: a.boolean().required(),
    itemsJson: a.json().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Bill: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    patientId: a.id().required(),
    visitId: a.id(),
    dispenseId: a.id(),
    billNumber: a.string().required(),
    clinicGstin: a.string(),
    gstRatePct: a.integer(),
    subtotalPaise: a.integer(),
    gstPaise: a.integer(),
    itemsJson: a.json().required(),
    totalPaise: a.integer().required(),
    paidPaise: a.integer().required(),
    refundedPaise: a.integer().required(),
    duePaise: a.integer().required(),
    status: a.enum(['Unpaid', 'Partial', 'Paid', 'Refunded']),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  Payment: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    billId: a.id().required(),
    patientId: a.id().required(),
    type: a.enum(['Payment', 'Refund']),
    mode: a.enum(['Cash', 'UPI']),
    amountPaise: a.integer().required(),
    receiptNumber: a.string(),
    referenceNumber: a.string(),
    reason: a.string(),
    recordedById: a.string().required(),
    recordedAt: a.datetime().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),

  // Append-only server-written audit log. No PII/PHI or tokens stored.
  AuditLog: a.model({
    clinicId: a.string().required(),
    branchId: a.string(),
    actorId: a.string().required(),
    actorRole: a.string().required(),
    action: a.string().required(),
    resourceType: a.string().required(),
    resourceId: a.string().required(),
    outcome: a.enum(['Allowed', 'Denied']),
    summary: a.string().required(),
    timestamp: a.datetime().required(),
  }).authorization((allow) => [allow.group('__ServerOnly__')]),
};
