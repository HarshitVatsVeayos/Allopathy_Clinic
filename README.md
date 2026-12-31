# VEAYOS Allopathy ClinicalOS

> **Multi-tenant clinic management, consultation, OPD queue, billing, lab diagnostics, and pharmacy inventory OS built with Flutter & AWS Amplify Gen 2.**

[![Platform](https://img.shields.io/badge/Frontend-Flutter%20Web%20%7C%20Dart%203.8-02569B?style=flat-square&logo=flutter)](https://flutter.dev)
[![Backend](https://img.shields.io/badge/Backend-AWS%20Amplify%20Gen%202%20%7C%20AppSync-FF9900?style=flat-square&logo=amazonaws)](https://aws.amazon.com/amplify/)
[![Security Audit](https://img.shields.io/badge/Penetration%20Checks-98%2F98%20Passed-16A34A?style=flat-square)](docs/TEST_REPORT.md)
[![Live AWS E2E](https://img.shields.io/badge/Live%20AWS%20Suites-16%2F16%20Passed%20(553%2F553)-16A34A?style=flat-square)](docs/TEST_REPORT.md)
[![Backups](https://img.shields.io/badge/DynamoDB%20PITR-34%2F34%20Tables%20Enabled-0D9488?style=flat-square)](docs/TEST_REPORT.md)

VEAYOS Allopathy ClinicalOS gives standalone outpatient clinics a single, server-enforced clinical operating system—from VEAYOS platform doctor onboarding and OPD token queues to scroll-synced consultations, multilingual A4/A5 letterhead prescriptions, lab partner imports, FEFO pharmacy dispensing, and GST-compliant integer-paise billing.

---

## Core Architecture & Security Guarantees

```mermaid
flowchart LR
    UI["Flutter App (Web / Responsive Desktop & Tablet)"] -->|Cognito JWT| API["AWS AppSync GraphQL"]
    API -->|"__ServerOnly__ Raw Tables Blocked"| FN["clinicalOpsHandler Lambda (TypeScript)"]
    FN -->|"Enforces Role + custom:clinicId + AuditLog"| DDB[("34 DynamoDB Tables (PITR Enabled)")]
    FN -->|"Pre-signed URLs (Magic-Byte & Size Checked)"| S3[("Private S3 Bucket (AES-256)")]
```

- **Strict Single-Clinic Isolation:** Every clinic operates independently via immutable Cognito `custom:clinicId` claims (`zero branches`, `zero cross-clinic leakage`).
- **4-Role Access Model (`zero Nurse` role):**
  - **`PlatformAdmin` (VEAYOS):** Atomic doctor/clinic onboarding (Cognito email invites; passwords never displayed), CSV clinical/medicine presets, workspace suspend/reactivate/login-email recovery, zero-PII billing totals, and paid **Pharmacy & Inventory Add-on** gating (`inventoryEnabled` defaults to `false`). Strictly blocked from all patient/clinical records.
  - **`Doctor`:** Consultation (scroll-synced steps, ICD-10 search, templates, auto-learning clinic medicines, `[TEST]` allergy checks with mandatory override reason), private notes (excluded from all PDFs/prints), signed & immutable visits/documents (`v1 -> v2` atomic corrections), Clinic Letterhead upload & A4 safe-margin approval, 6 switchable **Doctor Dashboard** layouts, Diabetes/BP/Vaccination tracking, Clinic & GST Settings (`MY SETTINGS`), Permits, and own-clinic staff management.
  - **`Receptionist`:** OPD appointments (booking, reschedule, cancel) & IST daily queue (`Reception-led` and `Doctor-led` modes), patient onboarding with mandatory DPDP consent, Vitals (with server auto-BMI), Billing/Cash/UPI receipts & refunds, and **Print Rx** (signed non-superseded documents only, diagnosis stripped & private notes excluded).
  - **`Pharmacist`** *(when clinic `inventoryEnabled = true`)*: Masked patient view (`DPDP`-masked phone/address/ABHA), FEFO batch stock control (expired batches & below-zero dispenses blocked transactionally), partial prescription dispensing, Suppliers, Purchase Entries & Returns.
- **`__ServerOnly__` Data Layer:** Direct AppSync table queries/mutations are denied to all callers—every read and write routes through the TypeScript `clinicalOpsHandler` Lambda with immutable audit logging (`AuditLog`) and server-calculated integer paise totals.

---

## Key Clinical & Operational Modules

| Module | Highlights |
| --- | --- |
| **Platform Onboarding & Access (`C0–C5`)** | Atomic Clinic + Staff + Cognito onboarding, `Resend invitation`, workspace filters (`Search`, `Live`, `Pending`, `Suspended`), and CSV preset import without invented medical codes. |
| **OPD Queue & Appointments** | Dual-mode workflow (`Reception-led` / `Doctor-led`), automatic IST `00:00` token reset (`Waiting`, `InConsult`, `Done`, `NoShow`), themed calendar & time pickers (`VeayosDateField`). |
| **Consultation & Print Rx** | Scroll-synced navigation pills, keyboard-first 9-field medicine grid, `No medicines` / `No follow-up` chips, A4/A5 PDF generation in **English, Hindi & Marathi** (`NotoSansDevanagari`), and clinic letterhead pinning at signing time. |
| **Clinic Letterhead (`B11`)** | PNG/JPG upload (<= 5 MB with S3 magic-byte validation), customizable `header/footer/left/right` mm writing bounds (default `80/28/24/24`), single-Approved versioning, and interactive A4 opacity overlay preview. |
| **Billing & Collections** | Server-side GST & discount calculation in integer paise (`BigInt`/int safe), manual Cash & UPI (UTR) split payments, partial payments, refunds with mandatory reason, and Receipt PDF export. |
| **Labs & Diagnostics** | Doctor lab orders, private S3 PDF/JPEG/PNG report uploads (<10 MB), chronological result trend charts, abnormal flagging strictly against entered bounds, and replaceable `TEST_CSV_V1` / `TEST_JSON_V1` partner import with unmatched hold queue. |
| **Pharmacy & Purchases** | FEFO dispensing linked to signed prescriptions, concurrency-safe conditional stock updates, expiry/low-stock alerts, Supplier master, invoice duplicate guard, and atomic Purchase Entries/Returns. |
| **Chronic & Preventive Care (`B2`)** | Diabetes/BP longitudinal readings + IST overdue list, plus editable clinic Vaccination Schedule requiring explicit Doctor approval before use. |
| **Certificates & Referrals (`B3`)** | Versioned Medical Certificates, Fitness Certificates, and Referral Letters from editable templates, prefilled from non-private visit fields, signed and locked by the Doctor. |
| **6 Doctor Dashboards (`C3`)** | `Practice Overview`, `Front-Desk Handoff`, `Consult Focus`, `Collections Desk`, `Quarterly Review`, and `Compact Day List` in both Light & Dark themes. |

---

## Tech Stack

- **Frontend:** Flutter (Web / Responsive Desktop, Tablet & Viewport Layouts), Dart (`^3.8.1`), `flutter_riverpod`, `go_router`, `amplify_flutter`, `amplify_auth_cognito`, `amplify_api`, `amplify_secure_storage`, `pdf`, `printing`, `file_picker`
- **Fonts:** `Poppins`, `Roboto`, `RobotoMono`, `NotoSansDevanagari` (for Hindi & Marathi PDF rendering)
- **Backend:** AWS Amplify Gen 2, AWS AppSync (GraphQL), AWS Lambda (Node.js ESM / TypeScript `5.7`), Amazon Cognito (User Pools & Groups), Amazon DynamoDB (34 PITR-enabled tables), Amazon S3 (Private AES-256 storage + pre-signed URLs)

---

## Project Structure

```text
allopathy_veayos/
├── lib/
│   ├── core/               # Router, responsive AppShell, VEAYOS light/dark design tokens & widgets
│   └── features/
│       ├── admin/          # PlatformAdmin, Onboarding, Presets, Access, Clinic & GST Settings, Permits, Letterhead
│       ├── analytics/      # Zero-PII clinic analytics (Doctor-only common diagnoses)
│       ├── auth/           # Cognito login, forced password change & TOTP security flow
│       ├── billing/        # Bills, receipts, refunds, Receipt PDF & unified Records view
│       ├── care/           # Diabetes/BP follow-ups & Doctor-approved Vaccination schedule
│       ├── consultation/   # Scroll-synced consultation, meds, allergies, Print Rx & EN/HI/MR PDF builder
│       ├── dashboard/      # 6 switchable Doctor Dashboard layouts
│       ├── documents/      # Medical/fitness certificates & referral letter templates + signing
│       ├── lab/            # Lab orders, private S3 reports, trend charts & partner CSV/JSON import
│       ├── patients/       # Onboarding (DPDP consent), allergies, history & Save & Add to Queue
│       ├── pharmacy/       # Add-on gated FEFO stock, dispensing, suppliers & purchases
│       ├── queue/          # Live IST tokens, queue modes & appointment reschedule/cancel
│       └── vitals/         # Vitals entry (server BMI) & longitudinal vitals trends
├── amplify/
│   ├── auth/               # Cognito UserPool & 4-role groups
│   ├── data/               # __ServerOnly__ AppSync schema & models
│   ├── functions/clinical-ops/  # Server business logic, RBAC, DynamoDB & S3 handlers
│   ├── scripts/            # PITR backup restore check & admin seed utilities
│   └── tests/              # 14 backend unit/security test suites + 16 live AWS sandbox E2E scripts
├── test/                   # 18 Flutter unit, widget, PDF & Light/Dark responsive sweep test files
└── docs/                   # Architecture plans, gap assessment & verification report
```

---

## Verification Status (31 December 2026)

Full details live in **[docs/TEST_REPORT.md](docs/TEST_REPORT.md)** and **[docs/GAP.md](docs/GAP.md)**:

- **Backend Unit & Typecheck:** `52/52` passed across 14 suites (`0` TS errors).
- **Flutter Analysis & Widget/Responsive Tests:** `flutter analyze` (`0` issues), **`68/68` passed** across 18 test files (Light & Dark themes across `1440×900`, `1366×768`, and `390×844` layout viewports).
- **Live AWS Sandbox (`ap-south-1`):** **`16/16` live scripts passed (`553/553` assertions)** including `98/98` role/clinic/branch/`__ServerOnly__` security penetration checks and `8/8` sequential Demo Checklist workflows.
- **DynamoDB PITR Backup & Restore:** `34/34` app tables confirmed `PITR=ENABLED`; live `RestoreTableToPointInTime` verified cleanly into a separate test table (`ACTIVE`).

---

## Explicitly Not Built / Not Tested

- **Mobile Phone SMS OTP:** Login is currently **Email + Password** only. SMS OTP (Cognito OTP triggers + AWS SNS + India DLT registration) is **not built yet**.
- **Real Mobile Device Testing:** Automated layout checks covered a `390×844` responsive Flutter viewport, but **live Android / iOS physical mobile testing has not been done yet**.
- **Intentionally Skipped Roadmap Phases:**
  - **B5:** WhatsApp & SMS appointment/follow-up reminders
  - **B6:** Patient self-service booking/reports/payments app
  - **B8:** Video Teleconsultation
  - **B9:** AI voice transcription/visit summaries & licensed drug interaction/duplicate/pediatric dose database (`ConsultationAiRail` renders disabled with explanation; allergies use labelled `[TEST]` data only)
- **Live ABDM Integration:** Architecture plan ([docs/ABDM_PLAN.md](docs/ABDM_PLAN.md)) and fake stub adapter exist only; live ABDM/ABHA APIs are **not connected**.
- **Physical Printer & Interactive QR MFA:** OS print spooling to hardware printers and live QR code authenticator scans in browser require manual verification.

---

## Local Development & Running Tests

### Prerequisites
- Flutter SDK (`3.29.x` / Dart `>=3.8.1`)
- Node.js (`>=20`) & npm
- Configured AWS profile + `lib/amplify_outputs.dart` (generated cleanly via Amplify sandbox deployment; never committed to Git)

### 1. Run Backend Typecheck & Unit Tests
```powershell
npm --prefix amplify run typecheck
npm --prefix amplify test
```

### 2. Run Flutter Static Analysis & Tests
```powershell
flutter analyze
flutter test -r expanded
```

### 3. Deploy AWS Amplify Sandbox & Run Flutter Web
```powershell
$env:Path = "$PWD\amplify\node_modules\.bin;" + $env:Path
$env:npm_config_user_agent = "npm/10"
ampx sandbox --once --profile veayos-allopathy --outputs-format dart --outputs-out-dir lib
flutter run -d chrome
```

---

## Further Documentation
- [Feature Gap Assessment (`docs/GAP.md`)](docs/GAP.md)
- [Verification & Security Penetration Report (`docs/TEST_REPORT.md`)](docs/TEST_REPORT.md)
- [System Architecture & Spec (`docs/PLAN.md`)](docs/PLAN.md)
- [Role Workflows & Onboarding Spec (`docs/WORKFLOW_PLAN.md`)](docs/WORKFLOW_PLAN.md)
- [Lab Partner Import Format (`docs/LAB_PARTNER_TEST_FORMAT.md`)](docs/LAB_PARTNER_TEST_FORMAT.md)
- [ABDM Architecture Plan (`docs/ABDM_PLAN.md`)](docs/ABDM_PLAN.md)
