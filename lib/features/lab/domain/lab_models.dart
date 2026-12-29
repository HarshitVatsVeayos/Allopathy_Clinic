// File: lib/features/lab/domain/lab_models.dart
// Purpose: Immutable domain models, file-type checks, and entered-range flag helper for Lab orders and results.

import 'dart:typed_data';

/// Lifecycle state of a clinician-ordered lab investigation.
enum LabOrderStatus {
  /// Ordered during consultation or lab desk, awaiting sample.
  ordered('Ordered', 'Ordered'),

  /// Sample collected by nurse or clinician.
  sampleCollected('SampleCollected', 'Sample collected'),

  /// Report/values recorded.
  completed('Completed', 'Completed'),

  /// Order cancelled.
  cancelled('Cancelled', 'Cancelled');

  const LabOrderStatus(this.apiValue, this.label);

  /// Exact enum wire string expected by AWS AppSync/DynamoDB.
  final String apiValue;

  /// Human-readable status label for UI chips and dropdowns.
  final String label;

  /// Parses [raw] into a [LabOrderStatus], defaulting to [ordered].
  static LabOrderStatus fromApi(String? raw) => values.firstWhere(
    (s) => s.apiValue == raw,
    orElse: () => LabOrderStatus.ordered,
  );
}

/// Interpretation flag strictly derived from entered numeric reference bounds.
enum LabAbnormalFlag {
  /// No numeric reference range was entered with the result.
  notSpecified('NotSpecified', 'Range not entered'),

  /// Value lies within entered reference bounds.
  normal('Normal', 'Normal'),

  /// Value is below entered lower bound.
  low('Low', 'Low'),

  /// Value is above entered upper bound.
  high('High', 'High'),

  /// Explicitly flagged Critical by the clinician/nurse.
  critical('Critical', 'Critical');

  const LabAbnormalFlag(this.apiValue, this.label);

  /// Exact enum wire string stored on DynamoDB.
  final String apiValue;

  /// UI display text for badges.
  final String label;

  /// Parses [raw] into a [LabAbnormalFlag], defaulting to [notSpecified].
  static LabAbnormalFlag fromApi(String? raw) => values.firstWhere(
    (f) => f.apiValue == raw,
    orElse: () => LabAbnormalFlag.notSpecified,
  );
}

/// Selected local file prepared for private S3 report upload.
class SelectedLabFile {
  /// Creates a [SelectedLabFile].
  const SelectedLabFile({
    required this.fileName,
    required this.contentType,
    required this.bytes,
  });

  /// Original filename (must end in `.pdf`, `.jpg`, `.jpeg`, or `.png`).
  final String fileName;

  /// Verified MIME type matching [fileName].
  final String contentType;

  /// Raw file bytes.
  final Uint8List bytes;
}

/// Pre-signed S3 upload ticket issued by `clinicalOpsHandler`.
class LabUploadTicket {
  /// Creates a [LabUploadTicket].
  const LabUploadTicket({
    required this.uploadUrl,
    required this.s3Key,
    required this.contentType,
    required this.expiresInSeconds,
  });

  /// Parses AppSync JSON response into [LabUploadTicket].
  factory LabUploadTicket.fromJson(Map<String, dynamic> j) => LabUploadTicket(
    uploadUrl: (j['uploadUrl'] ?? '').toString(),
    s3Key: (j['s3Key'] ?? '').toString(),
    contentType: (j['contentType'] ?? '').toString(),
    expiresInSeconds: (j['expiresInSeconds'] as num?)?.toInt() ?? 300,
  );

  /// Short-lived pre-signed HTTPS `PUT` URL.
  final String uploadUrl;

  /// Clinic-scoped S3 object key to save alongside the `LabResult`.
  final String s3Key;

  /// Authoritative `Content-Type` signed into the S3 `PUT` URL.
  final String contentType;

  /// Expiry duration in seconds.
  final int expiresInSeconds;
}

/// Ordered laboratory or radiology test belonging to a clinic and patient.
class LabOrderModel {
  /// Creates a [LabOrderModel].
  const LabOrderModel({
    required this.id,
    required this.clinicId,
    required this.patientId,
    required this.visitId,
    required this.orderedById,
    required this.testName,
    this.category = 'Pathology',
    this.priority = 'Routine',
    this.notes,
    this.status = LabOrderStatus.ordered,
    this.createdAtIso,
  });

  /// Parses AppSync JSON into a [LabOrderModel].
  factory LabOrderModel.fromJson(Map<String, dynamic> j) => LabOrderModel(
    id: (j['id'] ?? '').toString(),
    clinicId: (j['clinicId'] ?? '').toString(),
    patientId: (j['patientId'] ?? '').toString(),
    visitId: (j['visitId'] ?? 'standalone').toString(),
    orderedById: (j['orderedById'] ?? '').toString(),
    testName: (j['testName'] ?? '').toString(),
    category: (j['category'] ?? 'Pathology').toString(),
    priority: (j['priority'] ?? 'Routine').toString(),
    notes: j['notes'] as String?,
    status: LabOrderStatus.fromApi(j['status'] as String?),
    createdAtIso: j['createdAt'] as String?,
  );

  final String id;
  final String clinicId;
  final String patientId;
  final String visitId;
  final String orderedById;
  final String testName;
  final String category;
  final String priority;
  final String? notes;
  final LabOrderStatus status;
  final String? createdAtIso;
}

/// Recorded laboratory result with unit, optional entered bounds, and private report key.
class LabResultModel {
  /// Creates a [LabResultModel].
  const LabResultModel({
    required this.id,
    required this.clinicId,
    required this.labOrderId,
    required this.patientId,
    required this.testName,
    required this.valueText,
    this.valueNumeric,
    this.unit,
    this.referenceRange,
    this.referenceLow,
    this.referenceHigh,
    this.abnormalFlag = LabAbnormalFlag.notSpecified,
    this.reportS3Key,
    this.resultDateIso = '',
    this.uploadedById = '',
  });

  /// Parses AppSync JSON into a [LabResultModel].
  factory LabResultModel.fromJson(Map<String, dynamic> j) => LabResultModel(
    id: (j['id'] ?? '').toString(),
    clinicId: (j['clinicId'] ?? '').toString(),
    labOrderId: (j['labOrderId'] ?? '').toString(),
    patientId: (j['patientId'] ?? '').toString(),
    testName: (j['testName'] ?? '').toString(),
    valueText: (j['valueText'] ?? '').toString(),
    valueNumeric: (j['valueNumeric'] as num?)?.toDouble(),
    unit: j['unit'] as String?,
    referenceRange: j['referenceRange'] as String?,
    referenceLow: (j['referenceLow'] as num?)?.toDouble(),
    referenceHigh: (j['referenceHigh'] as num?)?.toDouble(),
    abnormalFlag: LabAbnormalFlag.fromApi(j['abnormalFlag'] as String?),
    reportS3Key: j['reportS3Key'] as String?,
    resultDateIso: (j['resultDate'] ?? j['createdAt'] ?? '').toString(),
    uploadedById: (j['uploadedById'] ?? '').toString(),
  );

  final String id;
  final String clinicId;
  final String labOrderId;
  final String patientId;
  final String testName;
  final String valueText;
  final double? valueNumeric;
  final String? unit;
  final String? referenceRange;
  final double? referenceLow;
  final double? referenceHigh;
  final LabAbnormalFlag abnormalFlag;
  final String? reportS3Key;
  final String resultDateIso;
  final String uploadedById;

  /// Human-readable summary of the entered reference range, never invented.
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

/// Validates allowed lab report extensions and returns matching MIME type or `null`.
/// Why: Clinical report storage allows PDF, JPEG, and PNG uploads only (max 10 MB).
String? allowedLabMimeForFileName(String fileName) {
  final lower = fileName.trim().toLowerCase();
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.png')) return 'image/png';
  return null;
}

/// Computes preview abnormal flag strictly against bounds entered with this result.
/// Why: Never invent lab reference ranges; unchecked results remain [LabAbnormalFlag.notSpecified].
LabAbnormalFlag computePreviewLabFlag({
  double? valueNumeric,
  double? referenceLow,
  double? referenceHigh,
  bool markCritical = false,
}) {
  if (markCritical) return LabAbnormalFlag.critical;
  if (valueNumeric == null || (referenceLow == null && referenceHigh == null)) {
    return LabAbnormalFlag.notSpecified;
  }
  if (referenceLow != null &&
      referenceHigh != null &&
      referenceLow > referenceHigh) {
    return LabAbnormalFlag.notSpecified;
  }
  if (referenceLow != null && valueNumeric < referenceLow) {
    return LabAbnormalFlag.low;
  }
  if (referenceHigh != null && valueNumeric > referenceHigh) {
    return LabAbnormalFlag.high;
  }
  return LabAbnormalFlag.normal;
}
