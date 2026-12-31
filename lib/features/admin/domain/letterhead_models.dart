// File: lib/features/admin/domain/letterhead_models.dart
// Purpose: Immutable models for Clinic Letterhead versions, A4 safe writing mm margins, and print overlay config.

import 'dart:typed_data';

/// Server-enforced status of a clinic A4 letterhead template version.
enum ClinicLetterheadStatus {
  awaiting('Awaiting', 'awaiting'),
  approved('Approved', 'approved'),
  archived('Archived', 'archived');

  const ClinicLetterheadStatus(this.wire, this.badgeLabel);
  final String wire;
  final String badgeLabel;

  /// Parses status string from AppSync JSON.
  static ClinicLetterheadStatus fromWire(String? raw) => switch (raw) {
    'Approved' => ClinicLetterheadStatus.approved,
    'Archived' => ClinicLetterheadStatus.archived,
    _ => ClinicLetterheadStatus.awaiting,
  };
}

/// Persisted Clinic Letterhead version with A4 safe writing area margins in millimetres.
class ClinicLetterheadModel {
  /// Creates a [ClinicLetterheadModel].
  const ClinicLetterheadModel({
    required this.id,
    required this.clinicId,
    required this.version,
    required this.status,
    required this.s3Key,
    required this.fileName,
    required this.contentType,
    required this.fileSizeBytes,
    this.headerMm = 80,
    this.footerMm = 28,
    this.leftMm = 24,
    this.rightMm = 24,
    this.approvedByName,
    this.approvedAtIso,
    this.previewUrl,
  });

  /// Parses a letterhead record or pinned print asset from server JSON.
  factory ClinicLetterheadModel.fromJson(Map<String, dynamic> j) =>
      ClinicLetterheadModel(
        id: (j['id'] ?? j['letterheadId'] ?? '').toString(),
        clinicId: (j['clinicId'] ?? '').toString(),
        version: (j['version'] as num?)?.toInt() ?? 1,
        status: ClinicLetterheadStatus.fromWire(j['status'] as String?),
        s3Key: (j['s3Key'] ?? '').toString(),
        fileName: (j['fileName'] ?? 'letterhead.png').toString(),
        contentType: (j['contentType'] ?? 'image/png').toString(),
        fileSizeBytes: (j['fileSizeBytes'] as num?)?.toInt() ?? 0,
        headerMm: (j['headerMm'] as num?)?.toDouble() ?? 80,
        footerMm: (j['footerMm'] as num?)?.toDouble() ?? 28,
        leftMm: (j['leftMm'] as num?)?.toDouble() ?? 24,
        rightMm: (j['rightMm'] as num?)?.toDouble() ?? 24,
        approvedByName: j['approvedByName'] as String?,
        approvedAtIso: j['approvedAt'] as String?,
        previewUrl: (j['previewUrl'] ?? j['imageUrl']) as String?,
      );

  final String id;
  final String clinicId;
  final int version;
  final ClinicLetterheadStatus status;
  final String s3Key;
  final String fileName;
  final String contentType;
  final int fileSizeBytes;
  final double headerMm;
  final double footerMm;
  final double leftMm;
  final double rightMm;
  final String? approvedByName;
  final String? approvedAtIso;
  final String? previewUrl;

  /// Returns an A4-safe copy updated with modified mm margins.
  ClinicLetterheadModel copyWith({
    ClinicLetterheadStatus? status,
    double? headerMm,
    double? footerMm,
    double? leftMm,
    double? rightMm,
    String? previewUrl,
  }) => ClinicLetterheadModel(
    id: id,
    clinicId: clinicId,
    version: version,
    status: status ?? this.status,
    s3Key: s3Key,
    fileName: fileName,
    contentType: contentType,
    fileSizeBytes: fileSizeBytes,
    headerMm: headerMm ?? this.headerMm,
    footerMm: footerMm ?? this.footerMm,
    leftMm: leftMm ?? this.leftMm,
    rightMm: rightMm ?? this.rightMm,
    approvedByName: approvedByName,
    approvedAtIso: approvedAtIso,
    previewUrl: previewUrl ?? this.previewUrl,
  );
}

/// Server response combining the clinic's single active approved template and full version history.
class LetterheadListResult {
  /// Creates a [LetterheadListResult].
  const LetterheadListResult({this.approved, this.versions = const []});

  /// Parses AppSync JSON into [LetterheadListResult].
  factory LetterheadListResult.fromJson(Map<String, dynamic> j) =>
      LetterheadListResult(
        approved: j['approved'] is Map
            ? ClinicLetterheadModel.fromJson(
                Map<String, dynamic>.from(j['approved'] as Map),
              )
            : null,
        versions: (j['versions'] as List<dynamic>? ?? [])
            .map(
              (e) =>
                  ClinicLetterheadModel.fromJson(Map<String, dynamic>.from(e)),
            )
            .toList(),
      );

  final ClinicLetterheadModel? approved;
  final List<ClinicLetterheadModel> versions;
}

/// Pre-signed S3 upload ticket returned by `createLetterheadUploadUrl`.
class LetterheadUploadTicket {
  /// Creates a [LetterheadUploadTicket].
  const LetterheadUploadTicket({
    required this.s3Key,
    required this.uploadUrl,
    required this.contentType,
    required this.fileSizeBytes,
  });

  /// Parses server upload ticket JSON.
  factory LetterheadUploadTicket.fromJson(Map<String, dynamic> j) =>
      LetterheadUploadTicket(
        s3Key: (j['s3Key'] ?? '').toString(),
        uploadUrl: (j['uploadUrl'] ?? '').toString(),
        contentType: (j['contentType'] ?? 'image/png').toString(),
        fileSizeBytes: (j['fileSizeBytes'] as num?)?.toInt() ?? 0,
      );

  final String s3Key;
  final String uploadUrl;
  final String contentType;
  final int fileSizeBytes;
}

/// PDF rendering overlay & safe writing area configuration in millimetres (`210 x 297 mm` A4).
class LetterheadPrintConfig {
  /// Creates a [LetterheadPrintConfig] starting with the standard `(80, 28, 24, 24)` mm box.
  const LetterheadPrintConfig({
    this.letterheadId,
    this.version,
    this.imageBytes,
    this.headerMm = 80,
    this.footerMm = 28,
    this.leftMm = 24,
    this.rightMm = 24,
  });

  final String? letterheadId;
  final int? version;
  final Uint8List? imageBytes;
  final double headerMm;
  final double footerMm;
  final double leftMm;
  final double rightMm;
}
