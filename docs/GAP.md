# VEAYOS Allopathy ClinicalOS — Feature Gap Assessment (`docs/FEATURES.pdf` vs Code)

> **Audit & Post-Fix Basis:** `docs/FEATURES.pdf` (dated 29 December 2026) evaluated against `amplify/`, `lib/`, and `test/` after completing all Phase 1 fixes that do not introduce new paid AWS/third-party services.  
> **Rule Applied:** Any feature/screen without a working, tested server operation is marked **Partial** or **Missing**. Raw Amplify models remain `__ServerOnly__`.

---

## Phase 1: Run a Clinic from Registration to Payment

| Feature Group | Item (`docs/FEATURES.pdf`) | Status | Proof (Files & Tests) |
| --- | --- | --- | --- |
| **Login and roles** | Mobile OTP | **Missing** | Email + password only in `amplify/auth/resource.ts` and `lib/features/auth/presentation/login_screen.dart`. Cognito OTP Lambdas and AWS SNS SMS (paid + India TRAI DLT registration) await explicit user approval. |
| | Admin, Doctor, Receptionist, Nurse access (+ Pharmacist) | **Done** | Cognito groups & immutable `custom:clinicId` in `amplify/auth/resource.ts`, `amplify/functions/clinical-ops/handler.ts`, `lib/core/router/app_router.dart`; verified across all 5 roles in `amplify/tests/live_sandbox_verify.mjs` & `test/pharmacy_test.dart`. |
| | Audit log | **Done** | Server-written `AuditLog` in `amplify/functions/clinical-ops/dynamo_handler.ts`, read-only viewer in `dynamo_admin.ts` (`listClinicAuditLogs`) & `lib/features/admin/presentation/admin_audit_panel.dart`; verified in `live_sandbox_verify.mjs` & `live_demo_e2e_verify.mjs`. |
| **Admin** | Clinic profile | **Done** | `createOrUpdateClinic`, `listAllClinics`, `getClinicSettings` (`branchName`, `address`, `phone`, `gstin`, `letterheadText`), clickable clinic prefill chips in `lib/features/admin/presentation/admin_screen.dart`; verified in `live_phase1_gaps_verify.mjs`. |
| | Staff accounts | **Done** | Create/edit staff, Cognito user/group management, and active `Enable`/`Disable` toggle (`updateClinicStaff` with `isActive` + Cognito `AdminEnableUser`/`AdminDisableUser`) in `dynamo_admin.ts` & `admin_screen.dart`; verified in `live_phase1_gaps_verify.mjs` & `test/phase1_gaps_test.dart`. |
| | Timings | **Done** | `Clinic.opdTimings` in `amplify/data/models_ops.ts`, `dynamo_admin.ts`, `admin_screen.dart`, and Rx letterhead in `lib/features/consultation/data/rx_pdf_builder.dart`; verified in `live_phase1_gaps_verify.mjs` & `test/phase1_gaps_test.dart`. |
| | Fees | **Done** | Integer paise `defaultConsultFeePaise` + configurable `gstRatePct` in `models_ops.ts`, `dynamo_admin.ts`, `dynamo_billing.ts`, and `admin_screen.dart`; verified in `live_sandbox_verify.mjs`. |
| | Basic revenue & visit reports | **Done** | Server-aggregated zero-PII/PHI `getClinicReports` (visits, queue, billed/GST/collected/cash/UPI/refunds/due in integer paise, IST date filters) in `amplify/functions/clinical-ops/dynamo_reports.ts` + `report_math.ts` & `admin_reports_panel.dart`; verified in `phase1_gaps_security.test.ts`, `live_phase1_gaps_verify.mjs`, `live_demo_e2e_verify.mjs`, `test/phase1_gaps_test.dart`. |
| **Patients** | Registration, unique ID (`uhid`), search | **Done** | Case-insensitive per-clinic unique `uhid` check in `dynamo_records.ts` + `validation.ts`, search, `emergencyContact`, and `Edit Demographics` flow in `patients_screen.dart` / `patient_onboarding_card.dart`; verified in `phase1_gaps_security.test.ts` & `live_phase1_gaps_verify.mjs`. |
| | Allergies | **Done** | `addAllergyRecord` (`Doctor`/`Nurse` only) in `dynamo_records.ts`, `patients_screen.dart`, `patient_history_panel.dart`, `consultation_left_rail.dart`; verified in `live_sandbox_verify.mjs`. |
| | Chronic conditions, current medicines, family history | **Done** | `addChronicConditionRecord`, `addCurrentMedicineRecord`, `addFamilyHistoryRecord`, `getPatientClinicalHistory` in `dynamo_a4.ts`, `patient_history_panel.dart`; verified in `live_sandbox_verify.mjs`. |
| | Past history | **Done** | `PastHistory` `__ServerOnly__` model + `addPastHistoryRecord` (`Doctor`/`Nurse`) in `models_clinical.ts` & `dynamo_a4.ts`, plus `Visit.historyNotes` persisted in `dynamo_consult.ts` & `consultation_repository.dart`, UI in `patient_history_panel.dart`; verified in `live_phase1_gaps_verify.mjs` & `test/phase1_gaps_test.dart`. |
| | Consent (DPDP) | **Done** | Mandatory `consentAccepted` enforced in `dynamo_records.ts` & `validation.ts` stamping server `dpdpConsentAt`; DPDP consent checkbox required in `patient_onboarding_card.dart`; verified in `phase1_gaps_security.test.ts`, `live_sandbox_verify.mjs`, `live_phase1_gaps_verify.mjs`, `test/phase1_gaps_test.dart`. |
| | Visit timeline | **Done** | Interactive `Visit Timeline` in `patient_history_panel.dart` & `ConsultationLeftRail` opening `patient_visit_detail_dialog.dart` via `getConsultationBundle` (excludes Doctor `privateNote` from Nurses); verified in `test/phase1_gaps_test.dart` & `live_demo_e2e_verify.mjs`. |
| **Appointments and queue** | Booking & walk-ins | **Done** | `createAppointmentRecord`, `listClinicAppointments`, `createQueueToken` (IST duplicate prevention) in `dynamo_a4.ts`, `dynamo_handler.ts`, `queue_screen.dart`; verified in `live_sandbox_verify.mjs`. |
| | Reschedule & cancel | **Done** | `rescheduleAppointment` & `cancelAppointment` (`Receptionist`/`Doctor`), hardened `createQueueToken` (blocks cancelled appointments, transitions `Scheduled` -> `CheckedIn`) in `dynamo_a4.ts`, `dynamo_handler.ts`, and `queue_appointments_panel.dart`; verified in `live_phase1_gaps_verify.mjs`, `live_demo_e2e_verify.mjs`, `test/phase1_gaps_test.dart`. |
| | Tokens & live queue | **Done** | IST midnight reset (`formatIstDate`), `Waiting`/`InConsult`/`Done`/`NoShow` transitions in `dynamo_handler.ts`, `dynamo_a4.ts`, `queue_screen.dart`; verified in `live_sandbox_verify.mjs`. |
| | Follow-up date | **Done** | Appointment `Follow-up` toggle in `queue_screen.dart` + consultation `followUpDate` persisted in `dynamo_consult.ts` and printed in `lib/features/consultation/data/rx_pdf_builder.dart`. |
| **Vitals** | BP, pulse, temp, SpO2, weight, height, BMI, blood sugar | **Done** | `recordVitalsRecord` (server-calculated BMI), `getVitalsHistory` in `dynamo_a4.ts`, `vitals_screen.dart` (with Random/Fasting/PP sugar + `VeayosTrendChart`); verified in `live_sandbox_verify.mjs`. |
| **Consultation** | Complaints, examination, diagnosis with ICD-10, templates, notes, advice | **Done** | Structured/Free-text modes, vitals, provided ICD-10 search, Doctor-only `VisitPrivateNote`, templates (`savePrescriptionTemplate`), `historyNotes` + `examinationNotes` persistence, offline encrypted draft sync, immutable `Signed` visits + `createVisitCorrection`; verified in `test/consultation_test.dart`, `live_sandbox_verify.mjs`, `live_phase1_gaps_verify.mjs`. |
| **Prescription** | Generic & brand medicine list, dose, freq, duration, favourites, allergy warning, PDF & print | **Done** | `listClinicMedicines` + labelled `[TEST]` catalog, doctor favourites, 9-field grid (`consultation_rx_section.dart`), `Penicillin`->`Amoxicillin` allergy check (`validation.ts`, `dynamo_handler.ts`), A4/A5 EN/HI/MR Devanagari PDF with `opdTimings` excluding private notes (`rx_pdf_builder.dart`, `test/review_pdf_billing_test.dart`, `test/phase1_gaps_test.dart`, `live_sandbox_verify.mjs`). *(Physical printer spooling not verified offline.)* |
| **Billing** | Consultation & service bills, cash & UPI, receipts, refunds, dues | **Done** | Server-computed integer paise breakdown + authoritative clinic GST in `dynamo_billing.ts`, part payments (`Cash`/`UPI` with UTR), refunds with mandatory reason, Receipt PDF (`receipt_pdf_builder.dart`), Pharmacy dispense bill link (`billing_screen.dart`); verified in `live_sandbox_verify.mjs` & `test/review_pdf_billing_test.dart`. |
| **Privacy and safety** | Role-based access & encrypted data | **Done** | `__ServerOnly__` raw models, Cognito group + `clinicalOpsHandler` `clinicId`/role enforcement, DPDP masking, DynamoDB AWS-owned AES-256 + S3 AES256 + BlockPublicAccess + `AmplifyEncryptedKvStore`; verified in `live_sandbox_verify.mjs`, `live_lab_verify.mjs`, `live_pharmacy_verify.mjs`. |
| | Backups | **Partial (PITR Verified; Paid S3/Vault Unenabled)** | Fixed `amplify/backend.ts` to configure `pointInTimeRecoverySpecification` via `cfnResources.amplifyDynamoDbTables`; live `getBackupStatus` (`DescribeContinuousBackups`) confirms **27/27 DynamoDB app model tables PITR `ENABLED`** in `ap-south-1` (`live_phase1_gaps_verify.mjs`, `live_demo_e2e_verify.mjs`, `admin_reports_panel.dart`). Paid S3 object versioning & AWS Backup Vault await user approval. |

---

## Phase 2: Expand the Clinic

| Feature Group | Item (`docs/FEATURES.pdf`) | Status | Proof (Files & Tests) & Exact Gaps |
| --- | --- | --- | --- |
| **Prescription safety** | Drug interaction, duplicate medicine & child dose checks (licensed DB) | **Missing** | Intentionally omitted until a licensed medical database is integrated (`allergy_checker.dart` checks allergies only from a labelled `TEST` list). |
| **Lab** | Test orders, report upload, result trends, abnormal flags | **Done** | `dynamo_lab.ts`, `lab_validation.ts`, `lab_screen.dart`, `consultation_lab_panel.dart`, pre-signed private S3 PDF/JPEG/PNG upload/viewer, entered-bound flags (`NotSpecified`/`Low`/`Normal`/`High`/`Critical`), `VeayosTrendChart`; verified in `lab_security.test.ts` (`5`), `live_lab_verify.mjs` (`8/8`), `lab_test.dart`. |
| **Pharmacy & inventory** | Stock, batch, expiry, low-stock alerts, dispensing, suppliers, purchases | **Done** | Atomic FEFO `StockBatch`, expiry & low-stock alerts, audit-logged adjustments, atomic `Dispense`, and billing link (`dynamo_pharmacy.ts`, `pharmacy_screen.dart`), plus Supplier master, Purchase Entries (creating/adding batches in one `TransactWriteCommand`), Purchase Returns, and zero-PII `AuditLog` (`dynamo_purchases.ts`, `dynamo_purchase_returns.ts`, `purchase_validation.ts`, `pharmacy_purchases_panel.dart`); verified in `pharmacy_security.test.ts`, `purchase_security.test.ts`, `live_pharmacy_verify.mjs` (`7/7`), `live_purchase_verify.mjs` (`32/32`), `pharmacy_test.dart`, and `purchase_test.dart`. |
| **Chronic & preventive care** | Diabetes & BP follow-ups, vaccination schedule | **Missing** | No dedicated longitudinal chronic-care tracker or immunization schedule module exists. |
| **Documents** | Medical & fitness certificates, referral letters | **Missing** | Only Rx PDF (`rx_pdf_builder.dart`) and Receipt PDF (`receipt_pdf_builder.dart`) exist. |
| **Communication** | SMS & WhatsApp reminders with patient consent | **Missing** | No outbound SMS/WhatsApp reminder scheduler or provider integration. |
| **Patient app** | Booking, prescriptions, reports, payments | **Missing** | Staff/clinic client only; no patient-facing app or Cognito patient pool. |
| **Teleconsultation** | Video visits (India Telemedicine Guidelines) | **Missing** | No video visit session or telemedicine consent/workflow. |
| **Integrations** | ABHA/ABDM, lab machines or partner labs | **Missing** | Optional unverified `abhaNumber` string stored & DPDP-masked on `Patient`; no ABDM/FHIR or HL7/LIS connector. |
| **Growth** | Multiple branches, advanced analytics | **Missing** | Single `custom:clinicId` per staff member; no multi-branch switching or advanced analytics. |
| **AI** | Voice notes & visit summaries reviewed by doctor | **Missing** | `ConsultationAiRail` (`lib/features/consultation/presentation/consultation_ai_rail.dart`) shows explicit disabled state with no external AI service wired. |

---

## Demo Checklist (Items 1–8)

Verified sequentially end-to-end against the deployed `ap-south-1` sandbox in `amplify/tests/live_demo_e2e_verify.mjs` (`ALL 8 DEMO CHECKLIST STEPS PASSED END-TO-END`).
