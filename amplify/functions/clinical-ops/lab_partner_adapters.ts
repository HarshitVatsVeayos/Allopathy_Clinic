// File: amplify/functions/clinical-ops/lab_partner_adapters.ts
// Purpose: Swappable lab partner CSV/JSON TEST parsers translating partner rows into validated canonical results.

import { computeLabAbnormalFlag } from './lab_validation.ts';
import { type LabAbnormalFlag, ValidationError } from './types.ts';

export type LabPartnerFormat = 'TEST_CSV_V1' | 'TEST_JSON_V1';

export const MAX_LAB_IMPORT_ROWS = 50;

export interface NormalizedPartnerResult {
  externalResultId: string;
  explicitExternalId: boolean;
  uhid?: string;
  patientName?: string;
  labOrderId?: string;
  testName: string;
  valueText: string;
  valueNumeric?: number;
  unit?: string;
  referenceRange?: string;
  referenceLow?: number;
  referenceHigh?: number;
  abnormalFlag: LabAbnormalFlag;
  resultDate: string;
}

export interface ParsedPartnerBatch {
  format: LabPartnerFormat;
  partnerCode: string;
  records: NormalizedPartnerResult[];
}

/** Contract implemented by each lab partner export parser (swap or add adapters when onboarding real LIS). */
export interface LabPartnerAdapter {
  readonly format: LabPartnerFormat;
  readonly defaultPartnerCode: string;
  parse(rawPayload: string, partnerCodeOverride?: string): ParsedPartnerBatch;
}

function parseFiniteNum(raw: unknown, field: string): number | undefined {
  if (raw === undefined || raw === null) return undefined;
  const trimmed = String(raw).trim();
  if (!trimmed) return undefined;
  const n = Number(trimmed);
  if (!Number.isFinite(n)) {
    throw new ValidationError(`${field} must be a valid finite number.`);
  }
  return n;
}

function cleanStr(raw: unknown, maxLen: number): string | undefined {
  if (raw === undefined || raw === null) return undefined;
  const s = String(raw).trim();
  if (!s) return undefined;
  if (s.length > maxLen) {
    throw new ValidationError(`Partner import field exceeds ${maxLen} characters.`);
  }
  return s;
}

function normalizeRow(
  row: Record<string, unknown>,
  rowIndex: number,
): NormalizedPartnerResult {
  const testName = cleanStr(row.testName, 160);
  const valueText = cleanStr(row.valueText, 500);
  if (!testName) {
    throw new ValidationError(`Row ${rowIndex + 1}: testName is required.`);
  }
  if (!valueText) {
    throw new ValidationError(`Row ${rowIndex + 1}: valueText is required.`);
  }

  const rawDate = cleanStr(row.resultDate, 64) ?? new Date().toISOString();
  if (Number.isNaN(Date.parse(rawDate))) {
    throw new ValidationError(`Row ${rowIndex + 1}: resultDate must be a valid ISO date.`);
  }

  const valueNumeric = parseFiniteNum(row.valueNumeric, `Row ${rowIndex + 1} valueNumeric`);
  const referenceLow = parseFiniteNum(row.referenceLow, `Row ${rowIndex + 1} referenceLow`);
  const referenceHigh = parseFiniteNum(row.referenceHigh, `Row ${rowIndex + 1} referenceHigh`);
  const markCritical =
    row.markCritical === true ||
    String(row.markCritical ?? '').trim().toLowerCase() === 'true' ||
    String(row.abnormalFlag ?? '').trim() === 'Critical';

  // Why: Never invent or guess reference bounds; leave abnormalFlag as NotSpecified when bounds are missing.
  const abnormalFlag = computeLabAbnormalFlag({
    valueNumeric,
    referenceLow,
    referenceHigh,
    requestedFlag: markCritical ? 'Critical' : undefined,
  });

  const explicitExtId = cleanStr(row.externalResultId, 80);
  return {
    externalResultId: explicitExtId ?? `ROW-${rowIndex + 1}`,
    explicitExternalId: Boolean(explicitExtId),
    uhid: cleanStr(row.uhid, 60),
    patientName: cleanStr(row.patientName, 120),
    labOrderId: cleanStr(row.labOrderId, 100),
    testName,
    valueText,
    valueNumeric,
    unit: cleanStr(row.unit, 40),
    referenceRange: cleanStr(row.referenceRange, 120),
    referenceLow,
    referenceHigh,
    abnormalFlag,
    resultDate: rawDate,
  };
}

/** Splits an RFC-4180 CSV line supporting quoted commas and escaped double quotes. */
function parseCsvLine(line: string): string[] {
  const cells: string[] = [];
  let cur = '';
  let inQuotes = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (ch === '"') {
      if (inQuotes && line[i + 1] === '"') {
        cur += '"';
        i++;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (ch === ',' && !inQuotes) {
      cells.push(cur);
      cur = '';
    } else {
      cur += ch;
    }
  }
  cells.push(cur);
  return cells;
}

/** Adapter for clearly labelled TEST CSV partner exports (`TEST_CSV_V1`). */
export class TestCsvLabPartnerAdapter implements LabPartnerAdapter {
  readonly format = 'TEST_CSV_V1' as const;
  readonly defaultPartnerCode = 'TEST_CSV_PARTNER';

  parse(rawPayload: string, partnerCodeOverride?: string): ParsedPartnerBatch {
    const lines = rawPayload
      .replace(/^\uFEFF/, '')
      .split(/\r?\n/)
      .filter((l) => l.trim().length > 0);
    if (lines.length < 2) {
      throw new ValidationError('CSV payload must contain a header row and at least 1 data row.');
    }
    const headers = parseCsvLine(lines[0]).map((h) => h.trim());
    if (!headers.includes('testName') || !headers.includes('valueText')) {
      throw new ValidationError('CSV header must include testName and valueText columns.');
    }
    const dataLines = lines.slice(1);
    if (dataLines.length > MAX_LAB_IMPORT_ROWS) {
      throw new ValidationError(`Batch exceeds maximum ${MAX_LAB_IMPORT_ROWS} rows.`);
    }

    const records = dataLines.map((line, idx) => {
      const cells = parseCsvLine(line);
      if (cells.length !== headers.length) {
        throw new ValidationError(
          `Row ${idx + 1}: expected ${headers.length} columns matching CSV header, found ${cells.length}.`,
        );
      }
      const row: Record<string, unknown> = {};
      headers.forEach((h, colIdx) => {
        if (h) row[h] = cells[colIdx] ?? '';
      });
      return normalizeRow(row, idx);
    });

    return {
      format: this.format,
      partnerCode: cleanStr(partnerCodeOverride, 60) ?? this.defaultPartnerCode,
      records,
    };
  }
}

/** Adapter for clearly labelled TEST JSON partner exports (`TEST_JSON_V1`). */
export class TestJsonLabPartnerAdapter implements LabPartnerAdapter {
  readonly format = 'TEST_JSON_V1' as const;
  readonly defaultPartnerCode = 'TEST_JSON_PARTNER';

  parse(rawPayload: string, partnerCodeOverride?: string): ParsedPartnerBatch {
    let parsed: unknown;
    try {
      parsed = JSON.parse(rawPayload);
    } catch {
      throw new ValidationError('Partner JSON payload is invalid JSON.');
    }
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      throw new ValidationError('Partner JSON must be an object with a records array.');
    }
    const obj = parsed as Record<string, unknown>;
    if (
      typeof obj.formatVersion === 'string' &&
      obj.formatVersion.trim() !== 'veayos-lab-test-v1'
    ) {
      throw new ValidationError('Unsupported JSON formatVersion; expected veayos-lab-test-v1.');
    }
    if (!Array.isArray(obj.records) || obj.records.length === 0) {
      throw new ValidationError('Partner JSON records array must contain at least 1 entry.');
    }
    if (obj.records.length > MAX_LAB_IMPORT_ROWS) {
      throw new ValidationError(`Batch exceeds maximum ${MAX_LAB_IMPORT_ROWS} rows.`);
    }

    const records = obj.records.map((item, idx) => {
      if (!item || typeof item !== 'object' || Array.isArray(item)) {
        throw new ValidationError(`Row ${idx + 1}: JSON entry must be an object.`);
      }
      return normalizeRow(item as Record<string, unknown>, idx);
    });

    return {
      format: this.format,
      partnerCode:
        cleanStr(partnerCodeOverride, 60) ??
        cleanStr(obj.partnerCode, 60) ??
        this.defaultPartnerCode,
      records,
    };
  }
}

/** Registry mapping partner formats to parser adapters; swap/extend when shifting to real LIS. */
export const LAB_PARTNER_ADAPTER_REGISTRY: Record<string, LabPartnerAdapter> = {
  TEST_CSV_V1: new TestCsvLabPartnerAdapter(),
  TEST_JSON_V1: new TestJsonLabPartnerAdapter(),
};

/** Parses raw lab partner CSV or JSON payload using the selected replaceable adapter. */
export function parseLabPartnerPayload(params: {
  format: unknown;
  rawPayload: unknown;
  partnerCode?: unknown;
}): ParsedPartnerBatch {
  const formatKey = String(params.format ?? '').trim();
  const adapter = LAB_PARTNER_ADAPTER_REGISTRY[formatKey];
  if (!adapter) {
    throw new ValidationError(
      `Unsupported lab partner format "${formatKey}". Supported TEST formats: ${Object.keys(LAB_PARTNER_ADAPTER_REGISTRY).join(', ')}.`,
    );
  }
  const rawPayload = typeof params.rawPayload === 'string' ? params.rawPayload : '';
  if (!rawPayload.trim()) {
    throw new ValidationError('Partner import payload text is required.');
  }
  const partnerCode =
    typeof params.partnerCode === 'string' ? params.partnerCode : undefined;
  return adapter.parse(rawPayload, partnerCode);
}
