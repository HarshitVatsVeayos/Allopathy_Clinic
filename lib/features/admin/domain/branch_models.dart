// File: lib/features/admin/domain/branch_models.dart
// Purpose: Immutable models for clinic Branches and zero-PII branch/date/diagnoses analytics.

/// Branch entity belonging to a parent [ClinicSettingsModel].
class BranchModel {
  /// Creates a [BranchModel].
  const BranchModel({
    required this.id,
    required this.clinicId,
    required this.name,
    required this.code,
    this.address,
    this.phone,
    this.opdTimings,
    this.isDefault = false,
    this.isActive = true,
  });

  /// Parses AppSync JSON into a [BranchModel].
  factory BranchModel.fromJson(Map<String, dynamic> j) => BranchModel(
    id: (j['id'] ?? '').toString(),
    clinicId: (j['clinicId'] ?? '').toString(),
    name: (j['name'] ?? 'Main Branch').toString(),
    code: (j['code'] ?? 'MAIN').toString(),
    address: j['address'] as String?,
    phone: j['phone'] as String?,
    opdTimings: j['opdTimings'] as String?,
    isDefault: j['isDefault'] == true,
    isActive: j['isActive'] != false,
  );

  final String id;
  final String clinicId;
  final String name;
  final String code;
  final String? address;
  final String? phone;
  final String? opdTimings;
  final bool isDefault;
  final bool isActive;
}

/// Per-branch aggregate operational & integer-paise revenue metrics (no PII/PHI).
class AnalyticsBranchBucketModel {
  /// Creates an [AnalyticsBranchBucketModel].
  const AnalyticsBranchBucketModel({
    required this.clinicId,
    required this.branchId,
    required this.branchName,
    required this.visitsTotal,
    required this.visitsSigned,
    required this.queueTotal,
    required this.billsCount,
    required this.billedPaise,
    required this.collectedPaise,
    required this.refundedPaise,
    required this.duePaise,
  });

  /// Parses a JSON map into [AnalyticsBranchBucketModel].
  factory AnalyticsBranchBucketModel.fromJson(Map<String, dynamic> json) =>
      AnalyticsBranchBucketModel(
        clinicId: json['clinicId'] as String? ?? '',
        branchId: json['branchId'] as String? ?? '',
        branchName: json['branchName'] as String? ?? '',
        visitsTotal: (json['visitsTotal'] as num?)?.toInt() ?? 0,
        visitsSigned: (json['visitsSigned'] as num?)?.toInt() ?? 0,
        queueTotal: (json['queueTotal'] as num?)?.toInt() ?? 0,
        billsCount: (json['billsCount'] as num?)?.toInt() ?? 0,
        billedPaise: (json['billedPaise'] as num?)?.toInt() ?? 0,
        collectedPaise: (json['collectedPaise'] as num?)?.toInt() ?? 0,
        refundedPaise: (json['refundedPaise'] as num?)?.toInt() ?? 0,
        duePaise: (json['duePaise'] as num?)?.toInt() ?? 0,
      );

  final String clinicId;
  final String branchId;
  final String branchName;
  final int visitsTotal;
  final int visitsSigned;
  final int queueTotal;
  final int billsCount;
  final int billedPaise;
  final int collectedPaise;
  final int refundedPaise;
  final int duePaise;
}

/// Daily IST aggregate visits & revenue metrics (no PII/PHI).
class AnalyticsDateBucketModel {
  /// Creates an [AnalyticsDateBucketModel].
  const AnalyticsDateBucketModel({
    required this.date,
    required this.visitsTotal,
    required this.visitsSigned,
    required this.billedPaise,
    required this.collectedPaise,
    required this.duePaise,
  });

  /// Parses a JSON map into [AnalyticsDateBucketModel].
  factory AnalyticsDateBucketModel.fromJson(Map<String, dynamic> json) =>
      AnalyticsDateBucketModel(
        date: json['date'] as String? ?? '',
        visitsTotal: (json['visitsTotal'] as num?)?.toInt() ?? 0,
        visitsSigned: (json['visitsSigned'] as num?)?.toInt() ?? 0,
        billedPaise: (json['billedPaise'] as num?)?.toInt() ?? 0,
        collectedPaise: (json['collectedPaise'] as num?)?.toInt() ?? 0,
        duePaise: (json['duePaise'] as num?)?.toInt() ?? 0,
      );

  final String date;
  final int visitsTotal;
  final int visitsSigned;
  final int billedPaise;
  final int collectedPaise;
  final int duePaise;
}

/// Doctor-only aggregate diagnosis count (never includes patient identity or visitId).
class CommonDiagnosisStatModel {
  /// Creates a [CommonDiagnosisStatModel].
  const CommonDiagnosisStatModel({
    required this.branchId,
    required this.branchName,
    this.icd10Code,
    required this.description,
    required this.count,
  });

  /// Parses a JSON map into [CommonDiagnosisStatModel].
  factory CommonDiagnosisStatModel.fromJson(Map<String, dynamic> json) =>
      CommonDiagnosisStatModel(
        branchId: json['branchId'] as String? ?? '',
        branchName: json['branchName'] as String? ?? '',
        icd10Code: json['icd10Code'] as String?,
        description: json['description'] as String? ?? '',
        count: (json['count'] as num?)?.toInt() ?? 0,
      );

  final String branchId;
  final String branchName;
  final String? icd10Code;
  final String description;
  final int count;
}
