// File: lib/features/lab/domain/lab_partner_models.dart
// Purpose: Domain models and fake TEST CSV/JSON templates for replaceable lab partner result imports.

import 'dart:convert';
import 'dart:typed_data';

import 'lab_models.dart';

/// Replaceable TEST partner import formats; real clinic LIS specs swap in alongside these.
enum LabPartnerImportFormat {
  testCsvV1('TEST_CSV_V1', 'TEST CSV (v1)'),
  testJsonV1('TEST_JSON_V1', 'TEST JSON (v1)');

  const LabPartnerImportFormat(this.apiValue, this.label);

  /// Exact backend adapter registry key.
  final String apiValue;

  /// Human-readable UI label clearly tagged as TEST format.
  final String label;
}

/// Match outcome assigned by the server for each imported partner result row.
enum LabImportMatchStatus {
  matched('Matched', 'Matched'),
  unmatched('Unmatched', 'Held · Unmatched'),
  ambiguous('Ambiguous', 'Held · Ambiguous'),
  resolved('Resolved', 'Resolved'),
  rejected('Rejected', 'Rejected');

  const LabImportMatchStatus(this.apiValue, this.label);

  final String apiValue;
  final String label;

  /// Whether this row is still held in the clinical review queue.
  bool get isHeld => this == unmatched || this == ambiguous;

  /// Maps API status strings safely onto [LabImportMatchStatus].
  static LabImportMatchStatus fromApi(String? raw) {
    for (final s in values) {
      if (s.apiValue == raw) return s;
    }
    return unmatched;
  }
}

/// Selected `.csv` or `.json` partner file in memory before server upload.
class SelectedPartnerImportFile {
  /// Creates a [SelectedPartnerImportFile].
  const SelectedPartnerImportFile({
    required this.fileName,
    required this.format,
    required this.rawText,
  });

  final String fileName;
  final LabPartnerImportFormat format;
  final String rawText;
}

/// Persisted server row for one imported partner lab result (matched or held for review).
class LabImportRowModel {
  /// Creates a [LabImportRowModel].
  const LabImportRowModel({
    required this.id,
    required this.clinicId,
    required this.branchId,
    required this.partnerCode,
    required this.importFormat,
    required this.externalResultId,
    this.patientUhidHint,
    this.patientNameHint,
    this.requestedOrderId,
    required this.testName,
    required this.valueText,
    this.valueNumeric,
    this.unit,
    this.referenceRange,
    this.referenceLow,
    this.referenceHigh,
    this.abnormalFlag = LabAbnormalFlag.notSpecified,
    this.resultDateIso = '',
    required this.matchStatus,
    this.matchReason,
    this.matchedOrderId,
    this.matchedPatientId,
    this.labResultId,
  });

  /// Parses AppSync JSON into a [LabImportRowModel].
  factory LabImportRowModel.fromJson(Map<String, dynamic> j) =>
      LabImportRowModel(
        id: (j['id'] ?? '').toString(),
        clinicId: (j['clinicId'] ?? '').toString(),
        branchId: (j['branchId'] ?? '').toString(),
        partnerCode: (j['partnerCode'] ?? '').toString(),
        importFormat: (j['importFormat'] ?? '').toString(),
        externalResultId: (j['externalResultId'] ?? '').toString(),
        patientUhidHint: j['patientUhidHint'] as String?,
        patientNameHint: j['patientNameHint'] as String?,
        requestedOrderId: j['requestedOrderId'] as String?,
        testName: (j['testName'] ?? '').toString(),
        valueText: (j['valueText'] ?? '').toString(),
        valueNumeric: (j['valueNumeric'] as num?)?.toDouble(),
        unit: j['unit'] as String?,
        referenceRange: j['referenceRange'] as String?,
        referenceLow: (j['referenceLow'] as num?)?.toDouble(),
        referenceHigh: (j['referenceHigh'] as num?)?.toDouble(),
        abnormalFlag: LabAbnormalFlag.fromApi(j['abnormalFlag'] as String?),
        resultDateIso: (j['resultDate'] ?? '').toString(),
        matchStatus: LabImportMatchStatus.fromApi(j['matchStatus'] as String?),
        matchReason: j['matchReason'] as String?,
        matchedOrderId: j['matchedOrderId'] as String?,
        matchedPatientId: j['matchedPatientId'] as String?,
        labResultId: j['labResultId'] as String?,
      );

  final String id;
  final String clinicId;
  final String branchId;
  final String partnerCode;
  final String importFormat;
  final String externalResultId;
  final String? patientUhidHint;
  final String? patientNameHint;
  final String? requestedOrderId;
  final String testName;
  final String valueText;
  final double? valueNumeric;
  final String? unit;
  final String? referenceRange;
  final double? referenceLow;
  final double? referenceHigh;
  final LabAbnormalFlag abnormalFlag;
  final String resultDateIso;
  final LabImportMatchStatus matchStatus;
  final String? matchReason;
  final String? matchedOrderId;
  final String? matchedPatientId;
  final String? labResultId;

  /// Human-readable entered range summary; never invents bounds.
  String get enteredRangeDisplay {
    if (referenceRange != null && referenceRange!.trim().isNotEmpty) {
      return referenceRange!.trim();
    }
    if (referenceLow != null && referenceHigh != null) {
      return '$referenceLow – $referenceHigh${unit == null || unit!.isEmpty ? '' : ' $unit'}';
    }
    if (referenceLow != null) return '≥ $referenceLow';
    if (referenceHigh != null) return '≤ $referenceHigh';
    return 'No reference range entered';
  }
}

/// Summary returned after processing one partner CSV/JSON batch on the server.
class LabImportBatchSummary {
  /// Creates a [LabImportBatchSummary].
  const LabImportBatchSummary({
    required this.batchId,
    required this.partnerCode,
    required this.importFormat,
    required this.totalRows,
    required this.matchedCount,
    required this.heldCount,
    required this.imports,
  });

  /// Parses AppSync JSON batch summary into [LabImportBatchSummary].
  factory LabImportBatchSummary.fromJson(Map<String, dynamic> j) =>
      LabImportBatchSummary(
        batchId: (j['batchId'] ?? '').toString(),
        partnerCode: (j['partnerCode'] ?? '').toString(),
        importFormat: (j['importFormat'] ?? '').toString(),
        totalRows: (j['totalRows'] as num?)?.toInt() ?? 0,
        matchedCount: (j['matchedCount'] as num?)?.toInt() ?? 0,
        heldCount: (j['heldCount'] as num?)?.toInt() ?? 0,
        imports: (j['imports'] as List<dynamic>? ?? [])
            .map(
              (e) => LabImportRowModel.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList(),
      );

  final String batchId;
  final String partnerCode;
  final String importFormat;
  final int totalRows;
  final int matchedCount;
  final int heldCount;
  final List<LabImportRowModel> imports;
}

/// Detects TEST CSV or JSON partner format from file extension, or returns `null`.
LabPartnerImportFormat? partnerImportFormatForFileName(String fileName) {
  final lower = fileName.trim().toLowerCase();
  if (lower.endsWith('.csv')) return LabPartnerImportFormat.testCsvV1;
  if (lower.endsWith('.json')) return LabPartnerImportFormat.testJsonV1;
  return null;
}

/// Decodes UTF-8 partner import bytes safely.
String decodePartnerImportBytes(Uint8List bytes) => utf8.decode(bytes);

/// Generates clearly labelled FAKE TEST CSV sample rows using synthetic data only.
String buildFakeTestPartnerCsvSample({
  String? sampleUhid,
  String? sampleOrderId,
}) {
  final uhid = (sampleUhid ?? '').trim().isNotEmpty
      ? sampleUhid!.trim()
      : 'FAKE-UHID-001';
  final oid = (sampleOrderId ?? '').trim();
  return [
    'externalResultId,uhid,patientName,labOrderId,testName,valueText,valueNumeric,unit,referenceRange,referenceLow,referenceHigh,resultDate',
    'TEST-CSV-101,$uhid,Fake Test Patient,$oid,HbA1c,7.4,7.4,%,4.0 - 5.6 %,4.0,5.6,2026-12-30',
    'TEST-CSV-102,UNMATCHED-FAKE-999,Unmatched Fake,,TSH,3.8,3.8,mIU/L,,,,2026-12-30',
  ].join('\n');
}

/// Generates clearly labelled FAKE TEST JSON sample payload using synthetic data only.
String buildFakeTestPartnerJsonSample({
  String? sampleUhid,
  String? sampleOrderId,
}) {
  final uhid = (sampleUhid ?? '').trim().isNotEmpty
      ? sampleUhid!.trim()
      : 'FAKE-UHID-001';
  final oid = (sampleOrderId ?? '').trim();
  return const JsonEncoder.withIndent('  ').convert({
    'formatVersion': 'veayos-lab-test-v1',
    'partnerCode': 'TEST_LAB_PARTNER',
    'records': [
      {
        'externalResultId': 'TEST-JSON-201',
        'uhid': uhid,
        'patientName': 'Fake Test Patient',
        'labOrderId': oid,
        'testName': 'Fasting Blood Sugar',
        'valueText': '118',
        'valueNumeric': 118,
        'unit': 'mg/dL',
        'referenceRange': '70 - 99 mg/dL',
        'referenceLow': 70,
        'referenceHigh': 99,
        'resultDate': '2026-12-30',
      },
      {
        'externalResultId': 'TEST-JSON-202',
        'uhid': 'UNMATCHED-FAKE-888',
        'patientName': 'Hold Queue Fake',
        'labOrderId': '',
        'testName': 'Vitamin D',
        'valueText': '18.5',
        'valueNumeric': 18.5,
        'unit': 'ng/mL',
        'resultDate': '2026-12-30',
      },
    ],
  });
}
