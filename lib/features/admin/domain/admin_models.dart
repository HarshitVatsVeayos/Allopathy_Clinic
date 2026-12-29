// File: lib/features/admin/domain/admin_models.dart
// Purpose: Domain models for Clinic settings, Staff users, and AuditLog entries.

/// Clinic configuration (consultation fee stored in integer paise).
class ClinicSettingsModel {
  /// Creates a [ClinicSettingsModel].
  const ClinicSettingsModel({
    required this.clinicId,
    required this.name,
    required this.defaultConsultFeePaise,
    this.gstin,
    this.phone,
  });

  /// Parses a JSON map returned by the server.
  factory ClinicSettingsModel.fromJson(Map<String, dynamic> json) =>
      ClinicSettingsModel(
        clinicId: json['clinicId'] as String? ?? '',
        name: json['name'] as String? ?? 'VEAYOS Clinic',
        defaultConsultFeePaise:
            (json['defaultConsultFeePaise'] as num?)?.toInt() ?? 50000,
        gstin: json['gstin'] as String?,
        phone: json['phone'] as String?,
      );

  final String clinicId;
  final String name;
  final int defaultConsultFeePaise;
  final String? gstin;
  final String? phone;
}

/// Clinic staff member record.
class StaffModel {
  /// Creates a [StaffModel].
  const StaffModel({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.isActive,
    this.regNumber,
  });

  /// Parses a JSON map returned by the server.
  factory StaffModel.fromJson(Map<String, dynamic> json) => StaffModel(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    email: json['email'] as String? ?? '',
    role: json['role'] as String? ?? 'Receptionist',
    isActive: json['isActive'] as bool? ?? true,
    regNumber: json['regNumber'] as String?,
  );

  final String id;
  final String name;
  final String email;
  final String role;
  final bool isActive;
  final String? regNumber;
}

/// Server-written append-only audit log entry (never contains PII/PHI).
class AuditLogModel {
  /// Creates an [AuditLogModel].
  const AuditLogModel({
    required this.id,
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
    actorRole: json['actorRole'] as String? ?? '',
    action: json['action'] as String? ?? '',
    resourceType: json['resourceType'] as String? ?? '',
    outcome: json['outcome'] as String? ?? '',
    summary: json['summary'] as String? ?? '',
    timestamp: json['timestamp'] as String? ?? '',
  );

  final String id;
  final String actorRole;
  final String action;
  final String resourceType;
  final String outcome;
  final String summary;
  final String timestamp;
}
