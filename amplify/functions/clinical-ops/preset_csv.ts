// File: amplify/functions/clinical-ops/preset_csv.ts
// Purpose: Strict CSV parsing and validation for PlatformAdmin clinic Diagnosis, Procedures, and Medicines presets.

import { ValidationError } from './types.ts';

export type PresetType = 'Diagnosis' | 'Procedures' | 'Medicines';

export interface SimpleCodeNamePreset {
  code: string;
  name: string;
  category?: string;
}

export interface ParsedMedicinePreset {
  genericName: string;
  brandName: string;
  drugClass: string;
  form: string;
  strength: string;
  unit: string;
}

const MAX_PRESET_ROWS = 1500;

/** Parses one CSV line supporting double-quoted fields and escaped quotes. */
function splitCsvLine(line: string): string[] {
  const out: string[] = [];
  let cur = '';
  let inQuotes = false;
  for (let i = 0; i < line.length; i += 1) {
    const ch = line[i];
    if (ch === '"') {
      if (inQuotes && line[i + 1] === '"') {
        cur += '"';
        i += 1;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (ch === ',' && !inQuotes) {
      out.push(cur.trim());
      cur = '';
    } else {
      cur += ch;
    }
  }
  if (inQuotes) {
    throw new ValidationError('Malformed CSV: unclosed quote.');
  }
  out.push(cur.trim());
  return out;
}

function nonEmptyCsvLines(csvText: string): string[][] {
  const rawLines = csvText
    .replace(/\r\n/g, '\n')
    .split('\n')
    .map((l) => l.trim())
    .filter((l) => l.length > 0 && !l.startsWith('#'));
  if (rawLines.length === 0) {
    throw new ValidationError('CSV cannot be empty.');
  }
  if (rawLines.length > MAX_PRESET_ROWS + 1) {
    throw new ValidationError(`CSV exceeds maximum ${MAX_PRESET_ROWS} rows per clinic.`);
  }
  return rawLines.map(splitCsvLine);
}

/**
 * Parses Diagnosis (`code,name`) or Procedures (`code,name[,category]`) CSV verbatim.
 * Why: Clinical safety forbids inventing ICD-10 or diagnosis codes; every code must come
 * explicitly from the uploaded CSV.
 */
export function parseCodeNamePresetsCsv(
  csvText: string,
  presetType: 'Diagnosis' | 'Procedures',
): SimpleCodeNamePreset[] {
  const rows = nonEmptyCsvLines(csvText);
  const first = rows[0].map((c) => c.toLowerCase());
  const hasHeader =
    first.length >= 2 &&
    (first[0] === 'code' || first[0] === 'icd10code' || first[0] === 'icd10') &&
    (first[1] === 'name' || first[1] === 'description' || first[1] === 'title');
  const dataRows = hasHeader ? rows.slice(1) : rows;
  if (dataRows.length === 0) {
    throw new ValidationError(`${presetType} CSV has header only and zero data rows.`);
  }

  const seen = new Set<string>();
  const parsed: SimpleCodeNamePreset[] = [];
  for (let idx = 0; idx < dataRows.length; idx += 1) {
    const cols = dataRows[idx];
    const lineNo = hasHeader ? idx + 2 : idx + 1;
    if (cols.length < 2 || !cols[0] || !cols[1]) {
      throw new ValidationError(
        `${presetType} CSV row ${lineNo}: expected "code,name" with both non-empty.`,
      );
    }
    const code = cols[0].trim();
    const name = cols[1].trim();
    const category = cols[2]?.trim() || undefined;
    const dedupeKey = `${code.toUpperCase()}::${name.toLowerCase()}`;
    if (seen.has(dedupeKey)) continue;
    seen.add(dedupeKey);
    parsed.push({ code, name, ...(category ? { category } : {}) });
  }
  return parsed;
}

/**
 * Parses Medicines CSV supporting both compact `code,name[,form]` and full 6-column
 * `genericName,brandName,drugClass,form,strength,unit`.
 */
export function parseMedicinesPresetsCsv(csvText: string): ParsedMedicinePreset[] {
  const rows = nonEmptyCsvLines(csvText);
  const first = rows[0].map((c) => c.toLowerCase());
  const hasHeader =
    first[0] === 'code' ||
    first[0] === 'genericname' ||
    first[0] === 'generic_name' ||
    first[0] === 'name';
  const dataRows = hasHeader ? rows.slice(1) : rows;
  if (dataRows.length === 0) {
    throw new ValidationError('Medicines CSV has header only and zero data rows.');
  }

  const parsed: ParsedMedicinePreset[] = [];
  const seen = new Set<string>();
  for (let idx = 0; idx < dataRows.length; idx += 1) {
    const cols = dataRows[idx];
    const lineNo = hasHeader ? idx + 2 : idx + 1;
    let entry: ParsedMedicinePreset;
    if (cols.length >= 6 && cols[0] && cols[1]) {
      entry = {
        genericName: cols[0].trim(),
        brandName: cols[1].trim(),
        drugClass: (cols[2] || 'General').trim(),
        form: (cols[3] || 'Tablet').trim(),
        strength: (cols[4] || 'Standard').trim(),
        unit: (cols[5] || 'tab').trim(),
      };
    } else if (cols.length >= 2 && cols[0] && cols[1]) {
      // Compact `code,name[,form]` format from `admin-02` preset box.
      entry = {
        genericName: cols[1].trim(),
        brandName: cols[1].trim(),
        drugClass: cols[0].trim(),
        form: (cols[2] || 'Tablet').trim(),
        strength: '-',
        unit: 'unit',
      };
    } else {
      throw new ValidationError(
        `Medicines CSV row ${lineNo}: provide "code,name[,form]" or "genericName,brandName,drugClass,form,strength,unit".`,
      );
    }
    const key = `${entry.brandName.toLowerCase()}::${entry.form.toLowerCase()}::${entry.strength.toLowerCase()}`;
    if (seen.has(key)) continue;
    seen.add(key);
    parsed.push(entry);
  }
  return parsed;
}
