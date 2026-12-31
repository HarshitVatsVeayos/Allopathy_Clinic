# VEAYOS Allopathy ClinicalOS — Workflow & Dashboard Migration Plan

> **Status:** **Approved Plan** — Waiting for `C1` instruction to begin implementation.  
> **Scope Rules:**
> - `design/derma/*.png` is a **layout and workflow reference only**. Never edit the Derma project or connect to its cloud resources.
> - **Visual Tokens:** Colours, typography, spacing, and radii strictly follow [variables.css](../design/variables.css), [veayos_colors.dart](../lib/core/theme/veayos_colors.dart), and the **A2 teal accent rule** (`--veayos-teal-700` `#0B7A73` for light `textAccent`/`actionAccent`, `--veayos-dark-teal-400` `#2CBFB2` for dark accents, and `--veayos-color-text-on-brand` `#FFFFFF` light / `#E8EEF6` dark on brand/nav surfaces; **Light theme is the default**, preserving the Light/Dark toggle).
> - **Explicit Exclusions:** No branches (strict single-clinic `clinicId` isolation), no Body Atlas, no clinical Photos tab/uploads, no skin/dermatology fields, no procedures tab/CSV, no copying `ref-only-consultation.png` or `ref-only-finalised-summary.png` (**keep Allopathy's existing Consultation & Review screens**), no invented ICD-10 or diagnosis codes, no SNS/SES messaging, and all raw Amplify models remain `__ServerOnly__`.

---

## 1. Current Baseline vs Approved Target Architecture

| Area | Current Allopathy Implementation | Approved Target (`design/derma/` Layout + Allopathy Scope) |
| --- | --- | --- |
| **PlatformAdmin (`VEAYOS`)** | Single `/admin` screen; creates Cognito users with `Permanent: true` and `MessageAction: 'SUPPRESS'`. | Three focused admin sections (`admin-01..03`): **(1) Onboard Doctor & Staff** (Cognito built-in invite email + `Resend invitation`, **temporary password NEVER shown**), **(2) Starter Presets CSV** (**Medicines**, **Document Templates**, and **Diagnosis + Codes** strictly from uploaded CSV — no procedures, no Body Atlas), **(3) Access & Recovery** (Billing status, `Suspend & sign out all sessions`, `Emergency Recovery — Change Doctor Login Email`, Masked Audit Log, PITR status). |
| **First-Account Bootstrap** | Out-of-band seed setup; `login_screen.dart` throws on `NEW_PASSWORD_REQUIRED`. | One-time `bootstrap_platform_admin.mjs` script for `VEAYOS` + full Cognito `confirmSignInWithNewPassword` flow in `AmplifyService` & `LoginScreen`. |
| **Clinic Doctor Shell** | Role opens `/queue`; `/admin` & `/analytics` are top-level nav items; no `Dashboard` or `MY SETTINGS`. | `Doctor` opens `/dashboard`; left nav groups **Clinical Workspace** (`Dashboard`, `Queue`, `Patients`, `Vitals`, `Care`, `Lab`, `Pharmacy`, `Billing`, `Docs`, `Print Rx`) plus bottom **`MY SETTINGS`** (`Clinic & GST Settings`, `Letterhead & A4`, `Profile & Clinic`, `Staff & Audit`, `Login & Security`). Light theme default. |
| **Queue Ownership Modes** | Single queue flow without clinic mode flag. | Server-stored `Clinic.queueOwnershipMode`: **`ReceptionLed`** (default) or **`DoctorLed`**. **Doctor-led does NOT lock out Receptionist**: Doctor can handle everything alone, and a logged-in Receptionist can still manage queue, vitals, billing, and `/print-rx`. |
| **Doctor Dashboards (6 Layouts)** | Flat counts & IST date summary in `analytics_screen.dart`. | `/dashboard` (`dash-00..06`) with **6 selectable layouts**, **Weekly / Monthly / Quarterly** IST switcher, and server-computed integer-paise KPIs + charts persisted per Doctor (`Staff.dashboardLayout`). |
| **Clinic Letterhead** | Programmatic text header (`Clinic.name`, `address`, `phone`, `opdTimings`, `letterheadText`). | `MY SETTINGS -> Letterhead & A4` (`letterhead-01..02`, **Doctor-only** upload/margins/approve): PNG/JPEG (`<= 5 MB`) in private S3, A4 safe writing margins, opacity preview overlay, version history + atomic `Approve template`. **Signed documents/Rxs pin and retain the exact letterhead version active at signing.** |
| **Front-Desk `/print-rx`** | Receptionist cannot print signed Rxs. | Dedicated `/print-rx` (`print-01..02`) for **`Doctor` & `Receptionist`**: **signed, non-superseded Rxs only**, **zero `VisitPrivateNote`**, on the pinned signing letterhead, with **every print/view logged in `AuditLog`**. |

---

## 2. PlatformAdmin (`VEAYOS`), First-Account Setup & Email Quota

### 2.1 First-Account (Root PlatformAdmin) Bootstrap
- **Self sign-up remains OFF** (`allowAdminCreateUserOnly: true` in [amplify/backend.ts](../amplify/backend.ts)).
- Initial `PlatformAdmin` bootstrap uses `amplify/scripts/bootstrap_platform_admin.mjs` (CLI outside app with `--profile`), verifying/creating one `PlatformAdmin` user (`custom:clinicId = 'VEAYOS'`, `custom:staffId = randomUUID()`).
- `AmplifyService.signIn()` & `LoginScreen` handle Cognito `AuthSignInStep.confirmSignInWithNewPassword`: users invited via email with a temporary password complete an inline **"Set permanent password"** step (`Amplify.Auth.confirmSignIn`) on first sign-in.

### 2.2 Doctor & Staff Onboarding via Cognito Built-In Invitation Email (`admin-01`)
- **Fields (`Onboard a Doctor`):**
  - Doctor display name, Clinic name, Doctor login email, Contact phone (stored only; no SMS), Medical Reg No. (mandatory for Allopathy Doctors), `Clinic ID` (with `Suggest` helper, rejecting `VEAYOS`), Consult fee (`₹`), GST Rate (`%`).
- **Invitation Email & Password Privacy (`5b`):**
  - Do **not** generate/return/display temporary passwords in PlatformAdmin UI, GraphQL responses, or logs, and do **not** use AWS SES or SNS.
  - Lambda calls Cognito `AdminCreateUserCommand` **without** `MessageAction: 'SUPPRESS'` and with `DesiredDeliveryMediums: ['EMAIL']`, letting Cognito generate and email the one-time temporary password directly to the invited user (`UserStatus: FORCE_CHANGE_PASSWORD`).
  - **`Resend invitation` button** in `Provisioned Workspaces` / `Staff`: calls `resendStaffInvitation(staffId)` -> Cognito `AdminCreateUserCommand` with `MessageAction: 'RESEND'`, `DesiredDeliveryMediums: ['EMAIL']` (only allowed while Cognito status is `FORCE_CHANGE_PASSWORD`; returns a clear `ValidationError` if the user has already signed in and set a password).
- **Cognito Built-In Default Email Limit (`COGNITO_DEFAULT`):**
  - **Daily limit:** **50 emails per day per AWS account** (shared across invitations, `RESEND`, forgot-password, and verification emails in the account).
  - **Reset schedule:** Resets daily at **09:00 UTC** (**14:30 IST**).
  - Above 50 emails/day requires configuring Amazon SES (`DEVELOPER`), which remains disabled per B0 / zero-SES rule unless explicitly requested later.

### 2.3 Starter Presets CSV Import (`Presets` — Ref `admin-02` Bottom Half Only)
- **Strict Exclusions:** Zero Body Atlas, zero dermatology procedures, zero invented diagnosis/ICD-10 codes.
- **CSV Tabs (`publishClinicPresets`, `PlatformAdmin` only):**
  1. **Medicines (`Medicine` table):** `genericName,brandName,drugClass,form,strength,unit`.
  2. **Document Templates (`DocumentTemplate` table):** `docType,name,titleText,bodyTemplate` (`MedicalCertificate`, `FitnessCertificate`, `ReferralLetter`).
  3. **Diagnoses & Codes (`Clinic.diagnosisPresetsJson`):** `code,name` — stored verbatim for that clinic and surfaced cleanly inside Consultation Diagnosis / ICD-10 search (`Icd10Catalog`) **strictly matching uploaded rows and never inventing codes**. Stored on `Clinic` (`a.json()`, capped safely within DynamoDB item bounds) so no extra paid DynamoDB table is needed beyond `ClinicLetterhead`.
- **`Validate CSV`** parses and verifies columns/row syntax client-side + server-side before **`Publish configuration`** writes atomically and logs `ConfigPublished` (`AuditLog`).

### 2.4 Access, Suspension & Emergency Email Recovery (`Access` — Ref `admin-03`)
- **Subscription & Suspend (`setClinicAccessStatus`):**
  - Updates `Clinic.billingStatus` (`Paid`, `Trial`, `Overdue`, `Suspended`) + reason/ref.
  - **`Suspend & sign out all sessions`:** Sets `Clinic.isActive = false`, `billingStatus = 'Suspended'`, runs Cognito `AdminUserGlobalSignOutCommand` + `AdminDisableUserCommand` for active clinic staff, and Lambda `resolveCaller()` immediately rejects every request for suspended clinics (`ForbiddenError`). Re-activating re-enables users cleanly.
- **Emergency Recovery — Change Doctor Login Email (`recoverDoctorLoginEmail`):**
  - Updates Doctor email on Cognito (`AdminUpdateUserAttributesCommand`: `email` + `email_verified: true`, keeping immutable `custom:clinicId` & `custom:staffId`), runs `AdminUserGlobalSignOutCommand`, updates `Staff.email`, and records `AuditLog` (`EmailRecovered`, masked emails only; never logs passwords/Aadhaar/OTP).

---

## 3. Reception-Led vs Doctor-Led Workflow Modes

- **Server setting:** `Clinic.queueOwnershipMode` (`'ReceptionLed' | 'DoctorLed'`, default `'ReceptionLed'`), switched via `setClinicQueueMode` (**Clinic `Doctor` only**).
- **Non-locking Receptionist Rule (Decision #1):**
  - `DoctorLed` mode means the clinic can operate solo (`Doctor` handles registration, check-in, queue, vitals, consultation, printing, and billing directly without depending on front-desk steps).
  - **Logged-in `Receptionist` users are NEVER locked out** in either mode: a `Receptionist` retains full permission for Patients (intake/consent), Appointments/Queue management, Vitals, Lab orders (status only), Billing/Receipts/Refunds, and `/print-rx`.
  - Queue header & Front-Desk Handoff dashboard display the active clinic ownership badge (`Reception-led ownership` or `Doctor-led ownership`).

---

## 4. Six Doctor Dashboards (`/dashboard` — Ref `dash-00` to `dash-06`)

Strictly `Doctor`-only (own `clinicId` only, Light theme default using [variables.css](../design/variables.css) + `#0B7A73` teal accent):
- **Header Controls:** Period pills **`Weekly` | `Monthly` | `Quarterly`** (IST windows, `*` marks partial current weekday/period) + **`Layout`** modal (`Choose Dashboard Layout`, `dash-00`) persisted per Doctor via `updateDoctorPreferences` (`Staff.dashboardLayout`, `Staff.dashboardPeriod`).
- **Top KPI Row (All 6 Layouts):** `Today's patients` (distinct IST count), `Total patients` (clinic count), `Total revenue` (net integer paise `collectedPaise - refundedPaise` via `formatPaise`).
- **6 Layouts:**
  1. `practice_overview` — **Practice Overview** (`dash-01`): `Patient visits (<Period>)` teal chart + day/bucket chips + `Today's queue (N)`.
  2. `front_desk_handoff` — **Front-Desk Handoff** (`dash-02`): 3 live queue buckets (`Waiting`, `In consultation`, `Done`) + visits trend chart + `Queue ownership` line.
  3. `consult_focus` — **Consult Focus** (`dash-03`): Highlighted `IN CONSULTATION` active card (1-click resume `/consult/:patientId`) + visits trend chart.
  4. `collections_desk` — **Collections Desk** (`dash-04`): `Net collections (<Period>)` teal bar chart + `Latest receipts` (paid `RC-...` vs red `-₹...` `RF-...` refunds, all server integer paise).
  5. `quarterly_review` — **Quarterly Review** (`dash-05`): `Collections by period (* = partial current period)` bar chart + `Visits trend` chart.
  6. `compact_day_list` — **Compact Day List** (`dash-06`): Full-width compact `Today's queue` list below the 3 KPI cards.

---

## 5. Clinic Letterhead & `/print-rx` (`letterhead-01..02`, `print-01..02`)

### 5.1 Versioned Clinic Letterhead (`MY SETTINGS -> Letterhead & A4`)
- **Strict Doctor-Only Management (Decision #3):** **Only the clinic `Doctor`** can upload PNG/JPEG (`<= 5 MB`), adjust A4 margins (`headerMm`, `footerMm`, `leftMm`, `rightMm`), preview (`A4 Overlay Preview` with `0%..100%` opacity slider), and **`Approve template`**. `PlatformAdmin`, `Receptionist`, and `Pharmacist` cannot create, edit, or approve clinic letterheads.
- **S3 + DynamoDB Storage:**
  - Reuses existing private S3 bucket (`BUCKET_LAB_REPORTS`, AES256, BlockPublicAccess ON, Versioning OFF) at `clinics/<clinicId>/letterheads/v<version>-<uuid>.<ext>` via pre-signed PUT/GET URLs.
  - New `__ServerOnly__` table **`ClinicLetterhead`** (`id`, `clinicId`, `version`, `status`: `'Draft' | 'Approved' | 'Archived'`, `fileName`, `contentType`, `byteSize`, `imageS3Key`, `headerMm`, `footerMm`, `leftMm`, `rightMm`, `uploadedById`, `approvedById`, `approvedAt`, timestamps).
  - Approving version `vN` atomically updates `vN` -> `'Approved'` and any previous `'Approved'` row -> `'Archived'` inside a single `TransactWriteCommand`.

### 5.2 Pinned Letterhead Versioning on Signed Records (Decision #3)
- When `signVisit`, `signPrescription`, or `signClinicalDocument` runs, the server looks up the clinic's currently `'Approved'` `ClinicLetterhead` (if present) and writes **`letterheadId` + `letterheadVersion`** onto the signed `Visit`, `Prescription`, and `ClinicalDocument` records.
- Even if a Doctor later approves `v13`, reprinting an older `Signed` Rx or Certificate from `v12` fetches the exact pinned **`v12`** `ClinicLetterhead` record (`GetCommand(id: letterheadId)` + its original margins & S3 image). Records signed when no image was approved (`letterheadId == null`) continue using Allopathy's programmatic header.

### 5.3 Dedicated `/print-rx` for Doctor & Receptionist (Decision #2)
- Server query **`getPrintableRxBundle(visitId | prescriptionId)`** + audit mutation **`recordPrintRxAudit(prescriptionId)`**:
  - Allowed roles: **`Doctor` and `Receptionist`** (own `clinicId` ONLY; `Pharmacist` & `PlatformAdmin` denied; cross-clinic & signed-out denied).
  - **Enforces `Signed` & non-`Superseded` only:** Rejects `Draft` or `Superseded` `Visit`/`Prescription` records (`ValidationError`).
  - **Zero Private Notes:** Reads only `Visit`, `Patient`, `Diagnosis`, `Prescription`, pinned `ClinicLetterhead`, and `Clinic` — **`VisitPrivateNote` is never queried or returned**.
  - **Audit Trail:** Writes zero-PII `AuditLog` (`PrintRxViewed` / `PrintRxPrinted`, `resourceId: prescriptionId`) on every load and print/PDF action.
  - Supports existing A4 & A5 + EN/HI/MR human-reviewed Devanagari instructions and offline programmatic fallback cleanly (`ref-only-*` consultation layouts are still never copied).

---

## 6. Data Migration Plan (Zero Clinical Data Loss)

| Target | Changes / New Resource | Migration & Integrity Guarantees |
| --- | --- | --- |
| **`Clinic` (existing)** | Optional `queueOwnershipMode`, `billingStatus`, `defaultDashboardLayout`, `diagnosisPresetsJson` | Idempotent script backfills existing clinics (`clinic-a`, `clinic-b`, `sai10361`) to `queueOwnershipMode='ReceptionLed'`, `billingStatus='Paid'`, `defaultDashboardLayout='practice_overview'`. Existing `opdTimings`, fees, GSTIN preserved. |
| **`Staff` (existing)** | Optional `dashboardLayout`, `dashboardPeriod`, `cognitoInviteStatus` | Backfills active `Doctor` rows to `dashboardLayout='practice_overview'`, `dashboardPeriod='Weekly'`. |
| **`Visit`, `Prescription`, `ClinicalDocument` (existing)** | Optional `letterheadId`, `letterheadVersion` | Additive optional fields only (`null` for pre-existing signed docs -> keeps programmatic letterhead cleanly). |
| **`ClinicLetterhead` (NEW `__ServerOnly__` table)** | Versioned letterhead & margin entity (**PITR enabled**) | Starts with `0` rows; added to `amplifyDynamoDbTables` PITR loop (`33/33` -> `34/34`). |
| **Clinical & Financial Tables** | Zero destructive changes | Zero patient/clinical/financial rows deleted; pre/post row counts and integer-paise sums verified 100% identical. |

---

## 7. Server-Side Permissions Matrix (`clinicalOpsHandler` + `__ServerOnly__`)

Suspended clinics (`Clinic.isActive === false` or `billingStatus === 'Suspended'`) are rejected for all non-`PlatformAdmin` callers inside `resolveCaller()`.

| Operation / Resource | `PlatformAdmin` (`VEAYOS`) | Clinic `Doctor` | `Receptionist` | `Pharmacist` | Cross-Clinic / Signed-Out |
| --- | --- | --- | --- | --- | --- |
| `onboardClinicDoctor`, `resendStaffInvitation`, `publishClinicPresets`, `setClinicAccessStatus`, `recoverDoctorLoginEmail` | **Allow** (all clinics, non-PII) | **Deny** | **Deny** | **Deny** | **Deny** |
| `createClinicStaff` (`MessageAction` invite email), `updateClinicStaff`, `listAllClinics`, `createOrUpdateClinic`, `listClinicAuditLogs` | **Allow** (all clinics, masked emails) | **Allow** (own `clinicId` only) | **Deny** | **Deny** | **Deny** |
| `getDoctorDashboardData`, `updateDoctorPreferences`, `setClinicQueueMode`, `getClinicReports` | Aggregate KPIs only (`getClinicReports` zero PII, no diagnoses) | **Allow** (own `clinicId` only) | **Deny** | **Deny** | **Deny** |
| `saveClinicLetterhead`, `getLetterheadUploadUrl`, `approveClinicLetterhead` | **Deny** | **Allow** (own `clinicId` only) | **Deny** | **Deny** | **Deny** |
| `getClinicLetterheadForPrint` (approved/pinned read) | **Deny** | **Allow** | **Allow** | **Deny** | **Deny** |
| `getPrintableRxBundle` & `recordPrintRxAudit` | **Deny** | **Allow** (`Signed`, non-`Superseded`, no notes) | **Allow** (`Signed`, non-`Superseded`, no notes) | **Deny** | **Deny** |
| `QueueEntry`, `Appointment`, `Vitals`, `Billing`, `Patients` | **Deny** | **Allow** (own `clinicId`) | **Allow** in both `ReceptionLed` & `DoctorLed` (Vitals & Demographics only; no Notes/Dx) | Billing + Masked Patients only | **Deny** |
| `VisitPrivateNote`, Consultation signing, `LabResult`, Chronic/Vaccines, Certificates | **Deny** | **Allow** (own `clinicId`) | **Deny** | Signed Rx queue only | **Deny** |

---

## 8. Approved New AWS Resource & Cost

- **Approved New Table:** **1** new DynamoDB table **`ClinicLetterhead`** (on-demand + **PITR enabled** automatically via `amplify/backend.ts`, updating total PITR tables from `33/33` to `34/34`). Estimated incremental cost (`ap-south-1`): **$0.00 to < $0.50/month** at sandbox/clinic scale.
- **Reused AWS Resources (`$0` new service setup):**
  - Existing S3 bucket `veayosLabReports` (`clinics/<clinicId>/letterheads/`, S3 Versioning OFF, AES256 + BlockPublicAccess ON; `~$0.01/mo` per 0.5 GB).
  - Existing Cognito User Pool using **built-in default email (`COGNITO_DEFAULT`)** — **no SES, no SNS**, subject to AWS's **50 emails/day per AWS account** limit (resets `09:00 UTC`).
  - Existing AppSync API & `clinicalOpsHandler` Lambda.

---

## 9. C1–C4 Execution Checklist (Ready When You Say `C1`)

- **C1 (Backend, Schema, Cognito & Migration Dry-Run):** Add `Clinic`/`Staff`/`Visit`/`Prescription`/`ClinicalDocument` additive fields + `__ServerOnly__` `ClinicLetterhead`, Cognito built-in invitation + `RESEND` + `confirmSignInWithNewPassword` support, suspension gate in `resolveCaller`, dashboard/mode/letterhead/preset/print-rx operations, unit/security tests, and `--dry-run` migration output.
- **C2 (PlatformAdmin 3-Tab Workspace + Bootstrap Script):** `bootstrap_platform_admin.mjs`, Cognito `NEW_PASSWORD_REQUIRED` UI on `LoginScreen`, PlatformAdmin tabs (`Onboard doctor` + `Resend invitation`, 3-tab CSV `Presets` without Body Atlas/procedures, `Access` suspend/global-sign-out/recovery + Audit Log/PITR).
- **C3 (Doctor 6 Dashboards, Queue Modes & `MY SETTINGS` Sidebar):** Left nav with `MY SETTINGS`, `/dashboard` (`dash-00..06`, `Weekly`/`Monthly`/`Quarterly`), Queue `Reception-led`/`Doctor-led` indicator & toggle (keeping Receptionist unlocked), preserving Allopathy's Consultation & Light theme (`#0B7A73` teal accent).
- **C4 (`MY SETTINGS -> Letterhead & A4`, `/print-rx`, Deploy & Live Verification):** PNG/JPEG upload, A4 margin box + opacity preview overlay, atomic approve, pinned signing letterhead versioning in A4/A5 PDFs, `/print-rx` (`Signed` non-superseded only, zero notes, audited), `ampx sandbox --once` (`34/34` PITR), migration `--apply` with pre/post count & paise parity check, local + live verification suites across all 4 roles, and commit/push.
