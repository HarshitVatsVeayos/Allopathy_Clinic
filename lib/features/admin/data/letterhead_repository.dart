// File: lib/features/admin/data/letterhead_repository.dart
// Purpose: AppSync + private S3 repository for uploading, validating, configuring mm margins, approving, and fetching ClinicLetterhead overlays.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/network/amplify_service.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/letterhead_models.dart';

/// Contract for Clinic A4 letterhead upload, margin tuning, approval, and byte fetching.
abstract class LetterheadRepository {
  /// Requests a short-lived private S3 upload URL (`PNG`/`JPG` up to 5 MB).
  Future<LetterheadUploadTicket> createUploadUrl({
    required String fileName,
    required String contentType,
    required int fileSizeBytes,
  });

  /// Uploads raw image bytes directly to the pre-signed private S3 URL.
  Future<void> uploadBytesToPresignedUrl({
    required String uploadUrl,
    required String contentType,
    required Uint8List bytes,
  });

  /// Verifies the S3 object server-side and saves a new `Awaiting` version.
  Future<ClinicLetterheadModel> saveUploadedVersion({
    required String s3Key,
    required String fileName,
    required String contentType,
    required int fileSizeBytes,
    double headerMm = 80,
    double footerMm = 28,
    double leftMm = 24,
    double rightMm = 24,
  });

  /// Saves adjusted A4 mm margins on an existing letterhead version.
  Future<ClinicLetterheadModel> updateMargins({
    required String letterheadId,
    required double headerMm,
    required double footerMm,
    required double leftMm,
    required double rightMm,
  });

  /// Approves [letterheadId] and atomically archives any previously `Approved` version.
  Future<ClinicLetterheadModel> approveVersion(String letterheadId);

  /// Lists clinic letterhead versions plus the active `Approved` template.
  Future<LetterheadListResult> listClinicLetterheads();

  /// Downloads letterhead image bytes from [url] cleanly (returning `null` if unavailable).
  Future<Uint8List?> fetchImageBytes(String? url);
}

/// Amplify AppSync + S3 implementation of [LetterheadRepository].
class AmplifyLetterheadRepository implements LetterheadRepository {
  /// Creates an [AmplifyLetterheadRepository].
  AmplifyLetterheadRepository(this._amplify);

  final AmplifyService _amplify;
  final Map<String, Uint8List> _byteCache = <String, Uint8List>{};

  @override
  Future<LetterheadUploadTicket> createUploadUrl({
    required String fileName,
    required String contentType,
    required int fileSizeBytes,
  }) async {
    final data = await _amplify.executeGraphQL(
      document: r'''
        mutation CreateLhUpload($payloadJson: AWSJSON!) {
          createLetterheadUploadUrl(payloadJson: $payloadJson)
        }
      ''',
      variables: {
        'payloadJson': jsonEncode({
          'fileName': fileName,
          'contentType': contentType,
          'fileSizeBytes': fileSizeBytes,
        }),
      },
      fieldName: 'createLetterheadUploadUrl',
    );
    return LetterheadUploadTicket.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<void> uploadBytesToPresignedUrl({
    required String uploadUrl,
    required String contentType,
    required Uint8List bytes,
  }) async {
    final resp = await http.put(
      Uri.parse(uploadUrl),
      headers: {'Content-Type': contentType},
      body: bytes,
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception(
        'S3 letterhead upload failed (${resp.statusCode}): ${resp.body}',
      );
    }
  }

  @override
  Future<ClinicLetterheadModel> saveUploadedVersion({
    required String s3Key,
    required String fileName,
    required String contentType,
    required int fileSizeBytes,
    double headerMm = 80,
    double footerMm = 28,
    double leftMm = 24,
    double rightMm = 24,
  }) async {
    final data = await _amplify.executeGraphQL(
      document: r'''
        mutation SaveLhVersion($payloadJson: AWSJSON!) {
          saveLetterheadVersion(payloadJson: $payloadJson)
        }
      ''',
      variables: {
        'payloadJson': jsonEncode({
          's3Key': s3Key,
          'fileName': fileName,
          'contentType': contentType,
          'fileSizeBytes': fileSizeBytes,
          'headerMm': headerMm,
          'footerMm': footerMm,
          'leftMm': leftMm,
          'rightMm': rightMm,
        }),
      },
      fieldName: 'saveLetterheadVersion',
    );
    return ClinicLetterheadModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<ClinicLetterheadModel> updateMargins({
    required String letterheadId,
    required double headerMm,
    required double footerMm,
    required double leftMm,
    required double rightMm,
  }) async {
    final data = await _amplify.executeGraphQL(
      document: r'''
        mutation UpdateLhMargins($payloadJson: AWSJSON!) {
          updateLetterheadMargins(payloadJson: $payloadJson)
        }
      ''',
      variables: {
        'payloadJson': jsonEncode({
          'letterheadId': letterheadId,
          'headerMm': headerMm,
          'footerMm': footerMm,
          'leftMm': leftMm,
          'rightMm': rightMm,
        }),
      },
      fieldName: 'updateLetterheadMargins',
    );
    return ClinicLetterheadModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<ClinicLetterheadModel> approveVersion(String letterheadId) async {
    final data = await _amplify.executeGraphQL(
      document: r'''
        mutation ApproveLh($letterheadId: ID!) {
          approveLetterheadVersion(letterheadId: $letterheadId)
        }
      ''',
      variables: {'letterheadId': letterheadId},
      fieldName: 'approveLetterheadVersion',
    );
    return ClinicLetterheadModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<LetterheadListResult> listClinicLetterheads() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listClinicLetterheadVersions }',
      fieldName: 'listClinicLetterheadVersions',
    );
    if (data == null) return const LetterheadListResult();
    return LetterheadListResult.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<Uint8List?> fetchImageBytes(String? url) async {
    if (url == null || url.isEmpty) return null;
    final cacheKey = Uri.tryParse(url)?.path ?? url;
    final cached = _byteCache[cacheKey];
    if (cached != null && cached.isNotEmpty) return cached;
    final resp = await http.get(Uri.parse(url));
    if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) return null;
    _byteCache[cacheKey] = resp.bodyBytes;
    return resp.bodyBytes;
  }
}

/// Resolves [LetterheadPrintConfig] from a pinned [ClinicLetterheadModel] or clinic active template.
Future<LetterheadPrintConfig?> resolveLetterheadPrintConfig({
  required LetterheadRepository repo,
  ClinicLetterheadModel? explicitOrPinned,
}) async {
  ClinicLetterheadModel? target = explicitOrPinned;
  if (target == null) {
    try {
      final list = await repo.listClinicLetterheads();
      target = list.approved;
    } catch (_) {
      target = null;
    }
  }
  if (target == null) return null;
  Uint8List? bytes;
  if ((target.previewUrl ?? '').isNotEmpty) {
    try {
      bytes = await repo.fetchImageBytes(target.previewUrl);
    } catch (_) {
      bytes = null;
    }
  }
  return LetterheadPrintConfig(
    letterheadId: target.id.isEmpty ? null : target.id,
    version: target.version,
    imageBytes: bytes,
    headerMm: target.headerMm,
    footerMm: target.footerMm,
    leftMm: target.leftMm,
    rightMm: target.rightMm,
  );
}

/// DI provider for [LetterheadRepository].
final letterheadRepositoryProvider = Provider<LetterheadRepository>(
  (ref) => AmplifyLetterheadRepository(ref.watch(amplifyServiceProvider)),
);

/// Clinic-scoped letterhead versions & active approved template, cleared on user/clinic switch.
final clinicLetterheadsProvider =
    FutureProvider.autoDispose<LetterheadListResult>((ref) {
      final session = ref.watch(authControllerProvider).valueOrNull;
      if (session == null) return const LetterheadListResult();
      return ref.watch(letterheadRepositoryProvider).listClinicLetterheads();
    });
