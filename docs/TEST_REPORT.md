# VEAYOS Allopathy ClinicalOS — Comprehensive Verification & Security Audit Report

> **Date:** 31 December 2026  
> **Environment:** Testing AWS Amplify Gen 2 Sandbox (`ap-south-1`), Flutter Web/Widget test harness, synthetic `[TEST]` data only (zero real patient PHI, zero credentials or secrets).  
> **Scope Intentionally Skipped / Not Built:** **B5** (SMS & WhatsApp reminders), **B6** (Patient app), **B8** (Teleconsultation video visits), **B9** (AI voice/visit summary + licensed drug interaction/duplicate/child dose DB).

---

## 1. Executive Summary

| Verification Layer | Command / Suite | Result | Details |
| --- | --- | --- | --- |
| **Backend TypeScript Check** | `npm --prefix amplify run typecheck` | **PASS (`0` errors)** | `tsc --noEmit` exited with code `0`. |
| **Backend Unit & Security Tests** | `npm --prefix amplify test` | **PASS (`52/52`)** | All 14 `node --test` suites passed (`0` failed, `0` skipped). |
| **Flutter Static Analysis** | `flutter analyze` | **PASS (`0` issues)** | `No issues found! (ran in 23.8s)`. |
| **Flutter Unit, Widget & Responsive Matrix** | `flutter test -r expanded` | **PASS (`68/68`)** | All 18 test files passed, including Light + Dark theme × `1440×900`, `1366×768`, `390×844` phone sweep (`0` overflows). |
| **Deployed Sandbox Penetration Audit** | `node amplify\tests\live_security_penetration.mjs` | **PASS (`98/98`)** | 4 roles + Signed-out, zero Nurse, zero Branch table, cross-clinic IDOR, `__ServerOnly__` probes. |
| **Deployed Sandbox 8-Item Demo Checklist** | `node amplify\tests\live_demo_e2e_verify.mjs` | **PASS (`8/8` steps)** | Sequential patient-to-billing-to-audit verification against live AppSync/DynamoDB/S3. |
| **Deployed Sandbox Regression Suites (All 14)** | `node amplify\tests\live_*.mjs` | **PASS (`14/14` suites)** | Total across all 16 live scripts: **553/553 assertions passed, 0 failed**. |
| **DynamoDB PITR Backup & Live Restore** | `node amplify\scripts\test_backup_restore.mjs` | **PASS (`34/34` PITR + Restore `ACTIVE`)** | Restored `Patient-ae2srcdrcrhrrafpgaxlvlyazy-NONE` -> `veayos-pitr-restore-test-1798743060419` (`RETAINED` pending user removal approval). |

---

## 2. Backend & Flutter Local Test Results

### 2.1 Backend Typecheck & Unit Suites (`52/52` Passed)
Ran `npm --prefix amplify run typecheck` (`0` errors) and `npm --prefix amplify test` across all 14 suites in `amplify/package.json`:
- `negative_security.test.ts` (signed-out denial, clinic isolation, role boundaries, immutability, allergy warning, atomic dispensing, IST queue, integer paise billing)
- `lab_security.test.ts` & `lab_partner_import_security.test.ts`
- `pharmacy_security.test.ts` & `purchase_security.test.ts` (including concurrent dispense & concurrent purchase return race protection)
- `phase1_gaps_security.test.ts`, `chronic_vaccine_security.test.ts`, `document_security.test.ts`, `analytics_security.test.ts`
- `onboarding_security.test.ts`, `queue_modes_print_security.test.ts`, `doctor_dashboard_security.test.ts`
- `letterhead_security.test.ts` (zero Nurse group & zero Branch model check, PNG/JPG magic bytes, letterhead version pinning)
- `settings_addon_security.test.ts` (`inventoryEnabled` default `false`, auto-learned medicines, permit soft-delete, 0-medicine Printable Rx)

### 2.2 Flutter Analysis, Widget Tests & Responsive/Theme Audit (`68/68` Passed)
Ran `flutter analyze` (`0` issues) and `flutter test -r expanded` (`68/68` passed) across all 18 files in `test/`:
- **Responsive & Theme Sweep (`test/responsive_theme_sweep_test.dart`):**
  - Audited `LoginScreen` + 13 `AppShell` routes (`Dashboard`, `Queue`, `Patients`, `Consultation`, `PrintRx`, `Records`, `Lab`, `Pharmacy`, `Letterhead`, `ProfileClinic`, `Permits`, `Security`, `PlatformOnboard`) across **Light (`VeayosTheme.light()`)** & **Dark (`VeayosTheme.dark()`)** at **`1440×900`**, **`1366×768`** (asserting `CollapsedAiTab` 48px AI rail collapse on Consultation), and **`390×844` (phone)** with drawer + bottom navigation bar.
  - **Responsive Fixes Verified During Sweep:** During initial `390×844` phone sweep runs, layout overflows were detected on `QueueScreen` (`lib/features/queue/presentation/queue_screen.dart`), `QueueAppointmentsPanel` (`lib/features/queue/presentation/queue_appointments_panel.dart`), `PlatformAdminScreen` (`lib/features/admin/presentation/platform_admin_screen.dart`), `PlatformOnboardPanel` (`lib/features/admin/presentation/platform_onboard_panel.dart`), and narrow constrained `VeayosButton` labels (`lib/core/widgets/veayos_button.dart`). Replaced fixed horizontal `Row`s with responsive `LayoutBuilder` stacks and `Flexible` label ellipsis; re-ran `dart format`, `flutter analyze`, and full `flutter test -r expanded` to confirm **68/68 pass with 0 overflows**.

---

## 3. Deployed Sandbox 8-Item Demo Checklist (`8/8` Steps Passed)

Executed sequentially in `ap-south-1` via `amplify/tests/live_demo_e2e_verify.mjs`:
1. **Demo Step 1 — Patient Onboarding:** Created patient with DPDP consent, Allergy, ChronicCondition, and PastHistory.
2. **Demo Step 2 — Appointment & Queue:** Rescheduled appointment, checked into IST queue token, transitioned to `InConsult`.
3. **Demo Step 3 — Vitals:** Recorded vitals (`auto-BMI=25.6`).
4. **Demo Step 4 — Consultation & Signing:** Signed consultation with mandatory allergy override reason; verified Receptionist and Pharmacist blocked from `VisitPrivateNote`.
5. **Demo Step 5 — Lab:** Doctor ordered test, uploaded real PDF bytes to private S3 pre-signed URL, recorded `HbA1c` flagged `High` against entered bounds.
6. **Demo Step 6 — Pharmacy:** Created FEFO `StockBatch` and recorded atomic partial dispense (`4/6`).
7. **Demo Step 7 — Billing:** Verified server-computed integer paise totals, GST, UPI UTR + Cash receipt (`duePaise=0`).
8. **Demo Step 8 — Reports & Compliance:** Verified aggregate clinic reports (`billedPaise=3930001`), DynamoDB PITR (`34/34`), and zero-PII `AuditLog` (`4934` entries).

---

## 4. Permission, Role, Branch & Clinic Isolation Matrix (`553/553` Live Checks Passed)

### 4.1 Targeted Security Penetration (`live_security_penetration.mjs`: `98/98` Passed)

| Security Boundary Tested | Probes Run | Result | Key Observed Proof |
| --- | --- | --- | --- |
| **4-Role & Zero-Nurse Check** | Cognito group list + `Nurse` staff creation rejection | **PASS** | UserPool contains strictly `Doctor`, `Pharmacist`, `PlatformAdmin`, `Receptionist` (zero `Nurse`); `Nurse` staff creation rejected. |
| **Zero-Branch Enforcement** | DynamoDB `ListTables` + legacy `listClinicBranches` GraphQL query | **PASS** | `0` `Branch-*` DynamoDB tables exist in `ap-south-1`; `listClinicBranches` rejected cleanly. |
| **`__ServerOnly__` Raw AppSync Models** | Direct `listPatients`, `listVisits`, `listPrescriptions`, `listVisitPrivateNotes`, `listBills`, `listAuditLogs` tested across Signed-out + all 4 Cognito roles (`30` probes) | **PASS (`30/30`)** | Every caller (including `PlatformAdmin` & `Doctor`) rejected by AppSync `@auth` `__ServerOnly__` rules. |
| **Cross-Clinic Isolation (`clinic-a` vs `clinic-b`)** | Doctor/Receptionist/Pharmacist IDOR probes across Patient read/update, Allergy write, Visit read/sign, Document sign, Queue token, Queue mode, Analytics, Staff, AuditLog | **PASS (`13/13`)** | All cross-clinic reads and mutations blocked server-side via immutable `custom:clinicId`. |
| **`PlatformAdmin` Zero-Patient-Data** | Denied all patient/clinical/visit/lab/pharmacy/bill/print/dashboard operations; aggregate `getClinicReports` omits `commonDiagnoses` | **PASS** | Blocked on 9 clinical operations; `commonDiagnoses=0` verified on aggregate totals. |
| **`Receptionist` Escalation & Stripping** | Blocked from Allergies, History, Consultation, Sign, Lab results/import, Stock, Docs, Letterhead, Permits, Profile, AuditLog, Backup, Inventory toggle; Print Rx strips `diagnosisText` & excludes private notes | **PASS** | `Print Rx` returns signed finalised documents with `diagnosisText=""` and zero private note text. |
| **`Pharmacist` DPDP Masking & Boundaries** | Sees full name/UHID with masked phone/address/ABHA (`phone=••••••1001, address=••••••`); blocked from Patient create, Queue, Vitals, Consultation, Lab order, Docs, AuditLog, Backups, Queue mode | **PASS** | Masking & mutation denials enforced server-side. |
| **`Doctor` Boundaries** | Blocked from `getBackupStatus`, `suggestClinicId`, `listProvisionedWorkspaces`, `setClinicInventoryAccess`, `createStockBatchRecord`, `recordPurchaseEntry` | **PASS (`6/6`)** | PlatformAdmin-only and Pharmacist-only write operations strictly denied to Doctor. |

### 4.2 Full Live Sandbox Suite Breakdown (`16/16` Suites Passed, `0` Failed)

| Script | Scope | Observed Result |
| --- | --- | --- |
| `live_security_penetration.mjs` | Role, `__ServerOnly__`, zero-Nurse, zero-Branch & cross-clinic IDOR matrix | **98/98 passed** |
| `live_demo_e2e_verify.mjs` | 8-item end-to-end clinical demo checklist | **8/8 steps passed** |
| `live_sandbox_verify.mjs` | Core RBAC, DPDP masking, consultations, prescriptions, FEFO dispense, billing, vitals | **110/110 passed** |
| `live_phase1_gaps_verify.mjs` | Phase 1 clinic profile, staff disable, reports, reschedule/cancel, PITR check (`34/34`) | **49/49 passed** |
| `live_lab_verify.mjs` | Lab orders, private S3 upload/GET, entered-bound flagging, cross-clinic & role guards | **8/8 checks passed** |
| `live_pharmacy_verify.mjs` | Pharmacy FEFO batch, expired rejection, partial dispense, live concurrency & v2 block | **7/7 checks passed** |
| `live_purchase_verify.mjs` | Suppliers, purchase entries/returns, concurrent return safety, audit log | **28/28 passed** |
| `live_chronic_vaccine_verify.mjs` | Diabetes/BP trends, overdue IST check, Doctor-approved vaccine schedule | **44/44 passed** |
| `live_document_verify.mjs` | Templates, non-private visit prefill, Doctor signing & atomic v2 corrections | **32/32 passed** |
| `live_analytics_verify.mjs` | Zero-PII clinic analytics, Doctor-only `commonDiagnoses`, cross-clinic isolation | **28/28 passed** |
| `live_lab_partner_verify.mjs` | Replaceable `TEST_CSV_V1` partner auto-match, hold queue, zero invented ranges | **5/5 checks passed** |
| `live_onboarding_verify.mjs` | Two sequential PlatformAdmin clinic onboardings, idempotency, presets, suspend/recover | **37/37 passed** |
| `live_queue_modes_verify.mjs` | `ReceptionLed`/`DoctorLed` mode switching, queue preservation, `/print-rx` RBAC | **32/32 passed** |
| `live_dashboard_verify.mjs` | 6 Doctor dashboards, integer paise metrics, Quarterly review, remembered preference | **14/14 passed** |
| `live_b11_letterhead_verify.mjs` | S3 letterhead upload, magic bytes, margins, single Approved versioning & pinned reprints | **28/28 passed** |
| `live_c5_verify.mjs` | Inventory add-on gating (`inventoryEnabled=false`), permits soft-delete, auto-learned Rx, 0-med Print Rx | **25/25 passed** |

---

## 5. DynamoDB PITR Backup & Restore Verification

Executed live via `node amplify\scripts\test_backup_restore.mjs` against `ap-south-1`:
- **PITR Status Across Sandbox Tables:** **34/34** app model tables (`*-ae2srcdrcrhrrafpgaxlvlyazy-NONE`) confirmed `PointInTimeRecoveryStatus = ENABLED`. Zero `Branch-*` tables found.
- **Restore Operation:** `RestoreTableToPointInTimeCommand` (`UseLatestRestorableTime: true`, `BillingModeOverride: 'PAY_PER_REQUEST'`).
- **Source Table:** `Patient-ae2srcdrcrhrrafpgaxlvlyazy-NONE` (`167` live rows at start of restore).
- **Restored Separate Test Table:** `veayos-pitr-restore-test-1798743060419` (ARN masked: `arn:aws:dynamodb:ap-south-1:****:table/veayos-pitr-restore-test-1798743060419`).
- **Status & Timing:** Reached `ACTIVE` in **218.6 seconds**.
- **Row Count Verification:** `152` restored rows vs `167` live rows — expected DynamoDB `LatestRestorableDateTime` continuous-backup watermark (~1–5 min prior to the 15 synthetic patients just inserted by the preceding live test suites).
- **Cleanup State:** **`RETAINED PENDING USER APPROVAL`** — table was NOT deleted automatically.

---

## 6. Features Intentionally Skipped / Not Built

The following roadmap items were explicitly skipped per scope requirements and are **Not Built**:
1. **B5 — Communication:** Outbound SMS & WhatsApp appointment/follow-up reminders.
2. **B6 — Patient App:** Patient-facing self-booking, prescriptions, reports, and online payment portal.
3. **B8 — Teleconsultation:** Video visit rooms and India Telemedicine Guidelines workflow.
4. **B9 — AI & Licensed Clinical DB:** AI voice-note transcription/visit summary generation and licensed drug interaction, duplicate medicine, or pediatric dose checking (`ConsultationAiRail` renders disabled with explicit explanation).

---

## 7. Explicitly NOT Tested (Manual / External Boundaries)

1. **Physical Printer Spooling & OS Print Dialog:** A4/A5 PDF bytes, clinic letterhead compositing, Devanagari font rendering (`NotoSansDevanagari`), and exclusion of private notes were verified in automated unit tests and live S3 preprint bundle checks; launching an OS/browser printer dialog to physical hardware was not executed.
2. **Interactive Browser Cognito MFA & Password Challenge Walkthrough:** Password/TOTP screens and `NEW_PASSWORD_REQUIRED` transitions were verified in Flutter widget tests (`test/onboarding_platform_admin_test.dart`); scanning a live QR code in an authenticator app in Chrome was not executed manually.
3. **Manual Interactive Browser Smoke Test After Final 390px Responsive Fix:** `QueueScreen`, `QueueAppointmentsPanel`, `PlatformAdminScreen`, `PlatformOnboardPanel`, and `VeayosButton` responsive edits were verified across `68/68` headless Flutter widget/responsive tests in Light/Dark at `1440`/`1366`/`390`px; clicking through a live running Chrome instance post-fix was not separately launched.
4. **Unbuilt / Paid Services:** Live SMS OTP (`AWS SNS`), live transactional email quotas (`AWS SES`), live ABDM Sandbox APIs (`FakeAbhaSandboxAdapter` only; zero ABHA support claimed), AWS Backup Vault, and S3 Object Versioning remain unprovisioned/untested pending approval.
