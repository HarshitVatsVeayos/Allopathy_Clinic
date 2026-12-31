// File: lib/features/documents/domain/document_models.dart
// Purpose: Immutable models for Medical Certificates, Fitness Certificates, Referral Letters, and templates.

import '../../admin/domain/admin_models.dart';
import '../../admin/domain/letterhead_models.dart';
import '../../patients/domain/patient_models.dart';

/// Supported clinical certificate and referral document categories.
enum ClinicalDocType {
  medicalCertificate('MedicalCertificate', 'Medical Certificate'),
  fitnessCertificate('FitnessCertificate', 'Fitness Certificate'),
  referralLetter('ReferralLetter', 'Referral Letter');

  const ClinicalDocType(this.wire, this.label);
  final String wire;
  final String label;

  /// Resolves enum from AppSync wire string cleanly.
  static ClinicalDocType fromWire(String? raw) => values.firstWhere(
    (e) => e.wire == raw,
    orElse: () => ClinicalDocType.medicalCertificate,
  );
}

/// Editable clinic template managed by the Doctor.
class DocumentTemplateModel {
  /// Creates a [DocumentTemplateModel].
  const DocumentTemplateModel({
    required this.id,
    required this.clinicId,
    required this.docType,
    required this.name,
    required this.titleText,
    required this.bodyTemplate,
    required this.isActive,
  });

  /// Parses AppSync JSON into a [DocumentTemplateModel].
  factory DocumentTemplateModel.fromJson(Map<String, dynamic> j) =>
      DocumentTemplateModel(
        id: (j['id'] ?? '').toString(),
        clinicId: (j['clinicId'] ?? '').toString(),
        docType: ClinicalDocType.fromWire(j['docType'] as String?),
        name: (j['name'] ?? '').toString(),
        titleText: (j['titleText'] ?? '').toString(),
        bodyTemplate: (j['bodyTemplate'] ?? '').toString(),
        isActive: j['isActive'] != false,
      );

  final String id;
  final String clinicId;
  final ClinicalDocType docType;
  final String name;
  final String titleText;
  final String bodyTemplate;
  final bool isActive;
}

/// Prefilled content derived strictly from non-private Visit & Diagnosis fields.
class DocumentPrefillModel {
  /// Creates a [DocumentPrefillModel].
  const DocumentPrefillModel({
    required this.patientId,
    required this.visitId,
    required this.docType,
    required this.title,
    required this.bodyText,
    required this.diagnosisSummary,
    required this.doctorName,
    required this.doctorRegNumber,
    this.templateId,
  });

  /// Parses AppSync JSON into a [DocumentPrefillModel].
  factory DocumentPrefillModel.fromJson(Map<String, dynamic> j) =>
      DocumentPrefillModel(
        patientId: (j['patientId'] ?? '').toString(),
        visitId: (j['visitId'] ?? '').toString(),
        templateId: j['templateId'] as String?,
        docType: ClinicalDocType.fromWire(j['docType'] as String?),
        title: (j['title'] ?? '').toString(),
        bodyText: (j['bodyText'] ?? '').toString(),
        diagnosisSummary: (j['diagnosisSummary'] ?? '').toString(),
        doctorName: (j['doctorName'] ?? '').toString(),
        doctorRegNumber: (j['doctorRegNumber'] ?? '').toString(),
      );

  final String patientId;
  final String visitId;
  final String? templateId;
  final ClinicalDocType docType;
  final String title;
  final String bodyText;
  final String diagnosisSummary;
  final String doctorName;
  final String doctorRegNumber;
}

/// Server-tracked Medical Certificate, Fitness Certificate, or Referral Letter.
/// Signed documents are locked; corrections create a new Draft version.
class ClinicalDocumentModel {
  /// Creates a [ClinicalDocumentModel].
  const ClinicalDocumentModel({
    required this.id,
    required this.clinicId,
    required this.patientId,
    required this.visitId,
    required this.docType,
    required this.version,
    required this.status,
    required this.title,
    required this.bodyText,
    this.templateId,
    this.parentDocumentId,
    this.diagnosisSummary,
    this.restDays,
    this.unfitFrom,
    this.unfitTo,
    this.fitFrom,
    this.referredTo,
    this.referralReason,
    this.doctorName,
    this.doctorRegNumber,
    this.signatureLabel,
    this.signedAtIso,
    this.correctionReason,
  });

  /// Parses AppSync JSON into a [ClinicalDocumentModel].
  factory ClinicalDocumentModel.fromJson(Map<String, dynamic> j) =>
      ClinicalDocumentModel(
        id: (j['id'] ?? '').toString(),
        clinicId: (j['clinicId'] ?? '').toString(),
        patientId: (j['patientId'] ?? '').toString(),
        visitId: (j['visitId'] ?? '').toString(),
        templateId: j['templateId'] as String?,
        docType: ClinicalDocType.fromWire(j['docType'] as String?),
        version: (j['version'] as num?)?.toInt() ?? 1,
        parentDocumentId: j['parentDocumentId'] as String?,
        status: (j['status'] ?? 'Draft').toString(),
        title: (j['title'] ?? '').toString(),
        bodyText: (j['bodyText'] ?? '').toString(),
        diagnosisSummary: j['diagnosisSummary'] as String?,
        restDays: (j['restDays'] as num?)?.toInt(),
        unfitFrom: j['unfitFrom'] as String?,
        unfitTo: j['unfitTo'] as String?,
        fitFrom: j['fitFrom'] as String?,
        referredTo: j['referredTo'] as String?,
        referralReason: j['referralReason'] as String?,
        doctorName: j['doctorName'] as String?,
        doctorRegNumber: j['doctorRegNumber'] as String?,
        signatureLabel: j['signatureLabel'] as String?,
        signedAtIso: j['signedAt'] as String?,
        correctionReason: j['correctionReason'] as String?,
      );

  final String id;
  final String clinicId;
  final String patientId;
  final String visitId;
  final String? templateId;
  final ClinicalDocType docType;
  final int version;
  final String? parentDocumentId;
  final String status;
  final String title;
  final String bodyText;
  final String? diagnosisSummary;
  final int? restDays;
  final String? unfitFrom;
  final String? unfitTo;
  final String? fitFrom;
  final String? referredTo;
  final String? referralReason;
  final String? doctorName;
  final String? doctorRegNumber;
  final String? signatureLabel;
  final String? signedAtIso;
  final String? correctionReason;

  /// True only while the current version is still editable (`Draft`).
  bool get isDraft => status == 'Draft';

  /// True when signed and immutable on the server.
  bool get isSigned => status == 'Signed';
}

/// Strictly non-private print bundle passed into A4 PDF rendering (never carries privateNote).
class ClinicalDocumentPrintBundleModel {
  /// Creates a [ClinicalDocumentPrintBundleModel].
  const ClinicalDocumentPrintBundleModel({
    required this.clinic,
    required this.patient,
    required this.document,
    this.letterhead,
  });

  /// Parses AppSync JSON into a [ClinicalDocumentPrintBundleModel].
  factory ClinicalDocumentPrintBundleModel.fromJson(Map<String, dynamic> j) =>
      ClinicalDocumentPrintBundleModel(
        clinic: ClinicSettingsModel.fromJson(
          Map<String, dynamic>.from(j['clinic'] as Map),
        ),
        patient: PatientModel.fromJson(
          Map<String, dynamic>.from(j['patient'] as Map),
        ),
        document: ClinicalDocumentModel.fromJson(
          Map<String, dynamic>.from(j['document'] as Map),
        ),
        letterhead: j['letterhead'] is Map
            ? ClinicLetterheadModel.fromJson(
                Map<String, dynamic>.from(j['letterhead'] as Map),
              )
            : null,
      );

  final ClinicSettingsModel clinic;
  final PatientModel patient;
  final ClinicalDocumentModel document;
  final ClinicLetterheadModel? letterhead;
}

/// UI form payload passed from [DocumentEditorForm] when saving a clinical document draft.
class DocumentDraftInput {
  /// Creates a [DocumentDraftInput].
  const DocumentDraftInput({
    this.documentId,
    required this.patientId,
    required this.visitId,
    this.templateId,
    required this.docType,
    required this.title,
    required this.bodyText,
    this.diagnosisSummary,
    this.restDays,
    this.unfitFrom,
    this.unfitTo,
    this.fitFrom,
    this.referredTo,
    this.referralReason,
  });

  final String? documentId;
  final String patientId;
  final String visitId;
  final String? templateId;
  final ClinicalDocType docType;
  final String title;
  final String bodyText;
  final String? diagnosisSummary;
  final int? restDays;
  final String? unfitFrom;
  final String? unfitTo;
  final String? fitFrom;
  final String? referredTo;
  final String? referralReason;
}
