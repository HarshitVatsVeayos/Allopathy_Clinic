// File: lib/features/vitals/data/vitals_repository.dart
// Purpose: Vitals repository communicating with server-enforced AppSync operations.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../admin/data/branch_state.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/vitals_models.dart';

/// Contract for recording and reading patient vitals.
abstract class VitalsRepository {
  /// Records a new vitals entry (Doctor or Receptionist only).
  Future<VitalsModel> recordVitals({
    required String patientId,
    int? bpSystolic,
    int? bpDiastolic,
    int? pulseBpm,
    double? tempF,
    int? spo2Pct,
    double? weightKg,
    double? heightCm,
    double? bloodSugarMgDl,
    String? sugarType,
  });

  /// Lists historical vitals for a patient (Doctor or Receptionist only).
  Future<List<VitalsModel>> getVitalsHistory(String patientId);
}

/// Amplify AppSync implementation of [VitalsRepository].
class AmplifyVitalsRepository implements VitalsRepository {
  /// Creates an [AmplifyVitalsRepository].
  AmplifyVitalsRepository(this._amplify, [this._readBranchId]);

  final AmplifyService _amplify;
  final String? Function()? _readBranchId;

  @override
  Future<VitalsModel> recordVitals({
    required String patientId,
    int? bpSystolic,
    int? bpDiastolic,
    int? pulseBpm,
    double? tempF,
    int? spo2Pct,
    double? weightKg,
    double? heightCm,
    double? bloodSugarMgDl,
    String? sugarType,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { recordVitalsRecord(payloadJson: $p) }',
      fieldName: 'recordVitalsRecord',
      variables: {
        'p': jsonEncode({
          'patientId': patientId,
          if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
          if (bpSystolic != null) 'bpSystolic': bpSystolic,
          if (bpDiastolic != null) 'bpDiastolic': bpDiastolic,
          if (pulseBpm != null) 'pulseBpm': pulseBpm,
          if (tempF != null) 'tempF': tempF,
          if (spo2Pct != null) 'spo2Pct': spo2Pct,
          if (weightKg != null) 'weightKg': weightKg,
          if (heightCm != null) 'heightCm': heightCm,
          if (bloodSugarMgDl != null) 'bloodSugarMgDl': bloodSugarMgDl,
          if (sugarType != null) 'sugarType': sugarType,
        }),
      },
      isMutation: true,
    );
    return VitalsModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<VitalsModel>> getVitalsHistory(String patientId) async {
    final data = await _amplify.executeGraphQL(
      document: r'query($id: ID!) { getVitalsHistory(patientId: $id) }',
      fieldName: 'getVitalsHistory',
      variables: {'id': patientId},
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => VitalsModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }
}

/// Repository provider for vitals.
final vitalsRepositoryProvider = Provider<VitalsRepository>(
  (ref) => AmplifyVitalsRepository(
    ref.watch(amplifyServiceProvider),
    () => ref.read(activeBranchIdProvider),
  ),
);
