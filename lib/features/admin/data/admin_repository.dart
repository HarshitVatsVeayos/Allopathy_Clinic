// File: lib/features/admin/data/admin_repository.dart
// Purpose: Admin repository for Clinic settings, Staff management, and AuditLog viewing.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/admin_models.dart';

/// Contract for Admin clinic, staff, and audit operations.
abstract class AdminRepository {
  /// Reads clinic settings for the signed-in user's clinic.
  Future<ClinicSettingsModel> getClinicSettings();

  /// Updates clinic settings (Admin only).
  Future<ClinicSettingsModel> updateClinicSettings({
    required String name,
    required int defaultConsultFeePaise,
    String? gstin,
  });

  /// Lists clinic staff (Admin only).
  Future<List<StaffModel>> listStaff();

  /// Creates a staff record (Admin only).
  Future<StaffModel> createStaff({
    required String name,
    required String email,
    required String role,
    String? regNumber,
  });

  /// Lists server-written audit logs (Admin only).
  Future<List<AuditLogModel>> listAuditLogs();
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
    return ClinicSettingsModel.fromJson(
      Map<String, dynamic>.from(data as Map? ?? {}),
    );
  }

  @override
  Future<ClinicSettingsModel> updateClinicSettings({
    required String name,
    required int defaultConsultFeePaise,
    String? gstin,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { updateClinicSettings(payloadJson: $p) }',
      fieldName: 'updateClinicSettings',
      variables: {
        'p': jsonEncode({
          'name': name,
          'defaultConsultFeePaise': defaultConsultFeePaise,
          if (gstin != null && gstin.isNotEmpty) 'gstin': gstin,
        }),
      },
      isMutation: true,
    );
    return ClinicSettingsModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<StaffModel>> listStaff() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listClinicStaff }',
      fieldName: 'listClinicStaff',
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => StaffModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<StaffModel> createStaff({
    required String name,
    required String email,
    required String role,
    String? regNumber,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createClinicStaff(payloadJson: $p) }',
      fieldName: 'createClinicStaff',
      variables: {
        'p': jsonEncode({
          'name': name,
          'email': email,
          'role': role,
          if (regNumber != null && regNumber.isNotEmpty) 'regNumber': regNumber,
        }),
      },
      isMutation: true,
    );
    return StaffModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<AuditLogModel>> listAuditLogs() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listClinicAuditLogs }',
      fieldName: 'listClinicAuditLogs',
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => AuditLogModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }
}

/// Repository provider for admin operations.
final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AmplifyAdminRepository(ref.watch(amplifyServiceProvider)),
);
