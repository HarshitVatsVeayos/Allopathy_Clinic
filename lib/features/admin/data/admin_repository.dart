// File: lib/features/admin/data/admin_repository.dart
// Purpose: Admin repository for Clinic settings, Staff directory, zero-PII Analytics, and AuditLogs.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/admin_models.dart';

/// Contract for PlatformAdmin, Clinic Admin (Doctor), Analytics, and Backup operations.
abstract class AdminRepository {
  /// Reads the signed-in user's clinic settings, GSTIN/GST rate, and doctor reg metadata.
  Future<ClinicSettingsModel> getClinicSettings();

  /// Lists onboarded clinics (PlatformAdmin: all clinics; Clinic Admin: own clinic only).
  Future<List<ClinicSettingsModel>> listAllClinics();

  /// Creates or updates a clinic (PlatformAdmin creates/edits any; Clinic Admin updates own clinic only).
  Future<ClinicSettingsModel> saveClinic({
    required String clinicId,
    required String name,
    required int defaultConsultFeePaise,
    int gstRatePct = 0,
    String? address,
    String? phone,
    String? letterheadText,
    String? opdTimings,
    String? gstin,
  });

  /// Lists clinic doctors and staff (PlatformAdmin: any clinic; Clinic Admin: own clinic only).
  Future<List<StaffModel>> listStaff({String? clinicId});

  /// Registers a new Doctor or Staff user with Cognito provisioning.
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

  /// Lists server-written audit logs (PlatformAdmin: all clinics; Clinic Admin: own clinic only).
  Future<List<AuditLogModel>> listAuditLogs({String? clinicId});

  /// Loads zero-PII operational visits, revenue, dues, and Doctor-only common diagnoses.
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? fromDate,
    String? toDate,
  }) async => const ClinicReportModel();

  /// Reads live DynamoDB PITR continuous backup verification (PlatformAdmin only).
  Future<BackupStatusModel> getBackupStatus() async =>
      const BackupStatusModel();

  /// Adds or soft-removes a clinic regulatory permit (`add` / `remove`).
  Future<ClinicPermitsState> manageClinicPermit({
    required String action,
    String? permitId,
    String? permitName,
    String? permitNumber,
    String? expiresOn,
  }) async => const ClinicPermitsState();

  /// Saves Doctor credentials & Clinic address details with Change Log.
  Future<void> saveDoctorProfileAndClinic({
    required String doctorName,
    required String clinicName,
    String? qualification,
    String? regNumber,
    String? address,
    String? city,
    String? state,
    String? pincode,
    String? phone,
    String? whatsapp,
  }) async {}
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

  @override
  Future<ClinicPermitsState> manageClinicPermit({
    required String action,
    String? permitId,
    String? permitName,
    String? permitNumber,
    String? expiresOn,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { manageClinicPermit(payloadJson: $p) }',
      fieldName: 'manageClinicPermit',
      variables: {
        'p': jsonEncode({
          'action': action,
          if (permitId != null) 'permitId': permitId,
          if (permitName != null) 'permitName': permitName,
          if (permitNumber != null) 'permitNumber': permitNumber,
          if (expiresOn != null && expiresOn.isNotEmpty) 'expiresOn': expiresOn,
        }),
      },
      isMutation: true,
    );
    return ClinicPermitsState.fromRaw(data);
  }

  @override
  Future<void> saveDoctorProfileAndClinic({
    required String doctorName,
    required String clinicName,
    String? qualification,
    String? regNumber,
    String? address,
    String? city,
    String? state,
    String? pincode,
    String? phone,
    String? whatsapp,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { saveDoctorProfileAndClinic(payloadJson: $p) }',
      fieldName: 'saveDoctorProfileAndClinic',
      variables: {
        'p': jsonEncode({
          'doctorName': doctorName,
          'clinicName': clinicName,
          if (qualification != null) 'qualification': qualification,
          if (regNumber != null) 'regNumber': regNumber,
          if (address != null) 'address': address,
          if (city != null) 'city': city,
          if (state != null) 'state': state,
          if (pincode != null) 'pincode': pincode,
          if (phone != null) 'phone': phone,
          if (whatsapp != null) 'whatsapp': whatsapp,
        }),
      },
      isMutation: true,
    );
  }
}

/// Repository provider for admin operations.
final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AmplifyAdminRepository(ref.watch(amplifyServiceProvider)),
);

/// Signed-in clinic settings provider.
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
