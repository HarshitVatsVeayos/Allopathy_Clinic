// File: lib/features/admin/domain/admin_models.dart
// Purpose: Domain models for Clinic onboarding, Staff directory, AuditLog, and zero-PII Analytics.

import 'dart:convert';

/// Clinic regulatory permit item with soft-delete metadata.
class ClinicPermitModel {
  /// Creates a [ClinicPermitModel].
  const ClinicPermitModel({
    required this.id,
    required this.permitName,
    required this.permitNumber,
    this.expiresOn,
    this.status = 'active',
    this.createdAt = '',
    this.removedAt,
  });

  /// Parses JSON map into [ClinicPermitModel].
  factory ClinicPermitModel.fromJson(Map<String, dynamic> j) =>
      ClinicPermitModel(
        id: j['id'] as String? ?? '',
        permitName: j['permitName'] as String? ?? '',
        permitNumber: j['permitNumber'] as String? ?? '',
        expiresOn: j['expiresOn'] as String?,
        status: j['status'] as String? ?? 'active',
        createdAt: j['createdAt'] as String? ?? '',
        removedAt: j['removedAt'] as String?,
      );

  final String id;
  final String permitName;
  final String permitNumber;
  final String? expiresOn;
  final String status;
  final String createdAt;
  final String? removedAt;
}

/// Permit change log / profile diff item.
class ClinicChangeHistoryItem {
  /// Creates a [ClinicChangeHistoryItem].
  const ClinicChangeHistoryItem({
    required this.action,
    required this.timestamp,
    this.category = 'profile',
  });

  /// Parses JSON map into [ClinicChangeHistoryItem].
  factory ClinicChangeHistoryItem.fromJson(Map<String, dynamic> j) =>
      ClinicChangeHistoryItem(
        action: (j['action'] ?? j['summary'] ?? '').toString(),
        timestamp: (j['timestamp'] ?? '').toString(),
        category: (j['category'] ?? 'profile').toString(),
      );

  final String action;
  final String timestamp;
  final String category;
}

/// Parsed regulatory permits state + change history stored cost-effectively on Clinic.
class ClinicPermitsState {
  /// Creates a [ClinicPermitsState].
  const ClinicPermitsState({this.permits = const [], this.history = const []});

  /// Decodes raw string or Map JSON into [ClinicPermitsState].
  factory ClinicPermitsState.fromRaw(dynamic raw) {
    if (raw == null) return const ClinicPermitsState();
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! Map) return const ClinicPermitsState();
    final map = Map<String, dynamic>.from(decoded);
    return ClinicPermitsState(
      permits: (map['permits'] as List<dynamic>? ?? [])
          .map((e) => ClinicPermitModel.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      history: (map['history'] as List<dynamic>? ?? [])
          .map(
            (e) =>
                ClinicChangeHistoryItem.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(),
    );
  }

  final List<ClinicPermitModel> permits;
  final List<ClinicChangeHistoryItem> history;

  List<ClinicPermitModel> get activePermits =>
      permits.where((p) => p.status != 'removed').toList();

  List<ClinicPermitModel> get removedPermits =>
      permits.where((p) => p.status == 'removed').toList();
}

/// Clinic configuration (consultation fee in integer paise, GSTIN & GST rate, letterhead metadata).
class ClinicSettingsModel {
  /// Creates a [ClinicSettingsModel].
  const ClinicSettingsModel({
    required this.clinicId,
    required this.name,
    required this.defaultConsultFeePaise,
    this.gstRatePct = 0,
    this.address,
    this.city,
    this.state,
    this.pincode,
    this.gstin,
    this.phone,
    this.whatsapp,
    this.letterheadText,
    this.opdTimings,
    this.doctorName,
    this.doctorRegNumber,
    this.doctorQualification,
    this.queueOwnershipMode = 'ReceptionLed',
    this.inventoryEnabled = true,
    this.permitsState = const ClinicPermitsState(),
    this.profileChangeLog = const [],
    this.isActive = true,
  });

  /// Parses a JSON map returned by the server.
  factory ClinicSettingsModel.fromJson(Map<String, dynamic> json) {
    final rawCl = json['profileChangeLogJson'];
    final decodedCl = rawCl is String ? jsonDecode(rawCl) : rawCl;
    final changeLog = (decodedCl is List ? decodedCl : const [])
        .map(
          (e) => ClinicChangeHistoryItem.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
    return ClinicSettingsModel(
      clinicId: json['clinicId'] as String? ?? '',
      name: json['name'] as String? ?? 'VEAYOS Clinic',
      defaultConsultFeePaise:
          (json['defaultConsultFeePaise'] as num?)?.toInt() ?? 50000,
      gstRatePct: (json['gstRatePct'] as num?)?.toInt() ?? 0,
      address: json['address'] as String?,
      city: json['city'] as String?,
      state: json['state'] as String?,
      pincode: json['pincode'] as String?,
      gstin: json['gstin'] as String?,
      phone: json['phone'] as String?,
      whatsapp: json['whatsapp'] as String?,
      letterheadText: json['letterheadText'] as String?,
      opdTimings: json['opdTimings'] as String?,
      doctorName: json['doctorName'] as String?,
      doctorRegNumber: json['doctorRegNumber'] as String?,
      doctorQualification: json['doctorQualification'] as String?,
      queueOwnershipMode:
          json['queueOwnershipMode'] as String? ?? 'ReceptionLed',
      inventoryEnabled: json['inventoryEnabled'] as bool? ?? true,
      permitsState: ClinicPermitsState.fromRaw(json['permitsJson']),
      profileChangeLog: changeLog,
      isActive: json['isActive'] as bool? ?? true,
    );
  }

  final String clinicId;
  final String name;
  final int defaultConsultFeePaise;
  final int gstRatePct;
  final String? address;
  final String? city;
  final String? state;
  final String? pincode;
  final String? gstin;
  final String? phone;
  final String? whatsapp;
  final String? letterheadText;
  final String? opdTimings;
  final String? doctorName;
  final String? doctorRegNumber;
  final String? doctorQualification;
  final String queueOwnershipMode;
  final bool inventoryEnabled;
  final ClinicPermitsState permitsState;
  final List<ClinicChangeHistoryItem> profileChangeLog;
  final bool isActive;
}

/// Clinic doctor or staff member record.
class StaffModel {
  /// Creates a [StaffModel].
  const StaffModel({
    required this.id,
    required this.clinicId,
    required this.name,
    required this.email,
    required this.role,
    required this.isActive,
    this.phone,
    this.regNumber,
  });

  /// Parses a JSON map returned by the server.
  factory StaffModel.fromJson(Map<String, dynamic> json) => StaffModel(
    id: json['id'] as String? ?? '',
    clinicId: json['clinicId'] as String? ?? '',
    name: json['name'] as String? ?? '',
    email: json['email'] as String? ?? '',
    role: json['role'] as String? ?? 'Receptionist',
    isActive: json['isActive'] as bool? ?? true,
    phone: json['phone'] as String?,
    regNumber: json['regNumber'] as String?,
  );

  final String id;
  final String clinicId;
  final String name;
  final String email;
  final String role;
  final bool isActive;
  final String? phone;
  final String? regNumber;
}

/// Server-written append-only audit log entry (never contains PII/PHI).
class AuditLogModel {
  /// Creates an [AuditLogModel].
  const AuditLogModel({
    required this.id,
    required this.clinicId,
    required this.actorRole,
    required this.action,
    required this.resourceType,
    required this.outcome,
    required this.summary,
    required this.timestamp,
  });

  /// Parses a JSON map returned by the server.
  factory AuditLogModel.fromJson(Map<String, dynamic> json) => AuditLogModel(
    id: json['id'] as String? ?? '',
    clinicId: json['clinicId'] as String? ?? '',
    actorRole: json['actorRole'] as String? ?? '',
    action: json['action'] as String? ?? '',
    resourceType: json['resourceType'] as String? ?? '',
    outcome: json['outcome'] as String? ?? '',
    summary: json['summary'] as String? ?? '',
    timestamp: json['timestamp'] as String? ?? '',
  );

  final String id;
  final String clinicId;
  final String actorRole;
  final String action;
  final String resourceType;
  final String outcome;
  final String summary;
  final String timestamp;
}

/// Per-clinic aggregate summary inside [ClinicReportModel] (no PII/PHI).
class ClinicReportBucketModel {
  /// Creates a [ClinicReportBucketModel].
  const ClinicReportBucketModel({
    required this.clinicId,
    required this.clinicName,
    required this.visitsTotal,
    required this.visitsSigned,
    required this.queueTotal,
    required this.billsCount,
    required this.billedPaise,
    required this.collectedPaise,
    required this.refundedPaise,
    required this.duePaise,
  });

  /// Parses a JSON map into [ClinicReportBucketModel].
  factory ClinicReportBucketModel.fromJson(Map<String, dynamic> json) =>
      ClinicReportBucketModel(
        clinicId: json['clinicId'] as String? ?? '',
        clinicName: json['clinicName'] as String? ?? '',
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
  final String clinicName;
  final int visitsTotal;
  final int visitsSigned;
  final int queueTotal;
  final int billsCount;
  final int billedPaise;
  final int collectedPaise;
  final int refundedPaise;
  final int duePaise;
}

/// Zero-PII operational visit, queue, IST date, diagnoses (Doctor-only), and paise revenue report.
class ClinicReportModel {
  /// Creates a [ClinicReportModel].
  const ClinicReportModel({
    this.visitsTotal = 0,
    this.visitsSigned = 0,
    this.queueTotal = 0,
    this.queueWaiting = 0,
    this.queueInConsult = 0,
    this.queueDone = 0,
    this.queueNoShow = 0,
    this.billsCount = 0,
    this.billedPaise = 0,
    this.gstPaise = 0,
    this.collectedPaise = 0,
    this.refundedPaise = 0,
    this.duePaise = 0,
    this.cashCollectedPaise = 0,
    this.upiCollectedPaise = 0,
    this.byClinic = const [],
    this.byDate = const [],
    this.commonDiagnoses = const [],
  });

  /// Parses a JSON map into [ClinicReportModel].
  factory ClinicReportModel.fromJson(
    Map<String, dynamic> json,
  ) => ClinicReportModel(
    visitsTotal: (json['visitsTotal'] as num?)?.toInt() ?? 0,
    visitsSigned: (json['visitsSigned'] as num?)?.toInt() ?? 0,
    queueTotal: (json['queueTotal'] as num?)?.toInt() ?? 0,
    queueWaiting: (json['queueWaiting'] as num?)?.toInt() ?? 0,
    queueInConsult: (json['queueInConsult'] as num?)?.toInt() ?? 0,
    queueDone: (json['queueDone'] as num?)?.toInt() ?? 0,
    queueNoShow: (json['queueNoShow'] as num?)?.toInt() ?? 0,
    billsCount: (json['billsCount'] as num?)?.toInt() ?? 0,
    billedPaise: (json['billedPaise'] as num?)?.toInt() ?? 0,
    gstPaise: (json['gstPaise'] as num?)?.toInt() ?? 0,
    collectedPaise: (json['collectedPaise'] as num?)?.toInt() ?? 0,
    refundedPaise: (json['refundedPaise'] as num?)?.toInt() ?? 0,
    duePaise: (json['duePaise'] as num?)?.toInt() ?? 0,
    cashCollectedPaise: (json['cashCollectedPaise'] as num?)?.toInt() ?? 0,
    upiCollectedPaise: (json['upiCollectedPaise'] as num?)?.toInt() ?? 0,
    byClinic: (json['byClinic'] as List<dynamic>? ?? [])
        .map(
          (e) => ClinicReportBucketModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList(),
    byDate: (json['byDate'] as List<dynamic>? ?? [])
        .map(
          (e) => AnalyticsDateBucketModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList(),
    commonDiagnoses: (json['commonDiagnoses'] as List<dynamic>? ?? [])
        .map(
          (e) => CommonDiagnosisStatModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList(),
  );

  final int visitsTotal;
  final int visitsSigned;
  final int queueTotal;
  final int queueWaiting;
  final int queueInConsult;
  final int queueDone;
  final int queueNoShow;
  final int billsCount;
  final int billedPaise;
  final int gstPaise;
  final int collectedPaise;
  final int refundedPaise;
  final int duePaise;
  final int cashCollectedPaise;
  final int upiCollectedPaise;
  final List<ClinicReportBucketModel> byClinic;
  final List<AnalyticsDateBucketModel> byDate;
  final List<CommonDiagnosisStatModel> commonDiagnoses;

  /// Net collected paise after deducting refunds (`collectedPaise - refundedPaise`).
  int get netCollectedPaise => collectedPaise - refundedPaise;
}

/// Daily IST aggregate operational & integer-paise metrics (no PII/PHI).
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
    this.icd10Code,
    required this.description,
    required this.count,
  });

  /// Parses a JSON map into [CommonDiagnosisStatModel].
  factory CommonDiagnosisStatModel.fromJson(Map<String, dynamic> json) =>
      CommonDiagnosisStatModel(
        icd10Code: json['icd10Code'] as String?,
        description: json['description'] as String? ?? '',
        count: (json['count'] as num?)?.toInt() ?? 0,
      );

  final String? icd10Code;
  final String description;
  final int count;
}

/// Live DynamoDB continuous backup (PITR) check per table.
class BackupStatusModel {
  /// Creates a [BackupStatusModel].
  const BackupStatusModel({
    this.region = 'ap-south-1',
    this.checkedAt = '',
    this.pitrEnabledCount = 0,
    this.pitrTotalChecked = 0,
    this.allPitrEnabled = false,
    this.s3ObjectVersioningEnabled = false,
    this.awsBackupVaultConfigured = false,
  });

  /// Parses a JSON map into [BackupStatusModel].
  factory BackupStatusModel.fromJson(Map<String, dynamic> json) =>
      BackupStatusModel(
        region: json['region'] as String? ?? 'ap-south-1',
        checkedAt: json['checkedAt'] as String? ?? '',
        pitrEnabledCount: (json['pitrEnabledCount'] as num?)?.toInt() ?? 0,
        pitrTotalChecked: (json['pitrTotalChecked'] as num?)?.toInt() ?? 0,
        allPitrEnabled: json['allPitrEnabled'] as bool? ?? false,
        s3ObjectVersioningEnabled:
            json['s3ObjectVersioningEnabled'] as bool? ?? false,
        awsBackupVaultConfigured:
            json['awsBackupVaultConfigured'] as bool? ?? false,
      );

  final String region;
  final String checkedAt;
  final int pitrEnabledCount;
  final int pitrTotalChecked;
  final bool allPitrEnabled;
  final bool s3ObjectVersioningEnabled;
  final bool awsBackupVaultConfigured;
}
