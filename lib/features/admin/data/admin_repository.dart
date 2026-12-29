// File: lib/features/admin/data/admin_repository.dart
// Purpose: VEAYOS Employee Admin repository for Clinics, Doctors/Staff, and AuditLog viewing.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/admin_models.dart';

/// Contract for VEAYOS Employee Admin operations across clinics.
abstract class AdminRepository {
  /// Reads the signed-in user's clinic settings, GSTIN/GST rate, and doctor reg metadata.
  Future<ClinicSettingsModel> getClinicSettings();

  /// Lists all onboarded clinics (VEAYOS Admin only).
  Future<List<ClinicSettingsModel>> listAllClinics();

  /// Creates or updates a clinic (VEAYOS Admin only).
  Future<ClinicSettingsModel> saveClinic({
    required String clinicId,
    required String name,
    required int defaultConsultFeePaise,
    int gstRatePct = 0,
    String? branchName,
    String? address,
    String? phone,
    String? letterheadText,
    String? opdTimings,
    String? gstin,
  });

  /// Lists clinic doctors and staff across clinics (or filtered by [clinicId]).
  Future<List<StaffModel>> listStaff({String? clinicId});

  /// Registers a new Doctor or Staff user and provisions their Cognito account.
  Future<StaffModel> createStaff({
    required String clinicId,
    required String name,
    required String email,
    required String role,
    String? phone,
    String? regNumber,
    String? tempPassword,
  });

  /// Updates an existing Doctor or Staff member's details.
  Future<StaffModel> updateStaff({
    required String staffId,
    String? clinicId,
    String? name,
    String? phone,
    String? role,
    String? regNumber,
    bool? isActive,
  });

  /// Lists server-written audit logs (VEAYOS Admin only).
  Future<List<AuditLogModel>> listAuditLogs({String? clinicId});

  /// Loads zero-PII operational visit, queue, and revenue totals.
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? fromDate,
    String? toDate,
  }) async => const ClinicReportModel();

  /// Reads live DynamoDB PITR continuous backup verification (Admin only).
  Future<BackupStatusModel> getBackupStatus() async =>
      const BackupStatusModel();
}

/// Amplify AppSync implementation of [AdminRepository].
class AmplifyAdminRepository implements AdminRepository {
  /// Creates an [AmplifyAdminRepository].
  AmplifyAdminRepository(this._amplify);

  final AmplifyService _amplify;

  @override
  Future<ClinicSettingsModel> getClinicSettings() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { getClinicSettings }',
      fieldName: 'getClinicSettings',
    );
    return ClinicSettingsModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<ClinicSettingsModel>> listAllClinics() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listAllClinics }',
      fieldName: 'listAllClinics',
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) =>
              ClinicSettingsModel.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  @override
  Future<ClinicSettingsModel> saveClinic({
    required String clinicId,
    required String name,
    required int defaultConsultFeePaise,
    int gstRatePct = 0,
    String? branchName,
    String? address,
    String? phone,
    String? letterheadText,
    String? opdTimings,
    String? gstin,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createOrUpdateClinic(payloadJson: $p) }',
      fieldName: 'createOrUpdateClinic',
      variables: {
        'p': jsonEncode({
          'clinicId': clinicId,
          'name': name,
          'defaultConsultFeePaise': defaultConsultFeePaise,
          'gstRatePct': gstRatePct,
          if (branchName != null && branchName.isNotEmpty)
            'branchName': branchName,
          if (address != null && address.isNotEmpty) 'address': address,
          if (phone != null && phone.isNotEmpty) 'phone': phone,
          if (letterheadText != null && letterheadText.isNotEmpty)
            'letterheadText': letterheadText,
          if (opdTimings != null && opdTimings.isNotEmpty)
            'opdTimings': opdTimings,
          if (gstin != null && gstin.isNotEmpty) 'gstin': gstin,
        }),
      },
      isMutation: true,
    );
    return ClinicSettingsModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<StaffModel>> listStaff({String? clinicId}) async {
    final data = await _amplify.executeGraphQL(
      document: r'query($c: String) { listClinicStaff(clinicId: $c) }',
      fieldName: 'listClinicStaff',
      variables: {if (clinicId != null && clinicId.isNotEmpty) 'c': clinicId},
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => StaffModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<StaffModel> createStaff({
    required String clinicId,
    required String name,
    required String email,
    required String role,
    String? phone,
    String? regNumber,
    String? tempPassword,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }',
      fieldName: 'createClinicStaff',
      variables: {
        'p': jsonEncode({
          'clinicId': clinicId,
          'name': name,
          'email': email,
          'role': role,
          if (phone != null && phone.isNotEmpty) 'phone': phone,
          if (regNumber != null && regNumber.isNotEmpty) 'regNumber': regNumber,
          if (tempPassword != null && tempPassword.isNotEmpty)
            'tempPassword': tempPassword,
        }),
      },
      isMutation: true,
    );
    return StaffModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<StaffModel> updateStaff({
    required String staffId,
    String? clinicId,
    String? name,
    String? phone,
    String? role,
    String? regNumber,
    bool? isActive,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $p: AWSJSON!) { updateClinicStaff(staffId: $id, payloadJson: $p) }',
      fieldName: 'updateClinicStaff',
      variables: {
        'id': staffId,
        'p': jsonEncode({
          if (clinicId != null && clinicId.isNotEmpty) 'clinicId': clinicId,
          if (name != null && name.isNotEmpty) 'name': name,
          if (phone != null) 'phone': phone,
          if (role != null) 'role': role,
          if (regNumber != null) 'regNumber': regNumber,
          if (isActive != null) 'isActive': isActive,
        }),
      },
      isMutation: true,
    );
    return StaffModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<AuditLogModel>> listAuditLogs({String? clinicId}) async {
    final data = await _amplify.executeGraphQL(
      document: r'query($c: String) { listClinicAuditLogs(clinicId: $c) }',
      fieldName: 'listClinicAuditLogs',
      variables: {if (clinicId != null && clinicId.isNotEmpty) 'c': clinicId},
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => AuditLogModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? fromDate,
    String? toDate,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'query($c: String, $f: String, $t: String) { getClinicReports(clinicId: $c, fromDate: $f, toDate: $t) }',
      fieldName: 'getClinicReports',
      variables: {
        if (clinicId != null && clinicId.isNotEmpty) 'c': clinicId,
        if (fromDate != null && fromDate.isNotEmpty) 'f': fromDate,
        if (toDate != null && toDate.isNotEmpty) 't': toDate,
      },
    );
    return ClinicReportModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<BackupStatusModel> getBackupStatus() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { getBackupStatus }',
      fieldName: 'getBackupStatus',
    );
    return BackupStatusModel.fromJson(Map<String, dynamic>.from(data as Map));
  }
}

/// Repository provider for admin operations.
final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AmplifyAdminRepository(ref.watch(amplifyServiceProvider)),
);

/// Signed-in clinic settings provider (letterhead, GSTIN, GST rate, consult fee, doctor reg).
final clinicSettingsProvider = FutureProvider.autoDispose<ClinicSettingsModel>((
  ref,
) {
  final session = ref.watch(authControllerProvider).valueOrNull;
  if (session == null) {
    return const ClinicSettingsModel(
      clinicId: '',
      name: 'VEAYOS Clinic',
      defaultConsultFeePaise: 50000,
    );
  }
  return ref.watch(adminRepositoryProvider).getClinicSettings();
});
