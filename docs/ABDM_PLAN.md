# ABDM / ABHA Integration Plan (Sandbox V3 — Plan Only)

> **Current Build Status:** VEAYOS Allopathy ClinicalOS does **not** integrate with live ABDM or ABHA APIs. Patient forms accept only an optional unverified text string masked by RBAC, and the codebase includes only an isolated `FakeAbhaSandboxAdapter` returning labelled synthetic `@sbx` fake responses. **Do not claim ABHA or ABDM support in the app or documentation until every milestone, audit, and Sandbox Exit step below is completed.**

---

## 1. Mandatory Technical Baseline (Official ABDM V3 Stack)

Per current official ABDM Sandbox documentation (`sandbox.abdm.gov.in`):

1. **V3 APIs Mandatory:** Legacy M1 v1/v2 and M2/M3 v0.5 APIs are deprecated. All new integrations must implement **ABDM V3 APIs** across Gateway, M1, M2, and M3.
2. **Environments & Hosts:**
   - **Sandbox Developer Portal:** `https://sandbox.abdm.gov.in`
   - **Sandbox Gateway Session Endpoint:** `https://dev.abdm.gov.in/api/hiecm/gateway/v3/sessions`
   - **Production Gateway Host (only after Sandbox Exit):** `https://apis.abdm.gov.in`
   - **Bridge Identifier Header:** `X-CM-ID: sbx` in sandbox (`abdm` in production).
3. **Authentication & Security Architecture for VEAYOS:**
   - Cognito + Flutter apps must **never** hold ABDM `clientId`, `clientSecret`, or Fidelius encryption private keys.
   - Live integration (when approved later) requires a dedicated AWS API Gateway + Lambda **ABDM Bridge / Callback Service**, secrets stored in AWS Secrets Manager / Parameter Store, and strict TLS + WAF protection.
   - Every ABHA verification, care-context push, and consent artefact pull must be written to `AuditLog` without raw Aadhaar, OTPs, or unmasked patient tokens.

---

## 2. Official Registrations Required Before Live Testing

| Registration | Portal / Authority | What Is Registered | Maps Inside VEAYOS |
|---|---|---|---|
| **ABDM Sandbox Account** | `sandbox.abdm.gov.in` | Organization entity, technical contacts, software name, requested roles (**HIP** and **HIU**). Approved by **Health Technology Committee (HTC)** (~7–10 business days) to receive sandbox `clientId` & `clientSecret`. | Stored only in dedicated AWS Lambda / Secrets Manager (never in Git or Flutter). |
| **Bridge / Callback Registration** | Sandbox Gateway Portal | Public HTTPS Bridge URL for asynchronous V3 callbacks (`/v3/patients/...`, `/v3/consents/...`, `/v3/health-information/...`) and `X-CM-ID` mapping. | Dedicated API Gateway + Lambda Bridge service (not yet deployed). |
| **Healthcare Facility Registry (HFR)** | `hfr.abdm.gov.in` | Verified Facility ID for each legal clinic (`Clinic`) and physical branch (`Branch`), including facility type, address, services, and OPD Scan & Share counter IDs. | Future `hfrFacilityId` on `Clinic` / `Branch`. |
| **Healthcare Professionals Registry (HPR)** | `hpr.abdm.gov.in` | Verified permanent **HPR ID (HPID)** for Doctors and clinical staff, linked to State Medical Council / MCI registration numbers. | Verified `hprId` alongside existing `doctorRegNumber` on `Staff`. |

---

## 3. Milestone Scope (V3 APIs & Data Formats)

> **Exit Minimum Rule:** Per ABDM exit policy, completing **M1 alone is not sufficient** to exit Sandbox to Production. The integrator must complete at least **two milestones** (for an OPD clinical software like VEAYOS, recommended target is **M1 + M2**, or full **M1 + M2 + M3**).

### Milestone 1 (M1) — ABHA Creation/Verification & Scan and Share
- **Patient Onboarding:** Create/verify ABHA Number (14-digit) and ABHA Address (`<name>@sbx` in sandbox, `@abdm` in production) using V3 workflows (Aadhaar OTP, Mobile OTP, Biometric, Face Auth, or Driving License).
- **OPD Queue Intake ("Scan & Share"):** Clinic displays facility HFR QR code at reception; patient scans via an ABDM PHR app to share demographics directly into `Reception` / `QueueEntry` instead of manual typing.
- **Test Validation:** Verified strictly using the official Android **ABDM Sandbox PHR App** with `@sbx` test credentials and fake Aadhaar sandbox profiles (never real citizen Aadhaar numbers).

### Milestone 2 (M2) — HIP (Health Information Provider)
- **Token & Care Context Linking:**
  - Validate user demographics/OTP via Gateway async `/api/hiecm/v3/token/generate-token` callback (`on-generate-token`) to obtain link token.
  - Link signed clinic artifacts (`Visit`, `Prescription`, `LabResult`, `ClinicalDocument`) as **Care Contexts** via Gateway `/v3` link & `notify` endpoints.
  - Handle async discovery & confirmation callbacks (`on-discover`, `on-init`, `on-confirm`).
- **FHIR R4 India (NRCeS) Payloads:**
  - Convert VEAYOS clinical records into **NRCeS India FHIR R4 profiles** (`OPConsultRecord`, `PrescriptionRecord`, `DiagnosticReportRecord`, `ImmunizationRecord`, `WellnessRecord`).
  - **Clinical safety rule:** `VisitPrivateNote` is **never** included in any FHIR bundle shared externally.
- **E2E Encryption:** Encrypt every FHIR bundle using ABDM **Fidelius / ECDH key exchange** parameters from the HIU request before pushing to the HIU data-push URL.

### Milestone 3 (M3) — HIU (Health Information User)
- **Consent Requests:** Doctor initiates time-bounded, purpose-scoped, explicit consent request against a patient's verified ABHA address (`@sbx` in sandbox) for specific record types (e.g., `DiagnosticReport`, `Prescription`).
- **Consent Artefacts & Fetch:** Receive signed Consent Artefact notification asynchronously via Bridge callback; request encrypted FHIR data from Gateway, decrypt via Fidelius inside clinic-scoped server memory, and show read-only external records inside Doctor consultation context without bypassing `DPDP` retention rules.

---

## 4. Mandatory Audits, Testing & Sandbox Exit Certification

> ABDM Sandbox exit does **not** issue a generic self-certified badge — production keys require completing **NHA Functional Testing**, a **CERT-In / STQC Security Audit**, **HTC Demo**, and **Sandbox Exit Approval**.

1. **Pre-Audit Prerequisites:**
   - Complete functional implementation of **>= 2 milestones** (`M1 + M2` minimum; `M1 + M2 + M3` target).
   - Valid **HFR** test facility mapping & **HPR** practitioner test IDs.
   - FHIR payloads pass official **NRCeS FHIR R4 Validator**.
   - Full DPDP consent & privacy notice alignment (explicit patient consent per care-context link & consent request).
2. **NHA Functional Testing / Functional Audit:**
   - Conducted by the **NHA Functional Team** or an **NHA-empanelled testing agency**.
   - Covers positive + negative cases across Swagger/Postman collections: invalid OTPs, expired link tokens, expired/revoked consent artefacts, signature validation failures, asynchronous callback retries, idempotency, and FHIR bundle schema compliance.
3. **Security Audit — WASA / VAPT ("Safe-to-Host" Certificate):**
   - Conducted independently by a **CERT-In empanelled** security auditor or **STQC**.
   - Covers Web Application Security Assessment (WASA) & VAPT on the Flutter Web/App clients, AWS API Gateway callbacks, Lambda handlers, Cognito isolation, DynamoDB/S3 encryption at rest, and secret management.
   - All High/Critical vulnerabilities must be remediated and re-tested to obtain an official **Safe-to-Host certificate**.
4. **HTC Live Demonstration & Exit Review:**
   - Live demonstration before the **ABDM Health Technology Committee (HTC)** using the Sandbox ABDM PHR app and HFR/HPR sandbox records.
   - Submit Exit Application package on `sandbox.abdm.gov.in` attaching Functional Test sign-off, Safe-to-Host certificate, HFR/HPR alignment, and architecture review.
5. **Production Cutover:**
   - NHA approves Sandbox Exit and issues **Production `clientId` / `clientSecret`**, Production HFR/HPR endpoints, and `apis.abdm.gov.in` access.

---

## 5. Phased Implementation Plan for VEAYOS (Future — Not Started)

1. **Phase ABDM-0 (Current State — Done):**
   - Document this plan (`docs/ABDM_PLAN.md`).
   - Add modular `AbhaAdapter` contract and `FakeAbhaSandboxAdapter` in `lib/features/abha/` returning clearly labelled synthetic `@sbx` fake responses only (`isFakeResponse: true`, `isVerifiedWithAbdm: false`).
   - Audit app UI so **zero screens claim ABHA/ABDM integration**.
2. **Phase ABDM-1 (Requires Owner Approval — External Services & Paid AWS Resources):**
   - Register organization on `sandbox.abdm.gov.in`, wait for HTC approval, obtain sandbox `clientId` / `clientSecret`.
   - Ask owner approval before provisioning new paid AWS resources: API Gateway HTTP endpoints (Bridge callback URL), dedicated Secrets Manager secret, Lambda Bridge function, FHIR NRCeS mapper + Fidelius crypto layer, and DynamoDB `ConsentArtefact` / `CareContextLink` tables with PITR.
3. **Phase ABDM-2 (Sandbox M1/M2/M3 Verification):**
   - Run automated Postman/contract suite + Android Sandbox App (`@sbx`) testing with synthetic patient profiles only.
4. **Phase ABDM-3 (Certification & Exit):**
   - Engage CERT-In/STQC auditor for Safe-to-Host certificate, complete NHA Functional Audit + HTC demo, obtain production credentials, then add real `LiveAbdmAdapter` implementing `AbhaAdapter`.
