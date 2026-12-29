// File: lib/features/admin/domain/admin_models.dart
// Purpose: Domain models for Clinic onboarding, Doctor/Staff directory, and AuditLog entries.

/// Clinic configuration (consultation fee in integer paise, GSTIN & GST rate, letterhead metadata).
class ClinicSettingsModel {
  /// Creates a [ClinicSettingsModel].
  const ClinicSettingsModel({
    required this.clinicId,
    required this.name,
    required this.defaultConsultFeePaise,
    this.gstRatePct = 0,
    this.branchName,
    this.address,
    this.gstin,
    this.phone,
    this.letterheadText,
    this.doctorName,
    this.doctorRegNumber,
    this.isActive = true,
  });

  /// Parses a JSON map returned by the server.
  factory ClinicSettingsModel.fromJson(Map<String, dynamic> json) =>
      ClinicSettingsModel(
        clinicId: json['clinicId'] as String? ?? '',
        name: json['name'] as String? ?? 'VEAYOS Clinic',
        defaultConsultFeePaise:
            (json['defaultConsultFeePaise'] as num?)?.toInt() ?? 50000,
        gstRatePct: (json['gstRatePct'] as num?)?.toInt() ?? 0,
        branchName: json['branchName'] as String?,
        address: json['address'] as String?,
        gstin: json['gstin'] as String?,
        phone: json['phone'] as String?,
        letterheadText: json['letterheadText'] as String?,
        doctorName: json['doctorName'] as String?,
        doctorRegNumber: json['doctorRegNumber'] as String?,
        isActive: json['isActive'] as bool? ?? true,
      );

  final String clinicId;
  final String name;
  final int defaultConsultFeePaise;
  final int gstRatePct;
  final String? branchName;
  final String? address;
  final String? gstin;
  final String? phone;
  final String? letterheadText;
  final String? doctorName;
  final String? doctorRegNumber;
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
