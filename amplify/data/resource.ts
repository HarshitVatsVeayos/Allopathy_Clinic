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

const allRoles = [
  'PlatformAdmin',
  'Doctor',
  'Receptionist',
  'Pharmacist',
];
const clinicAdminRoles = ['PlatformAdmin', 'Doctor'];
const sharedLambdaResolver = a.handler.custom({
  dataSource: 'ClinicalOpsLambdaDs',
  entry: './clinicalOpsResolver.js',
});

const schema = a
  .schema({
    ...clinicalModels,
    ...opsModels,

    // Server-enforced queries (clinicId derived from Cognito, DPDP masking applied).
    getPatientRecord: a
      .query()
      .arguments({ patientId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [
        allow.groups(['Doctor', 'Receptionist', 'Pharmacist']),
      ])
      .handler(a.handler.function(clinicalOpsHandler)),

    getVisitRecord: a
      .query()
      .arguments({ visitId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    readPrivateNote: a
      .query()
      .arguments({ noteId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    getPrescriptionRecord: a
      .query()
      .arguments({ prescriptionId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Pharmacist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicAuditLogs: a
      .query()
      .arguments({ clinicId: a.string() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(clinicAdminRoles)])
      .handler(a.handler.function(clinicalOpsHandler)),

    listAllClinics: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.groups(clinicAdminRoles)])
      .handler(a.handler.function(clinicalOpsHandler)),

    createOrUpdateClinic: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(clinicAdminRoles)])
      .handler(a.handler.function(clinicalOpsHandler)),

    // A4 queries & mutations (Clinic, Staff, Patient list, Clinical History, Queue, Appointments, Vitals).
    getClinicSettings: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.groups(allRoles)])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicStaff: a
      .query()
      .arguments({ clinicId: a.string() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(clinicAdminRoles)])
      .handler(a.handler.function(clinicalOpsHandler)),

    createClinicStaff: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(clinicAdminRoles)])
      .handler(a.handler.function(clinicalOpsHandler)),

    updateClinicStaff: a
      .mutation()
      .arguments({ staffId: a.id().required(), payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(clinicAdminRoles)])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicPatients: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist', 'Pharmacist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    addChronicConditionRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    addFamilyHistoryRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    addCurrentMedicineRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    getPatientClinicalHistory: a
      .query()
      .arguments({ patientId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    createAppointmentRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Receptionist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicAppointments: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Receptionist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicQueueEntries: a
      .query()
      .arguments({ queueDate: a.string() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Receptionist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    updateQueueEntryStatus: a
      .mutation()
      .arguments({ queueEntryId: a.id().required(), status: a.string().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Receptionist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    recordVitalsRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    getVitalsHistory: a
      .query()
      .arguments({ patientId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    // Consultation workspace operations.
    getConsultationBundle: a
      .query()
      .arguments({ visitId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    saveConsultationDraft: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    signVisit: a
      .mutation()
      .arguments({ visitId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listDoctorTemplates: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    savePrescriptionTemplate: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicMedicines: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Pharmacist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    // Server-enforced mutations.
    createPatientRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    updatePatientRecord: a
      .mutation()
      .arguments({ patientId: a.id().required(), payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    addAllergyRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    createVisitRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    updateDraftVisit: a
      .mutation()
      .arguments({ visitId: a.id().required(), payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    writePrivateNote: a
      .mutation()
      .arguments({ visitId: a.id().required(), noteText: a.string().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    createPrescriptionDraft: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    createStockBatchRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Pharmacist')])
      .handler(a.handler.function(clinicalOpsHandler)),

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
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist', 'Pharmacist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicBills: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist', 'Pharmacist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    recordBillPayment: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist', 'Pharmacist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    recordBillRefund: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist', 'Pharmacist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    createLabOrderRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicLabOrders: a
      .query()
      .arguments({ patientId: a.id() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    updateLabOrderStatus: a
      .mutation()
      .arguments({
        labOrderId: a.id().required(),
        status: a.string().required(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    getLabReportUploadUrl: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    recordLabResult: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listPatientLabResults: a
      .query()
      .arguments({ patientId: a.id() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    getLabReportViewUrl: a
      .query()
      .arguments({ labResultId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    // Lab partner imports use shared ClinicalOpsLambdaDs JS resolver to stay under AppSync stack limits.
    importLabPartnerResults: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(
        a.handler.custom({
          dataSource: 'ClinicalOpsLambdaDs',
          entry: './clinicalOpsResolver.js',
        }),
      ),

    listClinicLabImports: a
      .query()
      .arguments({ matchStatus: a.string() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(
        a.handler.custom({
          dataSource: 'ClinicalOpsLambdaDs',
          entry: './clinicalOpsResolver.js',
        }),
      ),

    resolveLabPartnerImport: a
      .mutation()
      .arguments({ importId: a.id().required(), labOrderId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(
        a.handler.custom({
          dataSource: 'ClinicalOpsLambdaDs',
          entry: './clinicalOpsResolver.js',
        }),
      ),

    rejectLabPartnerImport: a
      .mutation()
      .arguments({ importId: a.id().required(), reason: a.string() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(
        a.handler.custom({
          dataSource: 'ClinicalOpsLambdaDs',
          entry: './clinicalOpsResolver.js',
        }),
      ),

    listClinicStockBatches: a
      .query()
      .arguments({ medicineId: a.id() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Pharmacist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    adjustStockBatch: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Pharmacist')])
      .handler(a.handler.function(clinicalOpsHandler)),

    createClinicMedicine: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Pharmacist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    listDispenseQueuePrescriptions: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.group('Pharmacist')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicDispenses: a
      .query()
      .arguments({ prescriptionId: a.id() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Pharmacist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicSuppliers: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Pharmacist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    createOrUpdateSupplier: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Pharmacist')])
      .handler(a.handler.function(clinicalOpsHandler)),

    recordPurchaseEntry: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Pharmacist')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicPurchases: a
      .query()
      .arguments({ supplierId: a.id() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Pharmacist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    recordPurchaseReturn: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Pharmacist')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicPurchaseReturns: a
      .query()
      .arguments({ supplierId: a.id() })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Pharmacist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    addPastHistoryRecord: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    rescheduleAppointment: a
      .mutation()
      .arguments({
        appointmentId: a.id().required(),
        scheduledAt: a.string().required(),
        slotMinutes: a.integer(),
        reason: a.string(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Receptionist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    cancelAppointment: a
      .mutation()
      .arguments({
        appointmentId: a.id().required(),
        reason: a.string(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Receptionist', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    getClinicReports: a
      .query()
      .arguments({
        clinicId: a.string(),
        fromDate: a.string(),
        toDate: a.string(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['PlatformAdmin', 'Doctor'])])
      .handler(a.handler.function(clinicalOpsHandler)),

    getBackupStatus: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.group('PlatformAdmin')])
      .handler(a.handler.function(clinicalOpsHandler)),

    saveChronicFollowUpPlan: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    getChronicCarePatientSummary: a
      .query()
      .arguments({ patientId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listChronicOverdueFollowUps: a
      .query()
      .arguments({
        program: a.string(),
        filter: a.string(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicVaccineSchedule: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    saveClinicVaccineScheduleItem: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    approveClinicVaccineScheduleItem: a
      .mutation()
      .arguments({
        scheduleId: a.id().required(),
        decision: a.string(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    recordPatientVaccination: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicPatientVaccinations: a
      .query()
      .arguments({ patientId: a.id() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listClinicDocumentTemplates: a
      .query()
      .arguments({ docType: a.string() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    saveClinicDocumentTemplate: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    prepareDocumentFromVisit: a
      .query()
      .arguments({
        visitId: a.id().required(),
        docType: a.string().required(),
        templateId: a.id(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    listPatientClinicalDocuments: a
      .query()
      .arguments({ patientId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    saveClinicalDocumentDraft: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    signClinicalDocument: a
      .mutation()
      .arguments({
        documentId: a.id().required(),
        signatureText: a.string(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    createClinicalDocumentCorrection: a
      .mutation()
      .arguments({
        documentId: a.id().required(),
        reason: a.string().required(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    getClinicalDocumentPrintBundle: a
      .query()
      .arguments({ documentId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(a.handler.function(clinicalOpsHandler)),

    // PlatformAdmin onboarding, presets, access recovery & Doctor first-login flows.
    suggestClinicId: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.group('PlatformAdmin')])
      .handler(sharedLambdaResolver),

    listProvisionedWorkspaces: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.group('PlatformAdmin')])
      .handler(sharedLambdaResolver),

    onboardClinicDoctor: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('PlatformAdmin')])
      .handler(sharedLambdaResolver),

    resendStaffInvitation: a
      .mutation()
      .arguments({ staffId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('PlatformAdmin')])
      .handler(sharedLambdaResolver),

    publishClinicPresets: a
      .mutation()
      .arguments({
        clinicId: a.string().required(),
        presetType: a.string().required(),
        csvText: a.string().required(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('PlatformAdmin')])
      .handler(sharedLambdaResolver),

    setClinicAccessStatus: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('PlatformAdmin')])
      .handler(sharedLambdaResolver),

    recoverDoctorLoginEmail: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('PlatformAdmin')])
      .handler(sharedLambdaResolver),

    getClinicPresets: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist', 'Pharmacist'])])
      .handler(sharedLambdaResolver),

    getDoctorOnboardingState: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(sharedLambdaResolver),

    completeDoctorWelcomeFlow: a
      .mutation()
      .arguments({ dashboardLayout: a.string().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(sharedLambdaResolver),

    setClinicQueueMode: a
      .mutation()
      .arguments({
        queueOwnershipMode: a.string().required(),
        clinicId: a.string(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'PlatformAdmin'])])
      .handler(sharedLambdaResolver),

    listPrintableFinalisedItems: a
      .query()
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist'])])
      .handler(sharedLambdaResolver),

    recordPrintAuditEvent: a
      .mutation()
      .arguments({
        resourceType: a.string().required(),
        resourceId: a.id().required(),
        actionDetail: a.string(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.groups(['Doctor', 'Receptionist'])])
      .handler(sharedLambdaResolver),

    getDoctorDashboardMetrics: a
      .query()
      .arguments({ period: a.string() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(sharedLambdaResolver),

    setDoctorDashboardPreferences: a
      .mutation()
      .arguments({
        dashboardLayout: a.string(),
        dashboardPeriod: a.string(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(sharedLambdaResolver),

    createLetterheadUploadUrl: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(sharedLambdaResolver),

    saveLetterheadVersion: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(sharedLambdaResolver),

    updateLetterheadMargins: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(sharedLambdaResolver),

    approveLetterheadVersion: a
      .mutation()
      .arguments({ letterheadId: a.id().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(sharedLambdaResolver),

    listClinicLetterheadVersions: a
      .query()
      .returns(a.json())
      .authorization((allow) => [
        allow.groups(['Doctor', 'Receptionist', 'Pharmacist']),
      ])
      .handler(sharedLambdaResolver),

    setClinicInventoryAccess: a
      .mutation()
      .arguments({
        clinicId: a.string().required(),
        inventoryEnabled: a.boolean().required(),
      })
      .returns(a.json())
      .authorization((allow) => [allow.group('PlatformAdmin')])
      .handler(sharedLambdaResolver),

    manageClinicPermit: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(sharedLambdaResolver),

    saveDoctorProfileAndClinic: a
      .mutation()
      .arguments({ payloadJson: a.json().required() })
      .returns(a.json())
      .authorization((allow) => [allow.group('Doctor')])
      .handler(sharedLambdaResolver),
  })
  .authorization((allow) => [allow.resource(clinicalOpsHandler)]);

export type Schema = ClientSchema<typeof schema>;

export const data = defineData({
  schema,
  authorizationModes: {
    defaultAuthorizationMode: 'userPool',
  },
});
