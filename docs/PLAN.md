<!--
  File: docs/PLAN.md
  Purpose: Master architecture, screen, data model, permission, and scope plan for VEAYOS Allopathy ClinicalOS.
  Sources of truth:
    - WHAT to build: docs/Features.pdf
    - HOW it looks: design/variables.css -> design/consultation-light.html & consultation-dark.html -> design/handoff-spec.md -> design/VEAYOS-Allopathy-brochure.pdf
-->

# VEAYOS Allopathy ClinicalOS — Implementation Plan

## 1. Source of Truth & Scope

- **Clients:** Flutter (Android, iOS, Windows, macOS) — Bundle ID: `com.veayos.allopathy`
- **Backend:** AWS Amplify Gen 2 (TypeScript) in `amplify/` in this repo (monorepo), `ap-south-1` (isolated testing environment; zero connection to any Derma resources)
- **Architecture:** `lib/core/` and `lib/features/<name>/{data,domain,presentation}/`, Riverpod, `go_router`, screens use repositories only (never AWS directly)
- **First Build Scope:**
  1. All **Foundation** features from `docs/Features.pdf` (Login & roles + audit log, Patient record, Reception & queue, Vitals, Consultation, Prescription, Billing)
  2. **Lab** (test orders, report upload, result trends, abnormal flags)
  3. **Pharmacy & inventory** (stock, batch & expiry, low-stock alerts, dispensing linked to prescription)
  4. All **8 Demo Checklist** items from `docs/Features.pdf` Section 5
- **Later Scope:** Everything else in `docs/Features.pdf`, `design/handoff-spec.md`, and the brochure (marked **[Later]** below).

---

## 2. Conflicts Found Across Design & Docs

| # | Area | Conflict | Winning Decision |
| --- | --- | --- | --- |
| 1 | **Medicine AI & Dictate Rx** | `consultation-light.html`, `handoff-spec.md`, and the brochure show a 326px Medicine AI rail (Interaction alert, Renal eGFR check, Pregnancy safety, AI reference) and a `Dictate Rx` button. `Features.pdf` puts AI summaries in **Later** and licensed drug-interaction/child-dose DB in **Next** (outside First Build). | **Later** (`Features.pdf` decides WHAT to build). First Build includes only the **Foundation Allergy Warning** (Demo #4). |
| 2 | **Demo checklist scope** | `handoff-spec.md` references a **12-point** checklist (including ABHA, WhatsApp, Patient App, Telehealth). `Features.pdf` Section 5 defines an **8-item** demo checklist. | **8-item checklist** from `Features.pdf` is First Build; extra items are **Later**. |
| 3 | **ABHA / ABDM** | `handoff-spec.md` Screen 1 and `consultation-light.html` show ABHA linking/display. `Features.pdf` puts ABHA in **Later** and warns not to claim support without certification. | Store optional `abhaNumber` text field (DPDP-masked, never logged) in First Build; live ABDM/ABHA sync is **Later**. |
| 4 | **Offline-first vs Low-bandwidth** | Brochure & `handoff-spec.md` require full AES-256 local vault and offline signing/dispensing/billing. `Features.pdf` only specifies low-bandwidth mobile-friendly screens. | First Build targets AWS Amplify Gen 2 online with clean connectivity indicator; full offline vault/queue sync is **Later**. |
| 5 | **Shell & Rail dimensions** | `variables.css` & consultation HTML use `nav: 76px`, `topbar: 64px`, `patient-rail: 286px`, `ai-rail: 326px`, `commit-bar: 68px`. `handoff-spec.md` lists `72px / 56px / 280px / 320px / 64px`. | **`variables.css` & consultation HTML win** (`76 / 64 / 286 / 326 / 68`). |
| 6 | **Connection Bar vs Topbar Pill** | `handoff-spec.md` specifies a 40px persistent Connection bar under the top bar. Consultation HTML puts a status pill (`Synced · all features live`) inside the 64px top bar. | **Consultation HTML wins** (status pill in top bar, styled with `--veayos-color-state-*` tokens from `variables.css`). |
| 7 | **Left rail card order** | `handoff-spec.md` & brochure p.6 order: Complaint -> Earlier visits -> Allergies -> Current medicines. Consultation HTML order: Allergies -> Complaint -> Current medicines -> Earlier visits. | **Consultation HTML wins** (`Recorded allergies` at top). |
| 8 | **Light theme colours** | `consultation-light.html` uses `#F4F7FB` canvas, `#E6ECF4` borders, `#C0392F` red, `#9A6B00` amber, `#8294AC` tertiary. `variables.css` defines `#F6F8FB`, `#DEE5EE`, `#B3261E`, `#8A5A00`, `#6B7D96`, and solid `#04215A` nav vs HTML gradient. | **`variables.css` wins** for all colour tokens. |
| 9 | **Teal accent & pill buttons** | Brochure uses `#119E95` for text and pill buttons everywhere. `variables.css` & `handoff-spec.md` use AA-safe `#0D8A82` (`teal/700`) and reserve pill radius for CTAs/chips. | **`variables.css` wins** (`#0D8A82`). |
| 10 | **Multilingual Rx** | Brochure & `handoff-spec.md` require English, Hindi, Marathi A4/A5 prints. `Features.pdf` lists Hindi/regional languages under India checks. | **English-only Rx** in First Build (with `Noto Sans Devanagari` bundled for future use); Hindi/Marathi translated Rx is **Later**. |
| 11 | **Login method** | `Features.pdf` lists **Mobile OTP** under Foundation Login. | **Email + password (Cognito)** in First Build; **Mobile OTP** is **Later**. One clinic and one doctor per clinic in First Build (no clinic selector). |

---

## 3. Screen List (Fields & Buttons)

> **Global Chrome (all authenticated screens):**
> - **Left Nav Rail (`76px`):** Logo (`V`), `Queue`, `Patients`, `Consult`, `Rx`, `Lab`, `Pharmacy`, `Billing`, `Admin/Audit`, `[Later] Reports`, `Settings` (theme toggle Light/Dark, sign out).
> - **Top Bar (`64px`):** Clinic name + branch, active staff name + role badge, global search (`Search patient, UHID or phone` / `Cmd+K`), connectivity pill, theme toggle.

### Phase 1 — First Build Screens

#### S1. Login (`lib/features/auth/presentation/`)
- **Fields:** Email address, Password.
- **Buttons:** `Sign In`, `Forgot Password`.
- **Note:** Single clinic and single doctor per clinic in First Build (no clinic selector). Mobile OTP login is **[Later]**.

#### S2. Patient Registration & Search (`lib/features/patients/presentation/`)
- **Fields:** Search bar (name, UHID, phone), Full Name (required), Age / Date of Birth (required), Sex (`Male`, `Female`, `Other`), Phone number (required, 10-digit), Address / City, Emergency contact, Optional ABHA number (14-digit, masked for Pharmacist), Consent checkbox (DPDP notice acknowledged).
- **Sub-sections (Doctor only — hidden/blocked for Receptionist):**
  - **Allergies:** Allergen name, Type (`Drug`, `Food`, `Other`), Severity (`Mild`, `Moderate`, `Severe`), Reaction notes, Noted date.
  - **Chronic Conditions:** Condition name, Diagnosed year/date, Status (`Active`, `Controlled`, `Resolved`), Notes.
  - **Current Medicines:** Medicine name, Dose, Frequency, Started date.
  - **Family History:** Relation, Condition, Notes.
- **Buttons:** `Search`, `New Patient`, `Save Patient`, `Add Allergy` (Doctor), `Add Condition` (Doctor), `Add Current Medicine` (Doctor), `Add Family History` (Doctor), `Book Token`, `Open Timeline` (Doctor).

#### S3. Reception, Appointments & Live Queue Board (`lib/features/queue/presentation/`)
- **Fields:** Filter by Doctor, Filter by Status (`Waiting`, `In Consultation`, `Done`, `No-Show`), Date picker (default today in **IST / `Asia/Kolkata`**), Walk-in / Appointment toggle, Patient selector, Doctor selector, Slot time (for appointment), Chief complaint / reason for visit.
- **Queue Rules:** Server blocks duplicate active queue entries (`Waiting` or `InConsult`) for the same patient on the same IST `queueDate`.
- **Queue Card Display:** Token number (`Roboto Mono`), Patient name (full name/age/UHID), Doctor name, Status chip, Wait time.
- **Buttons:** `Book Appointment`, `Register Walk-in & Issue Token`, `Check In`, `Call Next`, `Start Consultation` (Doctor), `Record Vitals` (Doctor/Receptionist), `Mark No-Show`, `Complete`, `Schedule Follow-up`.

#### S4. Vitals Entry & Trends (`lib/features/vitals/presentation/`)
- **Fields:** Systolic BP (`mmHg`), Diastolic BP (`mmHg`), Pulse (`bpm`), Temperature (`°F` or `°C`), SpO2 (`%`), Weight (`kg`), Height (`cm`), BMI (auto-calculated, read-only), Blood Sugar (`mg/dL`, type: `Random` / `Fasting` / `PP`), Recorded at timestamp, Notes.
- **Display:** Historical vitals trend chart/table with out-of-range flags.
- **Buttons:** `Save Vitals`, `View Trend Chart`, `Back to Queue` / `Open Consultation`.

#### S5. Patient Longitudinal Timeline (`lib/features/patients/presentation/`)
- **Fields / Filters:** Filter by Type (`All`, `Visits`, `Vitals`, `Prescriptions`, `Labs`, `Bills`), Search within timeline.
- **Display:** Chronological cards showing Visit date, Doctor, Diagnosis, Prescriptions, Lab results, and `Compare with Today` view.
- **Buttons:** `Compare with Current Visit`, `View Rx PDF`, `View Lab Report`, `Start Follow-up Visit`.

#### S6. Consultation Workspace (`lib/features/consultation/presentation/`)
- **Patient Header (`72px`):** Avatar initials, Name, Age/Sex, UHID, Allergy chip(s), Phone, Optional ABHA, Last visit date, Latest vitals summary (Pharmacist sees full name, age, UHID; phone, address, ABHA masked).
- **Left Rail (`286px`):** 1. Recorded Allergies (pinned), 2. Current Complaint, 3. Current Medicines, 4. Earlier Visits (clickable to compare).
- **Centre Column — Tabs (`Complaints`, `History`, `Examination`, `Assessment`, `Prescription`) + `Structured / Free text` toggle:**
  - **Allergy Alert Banner:** Shown automatically when an allergy matches a prescribed medicine (by medicine name, generic name, or `drugClass` from a labelled TEST list).
  - **Complaints:** Chief complaint, Onset, Duration, Severity, Aggravated by, Relieved by, Free-text narrative.
  - **History:** Linked Allergies, Chronic Conditions, Current Medicines, Family History, Past illness/surgery notes.
  - **Examination:** Vitals summary (editable/linked), Systemic findings (multi-line), Template picker.
  - **Assessment:** Provisional/Final Diagnosis text, ICD-10 code search/picker (from static/reviewed dataset—never invented), Investigations advised, Follow-up date, Advice/diet/lifestyle instructions, **Private Note** (stored in separate Doctor-only `VisitPrivateNote` model; visibly badged `Never printed on the prescription`).
- **Commit Bar (`68px`):** Autosave/sync status (`Draft saved HH:MM`), `Discard`, `Save Draft`, `Save Correction Version` (if already signed; supersedes old `Visit` and old `Prescription`), `Sign & Print`.

#### S7. Prescription Composer, Review & Print/PDF (`lib/features/prescription/presentation/`)
- **Fields:**
  - Medicine search (from `Medicine` master: generic, brand, `drugClass`), Dose, Route, Frequency (e.g., `1-0-1`), Timing with meals (`Before food`, `After food`, `Empty stomach`), Duration (days), Quantity, Special instructions.
  - Doctor's Favourite Prescriptions / `PrescriptionTemplate` selector.
  - Follow-up date, General advice (English-only in First Build).
- **Safety:** Real-time **Allergy Warning Banner** when prescribed medicine, generic, or `drugClass` matches a recorded patient `Allergy` (using a labelled TEST list, e.g., `Penicillin` class warns for `Amoxicillin`). Checked on the **server at signing**; `allergyOverrideReason` is **required** to sign with a match.
- **Review & Print View:** Clinic letterhead, Doctor name + Registration number + Digital signature/seal, Patient demographics, Diagnosis (non-private), Medicine table, Advice, Follow-up date. **Private notes strictly excluded.**
- **Buttons:** `Add Medicine`, `Save as Template / Favourite`, `Apply Template`, `Acknowledge Allergy Warning (Reason Required)`, `Remove Line`, `Sign & Lock Rx`, `Print A4/A5`, `Export PDF`.

#### S8. Lab Orders, Report Upload & Trends (`lib/features/lab/presentation/`)
- **Order Fields:** Patient/Visit link, Test name, Category (`Pathology`, `Radiology`, `Other`), Priority (`Routine`, `Urgent`), Clinical notes.
- **Result Entry / Upload Fields:** Result value (numeric or text), Unit, Reference range (entered from lab report—never invented), Abnormal flag (`Normal`, `Low`, `High`, `Critical`), Report file upload (PDF/Image to S3), Result date, Lab notes.
- **Display:** Result trend table/chart for numeric tests over time; abnormal flags highlighted.
- **Buttons:** `Order Lab Test`, `Upload Report`, `Enter Result`, `Mark Completed`, `View Trend`, `Open Report File`.

#### S9. Pharmacy Stock, Batches & Dispensing (`lib/features/pharmacy/presentation/`)
- **Tab 1 — Dispense Queue (linked to `Signed` Prescriptions only; `Superseded` prescriptions blocked):**
  - **Fields:** Prescription lookup / queue, Medicine line items (showing prescribed qty, already dispensed qty, remaining qty), Batch selector (FEFO — earliest non-expired batch first; expired batches blocked), Quantity to dispense (supports partial dispensing, never more than remaining prescribed qty), Unit price (paise), Notes.
  - **Buttons:** `Load Pending Rx`, `Select Batch`, `Dispense & Reduce Stock`, `Send to Billing`.
- **Tab 2 — Inventory & Batches:**
  - **Fields:** Medicine search, Batch number, Expiry date, Quantity on hand, Low-stock threshold, Purchase price (paise), MRP / Selling price (paise), Supplier name.
  - **Display:** Low-stock alert badges, Expiring-soon / Expired badges.
  - **Buttons:** `Add Stock Batch`, `Adjust Stock` (with reason), `Filter Low Stock`, `Filter Expiring Soon`.

#### S10. Billing, Payments, Refunds & Dues (`lib/features/billing/presentation/`)
- **Fields:** Patient & Visit/Dispense link, Line items (One default consultation fee + Lab charges + Pharmacy items + Custom service line items; description, qty, unit price in paise, discount in paise, configurable GST % with default `0`), Server-calculated Total, Paid, Refunded, and Due amounts (all integer paise).
- **Payment / Refund Fields:** Payment mode (`Cash`, `UPI`), Reference/UTR number (for UPI), Amount (paise), Refund amount (paise), Refund reason.
- **Buttons:** `Create Bill`, `Add Custom Line Item`, `Record Payment`, `Issue Refund`, `Print Receipt / Invoice`, `Export Receipt PDF`, `Filter Pending Dues`.

#### S11. Admin: VEAYOS Platform Admin & Clinic Admin (Doctor) (`lib/features/admin/presentation/`)
- **Role Scope:** `PlatformAdmin` is a **VEAYOS employee** (`custom:clinicId = VEAYOS`) who onboards clinics, branches, Doctors/staff, reads platform Audit Logs & PITR backups — **never patient clinical data**. Clinic Admin powers (own clinic settings, branches, own clinic staff, own clinic audit log, billing) belong directly to **`Doctor`** (no separate clinic Admin login).
- **Tab 1 — Clinics, Branches & Staff Management:**
  - **Clinic Fields:** Clinic ID, Clinic name, Branch, Address, Phone, GSTIN, Default consultation fee (paise), Letterhead header/footer text, Active status.
  - **Doctor / Staff Fields:** Target Clinic, Staff Name, Email, Mobile, Role (`Doctor`, `Receptionist`, `Pharmacist`, or `PlatformAdmin` for VEAYOS operators), Medical Registration Number (required for Doctors), Temporary Password, Active status.
  - **Buttons:** `Save Clinic`, `Register Doctor / Staff`, `Update Doctor / Staff`, `Enable / Disable Staff`.
- **Tab 2 — Audit Log Viewer:**
  - **Fields / Filters:** Date range, Actor (Staff), Role, Action (`CREATE`, `UPDATE`, `SIGN`, `VIEW`, `DISPENSE`, `REFUND`, `ACCESS_DENIED`), Resource type.
  - **Display:** Timestamp, Actor, Role, Action, Resource ID, Outcome (`Allowed` / `Denied`), Summary (no PII/PHI logged).
  - **Buttons:** `Apply Filters`, `Refresh`.

### Phase 2+ — Later Screens `[Later]`
- **[Later]** Medicine AI Rail & Drug Interaction / Renal / Pregnancy / Child Dose DB checks
- **[Later]** Voice Dictation (`Dictate Rx`) & AI Visit Summaries
- **[Later]** Multilingual Hindi/Marathi translated Rx advice presets
- **[Later]** Chronic & Preventive Care (Diabetes/HTN trackers, Vaccination schedules)
- **[Later]** Certificates & Referrals (Medical, Fitness, Referral letters)
- **[Later]** Reports & Multi-branch BI (Revenue, Common diagnoses, Consultant fee splits)
- **[Later]** ABHA / ABDM live creation, linking & FHIR sharing
- **[Later]** Telehealth video consultation
- **[Later]** Patient Care App, Clinic QR booking, SMS/WhatsApp reminders
- **[Later]** Full AES-256 offline encrypted vault & conflict sync

---

## 4. Data Model (23 Core Entities)

Every entity is scoped by `clinicId` and includes `createdAt` and `updatedAt` timestamps. All money fields are **integer paise** (`int`), and **the server calculates all totals**. PHI/PII is never written to logs.

| # | Entity | Key Fields | Notes / Clinical Safety |
| --- | --- | --- | --- |
| 1 | `Clinic` | `id`, `name`, `branchName`, `address`, `phone`, `gstin`, `defaultConsultFeePaise`, `letterheadText`, `isActive` | Single clinic + single doctor per clinic in First Build. |
| 2 | `Staff` | `id`, `clinicId`, `authUserId`, `name`, `email`, `phone`, `role` (`PlatformAdmin\|Doctor\|Receptionist\|Pharmacist`), `regNumber`, `isActive` | Email + password (Cognito) in First Build; `regNumber` required for `Doctor` Rx signing. |
| 3 | `Patient` | `id`, `clinicId`, `uhid`, `name`, `dob`, `ageYears`, `sex`, `phone`, `address`, `emergencyContact`, `abhaNumber` (optional), `dpdpConsentAt` | `Pharmacist` sees full name, age, UHID; phone, address, ABHA are masked. |
| 4 | `Allergy` | `id`, `clinicId`, `patientId`, `allergen`, `type` (`Drug\|Food\|Other`), `severity` (`Mild\|Moderate\|Severe`), `reaction`, `notedDate`, `recordedById` | Added by `Doctor` only; pinned in Consultation; drives Rx allergy warning. |
| 5 | `ChronicCondition` | `id`, `clinicId`, `patientId`, `conditionName`, `diagnosedDate`, `status` (`Active\|Controlled\|Resolved`), `notes` | Added by `Doctor` only. |
| 6 | `FamilyHistory` | `id`, `clinicId`, `patientId`, `relation`, `condition`, `notes` | Added by `Doctor` only. |
| 7 | `CurrentMedicine` | `id`, `clinicId`, `patientId`, `medicineName`, `dose`, `frequency`, `startedDate`, `isActive` | Added by `Doctor` only; shown in Consultation Left Rail. |
| 8 | `Appointment` | `id`, `clinicId`, `patientId`, `doctorId`, `scheduledAt`, `slotMinutes`, `reason`, `status` (`Scheduled\|CheckedIn\|Cancelled\|Completed`) | Links to `QueueEntry` on check-in. |
| 9 | `QueueEntry` | `id`, `clinicId`, `patientId`, `doctorId`, `appointmentId` (optional), `tokenNumber`, `queueDate`, `status` (`Waiting\|InConsult\|Done\|NoShow`), `checkedInAt` | **No duplicate active entries** per patient per `queueDate`; `queueDate` resets in **IST** (`Asia/Kolkata`). |
| 10 | `Visit` | `id`, `clinicId`, `patientId`, `doctorId`, `queueEntryId` (optional), `version`, `parentVisitId` (optional), `status` (`Draft\|Signed\|Superseded`), `noteMode` (`Structured\|FreeText`), `chiefComplaint`, `onset`, `duration`, `severity`, `aggravatingFactors`, `relievingFactors`, `examinationNotes`, `advice`, `followUpDate`, `signedAt`, `signedById` | **Signed visits cannot be edited.** Corrections create a new `Visit` (`version + 1`, `parentVisitId`) and supersede the old `Prescription`. |
| 11 | `VisitPrivateNote` | `id`, `clinicId`, `visitId`, `doctorId`, `noteText` | **Separate Doctor-only model.** Never readable by non-Doctors; never included in prints/PDFs/exports. |
| 12 | `Vitals` | `id`, `clinicId`, `patientId`, `visitId` (optional), `recordedById`, `bpSystolic`, `bpDiastolic`, `pulseBpm`, `tempF`, `spo2Pct`, `weightKg`, `heightCm`, `bmi`, `bloodSugarMgDl`, `sugarType` (`Random\|Fasting\|PP`), `recordedAt` | Supports longitudinal trend view. |
| 13 | `Diagnosis` | `id`, `clinicId`, `visitId`, `description`, `icd10Code` (optional), `type` (`Provisional\|Final`) | ICD-10 only from reviewed list; never invented. |
| 14 | `Medicine` | `id`, `clinicId`, `genericName`, `brandName`, `drugClass`, `form`, `strength`, `unit`, `isActive` | `drugClass` used with labelled **TEST** list for allergy matching (e.g., `Penicillin` class -> `Amoxicillin`). |
| 15 | `Prescription` | `id`, `clinicId`, `visitId`, `patientId`, `doctorId`, `status` (`Draft\|Signed\|Superseded`), `dispenseStatus` (`Pending\|Partial\|Dispensed`), `signedAt`, `allergyOverrideReason` (optional), `items[]` (`medicineId`, `medicineName`, `genericName`, `drugClass`, `dose`, `route`, `frequency`, `mealTiming`, `durationDays`, `quantity`, `dispensedQuantity`, `instructions`) | Server checks allergies at signing (`allergyOverrideReason` required if matched). Corrected visit marks old Rx `Superseded`; **superseded Rx cannot be dispensed**. |
| 16 | `PrescriptionTemplate` | `id`, `clinicId`, `doctorId`, `name`, `isFavourite`, `advice`, `items[]` (`medicineId`, `medicineName`, `dose`, `route`, `frequency`, `mealTiming`, `durationDays`, `quantity`, `instructions`) | Doctor's favourites & templates. |
| 17 | `LabOrder` | `id`, `clinicId`, `visitId`, `patientId`, `orderedById`, `testName`, `category`, `priority` (`Routine\|Urgent`), `notes`, `status` (`Ordered\|SampleCollected\|Completed\|Cancelled`) | Created from Consultation or Lab screen. |
| 18 | `LabResult` | `id`, `clinicId`, `labOrderId`, `patientId`, `testName`, `valueText`, `valueNumeric` (optional), `unit`, `referenceRange`, `abnormalFlag` (`Normal\|Low\|High\|Critical`), `reportS3Key` (optional), `resultDate`, `uploadedById` | Reference range comes from lab report; never invented. |
| 19 | `StockBatch` | `id`, `clinicId`, `medicineId`, `batchNumber`, `expiryDate`, `quantityOnHand`, `lowStockThreshold`, `mrpPaise`, `purchasePricePaise`, `supplierName` | Drives low-stock & expiry alerts; prices in integer paise. |
| 20 | `Dispense` | `id`, `clinicId`, `prescriptionId`, `patientId`, `pharmacistId`, `dispensedAt`, `isPartial`, `items[]` (`medicineId`, `stockBatchId`, `quantityDispensed`, `unitPricePaise`) | Server-side **atomic** stock reduction: never below `0`, never expired batches, never > prescribed remaining, partial dispensing recorded. |
| 21 | `Bill` | `id`, `clinicId`, `patientId`, `visitId` (optional), `dispenseId` (optional), `billNumber`, `items[]` (`description`, `category`, `qty`, `unitPricePaise`, `discountPaise`, `gstPct`), `totalPaise`, `paidPaise`, `refundedPaise`, `duePaise`, `status` (`Unpaid\|Partial\|Paid\|Refunded`) | All money in integer paise; **server calculates all totals**; default GST `0` (configurable). |
| 22 | `Payment` | `id`, `clinicId`, `billId`, `patientId`, `type` (`Payment\|Refund`), `mode` (`Cash\|UPI`), `amountPaise`, `referenceNumber` (optional), `reason` (for refund), `recordedById`, `recordedAt` | Server updates `Bill.paidPaise`, `refundedPaise`, `duePaise`. |
| 23 | `AuditLog` | `id`, `clinicId`, `actorId`, `actorRole`, `action`, `resourceType`, `resourceId`, `outcome` (`Allowed\|Denied`), `summary`, `timestamp` | Append-only; **never stores PII/PHI/tokens**. |

---

## 5. Permission Table (Server-Enforced)

> **Why:** Every permission below MUST be enforced on the server (Amplify Gen 2 authorization / AppSync / Lambda) to comply with DPDP privacy rules and prevent unauthorized clinical, prescribing, dispensing, or financial actions. UI hiding alone is never sufficient.
> **4 Roles Only (`PlatformAdmin`, `Doctor`, `Receptionist`, `Pharmacist`):** `PlatformAdmin` (`custom:clinicId = VEAYOS`) onboards clinics & staff across VEAYOS, reads audit logs & PITR backups — **with zero access to patient or clinical data**. Clinic Admin powers belong directly to `Doctor` (own clinic only). `Nurse` and standalone clinic `Admin` roles are removed.
> **DPDP Identity Masking:** `Pharmacist` sees **full name, age, and UHID** (to avoid wrong-patient errors); **phone, address, and ABHA are masked**.

| Resource / Action | PlatformAdmin (VEAYOS) | Doctor (Clinic + Admin) | Receptionist | Pharmacist |
| --- | --- | --- | --- | --- |
| **Clinic & Staff Management** | Full (all clinics) | Own clinic only | Read clinic settings | Read clinic settings |
| **Audit Log & Backups (PITR)** | All clinics + PITR backups | Own clinic Audit Log (no PITR API) | No | No |
| **Patient** (demographics) | **No** | Read + Edit | Create + Edit | Read (name/age/UHID; phone/addr/ABHA masked) |
| **Allergy, ChronicCondition, FamilyHistory, CurrentMedicine** | **No** | Full | **No** | Read (Allergies only, for safety) |
| **Appointment & QueueEntry** | Counts only (Analytics) | Full | Full | No |
| **Vitals** | **No** | Full | **Create + Read** (Vitals only) | No |
| **Visit & Diagnosis** (notes, sign, new version) | **No** | Full (sign & new version) | **No** | **No** |
| **VisitPrivateNote** | **No** | **Doctor only** | **No** | **No** |
| **Prescription & PrescriptionTemplate** | **No** | Full (only Doctor signs) | **No** | Read signed (cannot dispense `Superseded`) |
| **LabOrder & LabResult** | **No** | Full (Order + Results + Imports) | Order status & requisition slip copy only (no notes/results) | No |
| **StockBatch & Dispense** | **No** | Read stock/purchases | No | Full (Atomic Dispense & Stock) |
| **Bill, Payment & Refund** | Counts only (Analytics) | Create + Pay + Refund | Create + Pay + Refund | Create + Pay + Refund |

---

## 6. 8-Item Demo Checklist Mapping (`docs/Features.pdf` Section 5)

| # | Demo Step | Screens & Actions | Server / Data Verification |
| --- | --- | --- | --- |
| 1 | Register a patient with allergies and a chronic condition | `S2`: Receptionist creates `Patient`; Doctor adds `Allergy` and `ChronicCondition` | Saved in Amplify; Receptionist blocked from clinical fields; Allergy pinned in `S6` |
| 2 | Book a token, check in and record vitals | `S3` -> `S4`: Create `QueueEntry` (IST date, no duplicate), Check In, Receptionist/Doctor saves `Vitals` | Token state moves `Waiting`; Vitals appear in `S6` header |
| 3 | Complete a fever consultation with diagnosis and prescription | `S6` -> `S7`: Enter fever complaint, `Diagnosis`, `Prescription`, `VisitPrivateNote`, `Sign & Print` | `Visit` & `Prescription` locked (`Signed`); `VisitPrivateNote` excluded from PDF |
| 4 | Prescribe a medicine the patient is allergic to and confirm the warning | `S7`: Add medicine matching `Allergy` (by name, generic, or `drugClass` from TEST list, e.g., `Penicillin` -> `Amoxicillin`) | Server checks at signing; requires `allergyOverrideReason` to sign |
| 5 | Order a lab test, upload the result and view the trend | `S6`/`S8`: Doctor creates `LabOrder`, uploads `LabResult` + file, opens trend (Receptionist prints requisition slip copy) | Abnormal flag shown; trend displays historical values; notes/results hidden from Receptionist |
| 6 | Dispense medicine and confirm stock reduces | `S9`: Load `Signed` (non-`Superseded`) `Prescription`, select non-expired `StockBatch`, `Dispense` (full or partial) | Server-side atomic `StockBatch.quantityOnHand` reduction; never < 0 or > prescribed |
| 7 | Take payment, issue a refund and show dues | `S10`: Create `Bill` (integer paise, server totals), record partial `Payment`, issue `Refund` | `duePaise` updates accurately on `Bill` |
| 8 | Show what each role can and cannot open, plus the audit log | `S1`/`S11`: Switch roles, test blocked actions (e.g., PlatformAdmin blocked from clinical data, Receptionist blocked from diagnosis/notes/prescriptions/allergies), open `AuditLog` | Server rejects unauthorized actions (`Denied`) and logs all events without PII |

---

## 7. Confirmed Architecture & Build Decisions

1. **Bundle ID:** `com.veayos.allopathy` (Android `applicationId`, iOS/macOS `PRODUCT_BUNDLE_IDENTIFIER`).
2. **Backend Location:** `amplify/` TypeScript backend inside this same repository (monorepo), targeting `ap-south-1`.
3. **Rx Language:** English-only Rx PDF/print in First Build (`Noto Sans Devanagari` bundled for future use); Hindi/Marathi Rx is **Later**.
4. **Billing & GST:** Configurable GST % per line item (default `0`), one default consultation fee plus custom line items; all money stored in **integer paise** and all totals calculated on the server.
5. **DPDP Masking:** `Pharmacist` sees full name, age, and UHID (patient safety), with phone, address, and ABHA masked. `PlatformAdmin` sees no patient/clinical data.
