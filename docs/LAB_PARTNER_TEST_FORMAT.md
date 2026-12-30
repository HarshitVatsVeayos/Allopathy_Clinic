# Lab Partner Import — `TEST` Format Specification & Replaceable Adapter

> **Status:** Clearly labelled **`TEST` format** using fake data only. Designed behind a replaceable adapter interface (`LabPartnerAdapter` / `LAB_PARTNER_ADAPTER_REGISTRY`) so when the clinic transitions to a real diagnostic partner's LIS export (e.g. partner-specific CSV, JSON, HL7 ORU^R01, or ASTM), only one new parser adapter needs to be added.

---

## 1. Supported `TEST` Input Formats

### A. `TEST_CSV_V1` (`veayos-lab-test-csv-v1`)
- UTF-8 CSV with header row (RFC-4180 quoted commas supported).
- Column headers:
  ```csv
  externalResultId,uhid,patientName,labOrderId,testName,valueText,valueNumeric,unit,referenceRange,referenceLow,referenceHigh,resultDate
  ```
- **Fake Sample Rows:**
  ```csv
  externalResultId,uhid,patientName,labOrderId,testName,valueText,valueNumeric,unit,referenceRange,referenceLow,referenceHigh,resultDate
  TEST-CSV-001,LIVE-A-1,Test Pat A,,HbA1c,7.4,7.4,%,4.0 - 5.6 %,4.0,5.6,2026-12-30
  TEST-CSV-002,LIVE-A-1,Test Pat A,,Lipid Profile,Normal panel,,,,"",,2026-12-30
  TEST-CSV-003,UNKNOWN-UHID,Unknown Fake Pat,,CBC,13.5,13.5,g/dL,12.0 - 16.0 g/dL,12.0,16.0,2026-12-30
  ```

### B. `TEST_JSON_V1` (`veayos-lab-test-v1`)
- JSON payload with `formatVersion`, optional `partnerCode` (`TEST_PARTNER`), and `records` array (up to 50 records per import batch):
  ```json
  {
    "formatVersion": "veayos-lab-test-v1",
    "partnerCode": "TEST_LAB_PARTNER",
    "records": [
      {
        "externalResultId": "TEST-JSON-001",
        "uhid": "LIVE-A-1",
        "patientName": "Test Pat A",
        "labOrderId": "",
        "testName": "HbA1c",
        "valueText": "7.4",
        "valueNumeric": 7.4,
        "unit": "%",
        "referenceRange": "4.0 - 5.6 %",
        "referenceLow": 4.0,
        "referenceHigh": 5.6,
        "markCritical": false,
        "resultDate": "2026-12-30"
      }
    ]
  }
  ```

---

## 2. Swapping in the Real Partner Format Later

In `amplify/functions/clinical-ops/lab_partner_adapters.ts`:
1. Implement `LabPartnerAdapter` (`parse(rawText): NormalizedPartnerResult[]`).
2. Register the partner format in `LAB_PARTNER_ADAPTER_REGISTRY` (e.g. `THYRO_JSON_V1`, `DRLAL_CSV_V1`, `HL7_ORU_R01`).
3. Matching, clinic/branch RBAC, duplicate detection, reference-range safety, DynamoDB transaction, and the Hold-for-Review UI require **zero changes**.

---

## 3. Clinical & Security Rules Enforced on Server

1. **Role & Scope:** Only `Doctor` and `Nurse` in the signed-in `clinicId` and active `assignedBranchIds` may import, view held rows, resolve, or reject. Signed-out callers, other clinics, other branches, `Receptionist`, `Pharmacist`, `Admin`, and `PlatformAdmin` are rejected (`ForbiddenError`).
2. **Never Auto-Guess Patients or Orders:**
   - **By `labOrderId`:** Order must exist in caller clinic + branch, not `Cancelled` or `Completed`, and if `uhid` is also given, it must match the patient's `uhid` on that order.
   - **By `uhid` + `testName`:** Matches only if `uhid` resolves to 1 clinic patient and **exactly 1** open (`Ordered` or `SampleCollected`) `LabOrder` with matching case-insensitive `testName` exists in caller branch.
   - **Ambiguous (`2+` open orders), missing UHID/order, name-only rows, UHID mismatch, or duplicate `externalResultId`:** Held safely in `LabImportRecord` (`Unmatched` or `Ambiguous`) without modifying `LabOrder` or creating `LabResult`.
3. **Never Invent Reference Ranges:** Uses `computeLabAbnormalFlag` strictly against `referenceLow` / `referenceHigh` provided inside the partner record. If bounds are absent, `abnormalFlag` stays `NotSpecified`.
4. **Atomic Completion:** Matched rows (and manually resolved held rows) write `LabResult`, set `LabOrder.status = 'Completed'`, save `LabImportRecord`, and log zero-PII `AuditLog` entries inside a single `TransactWriteCommand`.
