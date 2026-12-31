// File: lib/features/auth/domain/auth_models.dart
// Purpose: Domain models for clinic staff roles and authenticated session context.

/// Staff roles enforced on the server via Cognito groups.
/// Only 4 roles exist: global PlatformAdmin (VEAYOS) and clinic Doctor, Receptionist, Pharmacist.
enum ClinicRole {
  platformAdmin('PlatformAdmin'),
  doctor('Doctor'),
  receptionist('Receptionist'),
  pharmacist('Pharmacist');

  const ClinicRole(this.label);
  final String label;

  /// Parses a Cognito group name into a [ClinicRole].
  static ClinicRole fromString(String value) {
    return ClinicRole.values.firstWhere(
      (r) => r.label.toLowerCase() == value.trim().toLowerCase(),
      orElse: () => ClinicRole.receptionist,
    );
  }
}

/// Authenticated staff session derived from Cognito claims.
class AuthSession {
  /// Creates an [AuthSession].
  const AuthSession({
    required this.userId,
    required this.email,
    required this.clinicId,
    required this.role,
  });

  final String userId;
  final String email;
  final String clinicId;
  final ClinicRole role;
}
