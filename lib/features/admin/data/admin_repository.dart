// File: lib/features/admin/data/admin_repository.dart
// Purpose: Admin & Branch repository for Clinics, Branches, Staff branch assignments, Analytics, and AuditLogs.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/admin_models.dart';
import '../domain/branch_models.dart';
import 'branch_state.dart';

/// Contract for PlatformAdmin, Clinic Admin, Branch, Analytics, and Backup operations.
abstract class AdminRepository {
  /// Reads the signed-in user's clinic/branch settings, GSTIN/GST rate, and doctor reg metadata.
  Future<ClinicSettingsModel> getClinicSettings({String? branchId});

  /// Lists active branches assigned to the signed-in user (or clinic branches for Admins).
  Future<List<BranchModel>> listMyBranches({String? clinicId}) async =>
      const [];

  /// Lists branches within a clinic (PlatformAdmin across clinics, Clinic Admin own clinic only).
  Future<List<BranchModel>> listClinicBranches({String? clinicId}) async =>
      const [];

  /// Creates or updates a branch under a clinic (PlatformAdmin or Clinic Admin for own clinic).
  Future<BranchModel> saveBranch({
    String? id,
    required String clinicId,
    required String name,
    required String code,
    String? address,
    String? phone,
    String? opdTimings,
    bool isDefault = false,
    bool isActive = true,
  }) => throw UnimplementedError();

  /// Lists onboarded clinics (PlatformAdmin: all clinics; Clinic Admin: own clinic only).
  Future<List<ClinicSettingsModel>> listAllClinics();

  /// Creates or updates a clinic (PlatformAdmin creates/edits any; Clinic Admin updates own clinic only).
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

  /// Lists clinic doctors and staff (PlatformAdmin: any clinic; Clinic Admin: own clinic only).
  Future<List<StaffModel>> listStaff({String? clinicId});

  /// Registers a new Doctor or Staff user with assigned branches and Cognito provisioning.
  Future<StaffModel> createStaff({
    required String clinicId,
    required String name,
    required String email,
    required String role,
    String? phone,
    String? regNumber,
    String? tempPassword,
    List<String> assignedBranchIds = const [],
    String? defaultBranchId,
  });

  /// Updates an existing Doctor or Staff member's details and branch assignments.
  Future<StaffModel> updateStaff({
    required String staffId,
    String? clinicId,
    String? name,
    String? phone,
    String? role,
    String? regNumber,
    bool? isActive,
    List<String>? assignedBranchIds,
    String? defaultBranchId,
  });

  /// Lists server-written audit logs (PlatformAdmin: all clinics; Clinic Admin: own clinic only).
  Future<List<AuditLogModel>> listAuditLogs({
    String? clinicId,
    String? branchId,
  });

  /// Loads zero-PII operational visits, revenue, dues, and Doctor-only common diagnoses.
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? branchId,
    String? fromDate,
    String? toDate,
  }) async => const ClinicReportModel();

  /// Reads live DynamoDB PITR continuous backup verification (PlatformAdmin only).
  Future<BackupStatusModel> getBackupStatus() async =>
      const BackupStatusModel();
}

/// Amplify AppSync implementation of [AdminRepository].
class AmplifyAdminRepository implements AdminRepository {
  /// Creates an [AmplifyAdminRepository].
  AmplifyAdminRepository(this._amplify, [this._readBranchId]);

  final AmplifyService _amplify;
  final String? Function()? _readBranchId;

  @override
  Future<ClinicSettingsModel> getClinicSettings({String? branchId}) async {
    final b = branchId ?? _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document: r'query($b: String) { getClinicSettings(branchId: $b) }',
      fieldName: 'getClinicSettings',
      variables: {if (b != null && b.isNotEmpty) 'b': b},
    );
    return ClinicSettingsModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<BranchModel>> listMyBranches({String? clinicId}) async {
    final data = await _amplify.executeGraphQL(
      document: r'query($c: String) { listMyBranches(clinicId: $c) }',
      fieldName: 'listMyBranches',
      variables: {if (clinicId != null && clinicId.isNotEmpty) 'c': clinicId},
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => BranchModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<List<BranchModel>> listClinicBranches({String? clinicId}) async {
    final data = await _amplify.executeGraphQL(
      document: r'query($c: String) { listClinicBranches(clinicId: $c) }',
      fieldName: 'listClinicBranches',
      variables: {if (clinicId != null && clinicId.isNotEmpty) 'c': clinicId},
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => BranchModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<BranchModel> saveBranch({
    String? id,
    required String clinicId,
    required String name,
    required String code,
    String? address,
    String? phone,
    String? opdTimings,
    bool isDefault = false,
    bool isActive = true,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createOrUpdateBranch(payloadJson: $p) }',
      fieldName: 'createOrUpdateBranch',
      variables: {
        'p': jsonEncode({
          if (id != null && id.isNotEmpty) 'id': id,
          'clinicId': clinicId.trim(),
          'name': name.trim(),
          'code': code.trim().toUpperCase(),
          if (address != null && address.isNotEmpty) 'address': address.trim(),
          if (phone != null && phone.isNotEmpty) 'phone': phone.trim(),
          if (opdTimings != null && opdTimings.isNotEmpty)
            'opdTimings': opdTimings.trim(),
          'isDefault': isDefault,
          'isActive': isActive,
        }),
      },
      isMutation: true,
    );
    return BranchModel.fromJson(Map<String, dynamic>.from(data as Map));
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
    List<String> assignedBranchIds = const [],
    String? defaultBranchId,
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
          if (assignedBranchIds.isNotEmpty)
            'assignedBranchIds': assignedBranchIds,
          if (defaultBranchId != null && defaultBranchId.isNotEmpty)
            'defaultBranchId': defaultBranchId,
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
    List<String>? assignedBranchIds,
    String? defaultBranchId,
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
          if (assignedBranchIds != null) 'assignedBranchIds': assignedBranchIds,
          if (defaultBranchId != null && defaultBranchId.isNotEmpty)
            'defaultBranchId': defaultBranchId,
        }),
      },
      isMutation: true,
    );
    return StaffModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<AuditLogModel>> listAuditLogs({
    String? clinicId,
    String? branchId,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'query($c: String, $b: String) { listClinicAuditLogs(clinicId: $c, branchId: $b) }',
      fieldName: 'listClinicAuditLogs',
      variables: {
        if (clinicId != null && clinicId.isNotEmpty) 'c': clinicId,
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
      },
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => AuditLogModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? branchId,
    String? fromDate,
    String? toDate,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'query($c: String, $b: String, $f: String, $t: String) { getClinicReports(clinicId: $c, branchId: $b, fromDate: $f, toDate: $t) }',
      fieldName: 'getClinicReports',
      variables: {
        if (clinicId != null && clinicId.isNotEmpty) 'c': clinicId,
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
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

/// Repository provider for admin and branch operations.
final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AmplifyAdminRepository(
    ref.watch(amplifyServiceProvider),
    () => ref.read(activeBranchIdProvider),
  ),
);

/// Assigned active branches for the signed-in user (or clinic branches for Admins).
final myBranchesProvider = FutureProvider.autoDispose<List<BranchModel>>((
  ref,
) async {
  final session = ref.watch(authControllerProvider).valueOrNull;
  if (session == null || session.role == ClinicRole.platformAdmin) {
    return const [];
  }
  return ref.watch(adminRepositoryProvider).listMyBranches();
});

/// Signed-in clinic & active branch settings provider.
final clinicSettingsProvider = FutureProvider.autoDispose<ClinicSettingsModel>((
  ref,
) {
  final session = ref.watch(authControllerProvider).valueOrNull;
  final branchId = ref.watch(activeBranchIdProvider);
  if (session == null) {
    return const ClinicSettingsModel(
      clinicId: '',
      name: 'VEAYOS Clinic',
      defaultConsultFeePaise: 50000,
    );
  }
  return ref
      .watch(adminRepositoryProvider)
      .getClinicSettings(branchId: branchId);
});
