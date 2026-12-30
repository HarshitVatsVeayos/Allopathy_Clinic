// File: lib/features/lab/data/lab_repository.dart
// Purpose: Lab repository for orders, pre-signed private S3 report upload/view, and results.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/network/amplify_service.dart';
import '../../admin/data/branch_state.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/lab_models.dart';
import '../domain/lab_partner_models.dart';

/// Contract for Lab orders, private PDF/JPEG/PNG report uploads, and clinical results.
abstract class LabRepository {
  /// Lists lab orders for the signed-in clinic (optionally filtered by [patientId]).
  Future<List<LabOrderModel>> listOrders({String? patientId});

  /// Creates a new lab order (Doctor only on server).
  Future<LabOrderModel> createOrder({
    required String patientId,
    String? visitId,
    required String testName,
    String category = 'Pathology',
    String priority = 'Routine',
    String? notes,
  });

  /// Updates lab order status (`SampleCollected`, `Completed`, `Cancelled`).
  Future<LabOrderModel> updateOrderStatus({
    required String labOrderId,
    required LabOrderStatus status,
  });

  /// Requests a short-lived pre-signed S3 `PUT` URL (Doctor/Nurse only on server).
  Future<LabUploadTicket> getReportUploadUrl({
    required String labOrderId,
    required String fileName,
    required String contentType,
    required int byteSize,
  });

  /// Uploads bytes to the pre-signed S3 `PUT` URL.
  Future<void> uploadBytesToPresignedUrl({
    required String uploadUrl,
    required String contentType,
    required Uint8List bytes,
  });

  /// Records a lab result and updates the linked order to Completed.
  Future<LabResultModel> recordResult({
    required String labOrderId,
    required String valueText,
    double? valueNumeric,
    String? unit,
    String? referenceRange,
    double? referenceLow,
    double? referenceHigh,
    bool markCritical = false,
    String? reportS3Key,
    String? resultDateIso,
  });

  /// Lists clinical lab results for the clinic or a specific patient (Doctor/Nurse only).
  Future<List<LabResultModel>> listResults({String? patientId});

  /// Requests a short-lived pre-signed S3 `GET` URL for viewing an uploaded report.
  Future<String> getReportViewUrl(String labResultId);

  /// Downloads private report bytes from a pre-signed `GET` URL.
  Future<Uint8List> downloadReportBytes(String viewUrl);

  /// Imports TEST CSV or JSON partner lab results, matching open orders or holding unmatched rows.
  Future<LabImportBatchSummary> importPartnerResults({
    required LabPartnerImportFormat format,
    required String rawPayload,
    String? partnerCode,
  });

  /// Lists clinic/branch partner import rows (optionally filtered by [matchStatus]).
  Future<List<LabImportRowModel>> listLabImports({String? matchStatus});

  /// Manually matches a held partner result to an open same-branch [LabOrderModel].
  Future<LabImportRowModel> resolveLabImport({
    required String importId,
    required String labOrderId,
  });

  /// Rejects a held partner import row without recording a clinical result.
  Future<LabImportRowModel> rejectLabImport({
    required String importId,
    String? reason,
  });
}

/// Amplify AppSync + pre-signed S3 implementation of [LabRepository].
class AmplifyLabRepository implements LabRepository {
  /// Creates an [AmplifyLabRepository].
  AmplifyLabRepository(
    this._amplify, {
    http.Client? httpClient,
    String? Function()? readBranchId,
  }) : _http = httpClient ?? http.Client(),
       _readBranchId = readBranchId;

  final AmplifyService _amplify;
  final http.Client _http;
  final String? Function()? _readBranchId;

  @override
  Future<List<LabOrderModel>> listOrders({String? patientId}) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'query($p: ID, $b: String) { listClinicLabOrders(patientId: $p, branchId: $b) }',
      fieldName: 'listClinicLabOrders',
      variables: {
        'p': patientId,
        if (patientId == null && branchId != null && branchId.isNotEmpty)
          'b': branchId,
      },
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => LabOrderModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<LabOrderModel> createOrder({
    required String patientId,
    String? visitId,
    required String testName,
    String category = 'Pathology',
    String priority = 'Routine',
    String? notes,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createLabOrderRecord(payloadJson: $p) }',
      fieldName: 'createLabOrderRecord',
      variables: {
        'p': jsonEncode({
          'patientId': patientId,
          if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
          if (visitId != null && visitId.trim().isNotEmpty) 'visitId': visitId,
          'testName': testName.trim(),
          'category': category,
          'priority': priority,
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        }),
      },
      isMutation: true,
    );
    return LabOrderModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<LabOrderModel> updateOrderStatus({
    required String labOrderId,
    required LabOrderStatus status,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $s: String!) { updateLabOrderStatus(labOrderId: $id, status: $s) }',
      fieldName: 'updateLabOrderStatus',
      variables: {'id': labOrderId, 's': status.apiValue},
      isMutation: true,
    );
    return LabOrderModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<LabUploadTicket> getReportUploadUrl({
    required String labOrderId,
    required String fileName,
    required String contentType,
    required int byteSize,
  }) async {
    final mime = allowedLabMimeForFileName(fileName);
    // Why: Validate file type client-side before requesting upload URLs from the server.
    if (mime == null || mime != contentType) {
      throw ArgumentError('Only PDF, JPEG, or PNG lab reports are permitted.');
    }
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { getLabReportUploadUrl(payloadJson: $p) }',
      fieldName: 'getLabReportUploadUrl',
      variables: {
        'p': jsonEncode({
          'labOrderId': labOrderId,
          'fileName': fileName.trim(),
          'contentType': contentType,
          'byteSize': byteSize,
        }),
      },
      isMutation: true,
    );
    return LabUploadTicket.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<void> uploadBytesToPresignedUrl({
    required String uploadUrl,
    required String contentType,
    required Uint8List bytes,
  }) async {
    final resp = await _http.put(
      Uri.parse(uploadUrl),
      headers: {'Content-Type': contentType},
      body: bytes,
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception(
        'Private report upload failed (HTTP ${resp.statusCode}).',
      );
    }
  }

  @override
  Future<LabResultModel> recordResult({
    required String labOrderId,
    required String valueText,
    double? valueNumeric,
    String? unit,
    String? referenceRange,
    double? referenceLow,
    double? referenceHigh,
    bool markCritical = false,
    String? reportS3Key,
    String? resultDateIso,
  }) async {
    final data = await _amplify.executeGraphQL(
      document: r'mutation($p: AWSJSON!) { recordLabResult(payloadJson: $p) }',
      fieldName: 'recordLabResult',
      variables: {
        'p': jsonEncode({
          'labOrderId': labOrderId,
          'valueText': valueText.trim(),
          if (valueNumeric != null) 'valueNumeric': valueNumeric,
          if (unit != null && unit.trim().isNotEmpty) 'unit': unit.trim(),
          if (referenceRange != null && referenceRange.trim().isNotEmpty)
            'referenceRange': referenceRange.trim(),
          if (referenceLow != null) 'referenceLow': referenceLow,
          if (referenceHigh != null) 'referenceHigh': referenceHigh,
          if (markCritical) 'abnormalFlag': 'Critical',
          if (reportS3Key != null && reportS3Key.trim().isNotEmpty)
            'reportS3Key': reportS3Key.trim(),
          if (resultDateIso != null && resultDateIso.trim().isNotEmpty)
            'resultDate': resultDateIso.trim(),
        }),
      },
      isMutation: true,
    );
    return LabResultModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<LabResultModel>> listResults({String? patientId}) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'query($p: ID, $b: String) { listPatientLabResults(patientId: $p, branchId: $b) }',
      fieldName: 'listPatientLabResults',
      variables: {
        'p': patientId,
        if (patientId == null && branchId != null && branchId.isNotEmpty)
          'b': branchId,
      },
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => LabResultModel.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  @override
  Future<String> getReportViewUrl(String labResultId) async {
    final data = await _amplify.executeGraphQL(
      document: r'query($id: ID!) { getLabReportViewUrl(labResultId: $id) }',
      fieldName: 'getLabReportViewUrl',
      variables: {'id': labResultId},
    );
    return (Map<String, dynamic>.from(data as Map)['viewUrl'] ?? '').toString();
  }

  @override
  Future<Uint8List> downloadReportBytes(String viewUrl) async {
    final resp = await _http.get(Uri.parse(viewUrl));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Failed to load report (HTTP ${resp.statusCode}).');
    }
    return resp.bodyBytes;
  }

  @override
  Future<LabImportBatchSummary> importPartnerResults({
    required LabPartnerImportFormat format,
    required String rawPayload,
    String? partnerCode,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { importLabPartnerResults(payloadJson: $p) }',
      fieldName: 'importLabPartnerResults',
      variables: {
        'p': jsonEncode({
          'format': format.apiValue,
          'rawPayload': rawPayload,
          if (partnerCode != null && partnerCode.trim().isNotEmpty)
            'partnerCode': partnerCode.trim(),
          if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
        }),
      },
      isMutation: true,
    );
    return LabImportBatchSummary.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<List<LabImportRowModel>> listLabImports({String? matchStatus}) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'query($s: String, $b: String) { listClinicLabImports(matchStatus: $s, branchId: $b) }',
      fieldName: 'listClinicLabImports',
      variables: {
        if (matchStatus != null && matchStatus.isNotEmpty) 's': matchStatus,
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
      },
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) =>
              LabImportRowModel.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  @override
  Future<LabImportRowModel> resolveLabImport({
    required String importId,
    required String labOrderId,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($i: ID!, $o: ID!) { resolveLabPartnerImport(importId: $i, labOrderId: $o) }',
      fieldName: 'resolveLabPartnerImport',
      variables: {'i': importId, 'o': labOrderId},
      isMutation: true,
    );
    return LabImportRowModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<LabImportRowModel> rejectLabImport({
    required String importId,
    String? reason,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($i: ID!, $r: String) { rejectLabPartnerImport(importId: $i, reason: $r) }',
      fieldName: 'rejectLabPartnerImport',
      variables: {
        'i': importId,
        if (reason != null && reason.trim().isNotEmpty) 'r': reason.trim(),
      },
      isMutation: true,
    );
    return LabImportRowModel.fromJson(Map<String, dynamic>.from(data as Map));
  }
}

/// Repository provider for lab orders and clinical results.
final labRepositoryProvider = Provider<LabRepository>(
  (ref) => AmplifyLabRepository(
    ref.watch(amplifyServiceProvider),
    readBranchId: () => ref.read(activeBranchIdProvider),
  ),
);

/// Clinic lab orders scoped to the signed-in session and branch (cleared on sign-out or role switch).
final labOrdersProvider = FutureProvider.autoDispose
    .family<List<LabOrderModel>, String?>((ref, patientId) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      ref.watch(activeBranchIdProvider);
      if (session == null) return const [];
      if (session.role != ClinicRole.doctor &&
          session.role != ClinicRole.nurse &&
          session.role != ClinicRole.receptionist) {
        return const [];
      }
      return ref.watch(labRepositoryProvider).listOrders(patientId: patientId);
    });

/// Clinical lab results scoped to the signed-in Doctor/Nurse session and branch.
final labResultsProvider = FutureProvider.autoDispose
    .family<List<LabResultModel>, String?>((ref, patientId) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      ref.watch(activeBranchIdProvider);
      if (session == null) return const [];
      // Why: Receptionist, Pharmacist, and Admin have zero clinical lab result access.
      if (session.role != ClinicRole.doctor &&
          session.role != ClinicRole.nurse) {
        return const [];
      }
      return ref.watch(labRepositoryProvider).listResults(patientId: patientId);
    });

/// Partner lab import records and unmatched hold queue scoped to signed-in Doctor/Nurse and branch.
final labImportsProvider = FutureProvider.autoDispose<List<LabImportRowModel>>((
  ref,
) async {
  final session = ref.watch(authControllerProvider).valueOrNull;
  ref.watch(activeBranchIdProvider);
  if (session == null) return const [];
  if (session.role != ClinicRole.doctor && session.role != ClinicRole.nurse) {
    return const [];
  }
  return ref.watch(labRepositoryProvider).listLabImports();
});
