// File: lib/features/documents/data/document_repository.dart
// Purpose: Doctor-only repository and Riverpod providers for editable templates, visit prefill, signing, and corrections.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../admin/data/branch_state.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/document_models.dart';

/// Contract for clinical certificates and referral letters (Doctor-only on server).
abstract class DocumentRepository {
  /// Lists editable clinic templates optionally filtered by [docType].
  Future<List<DocumentTemplateModel>> listTemplates({ClinicalDocType? docType});

  /// Creates or edits a clinic document template.
  Future<DocumentTemplateModel> saveTemplate({
    String? templateId,
    required ClinicalDocType docType,
    required String name,
    required String titleText,
    required String bodyTemplate,
    bool isActive = true,
  });

  /// Prefills a certificate/referral draft strictly from non-private Visit & Diagnosis data.
  Future<DocumentPrefillModel> prepareFromVisit({
    required String visitId,
    required ClinicalDocType docType,
    String? templateId,
  });

  /// Lists all document versions for [patientId].
  Future<List<ClinicalDocumentModel>> listPatientDocuments(String patientId);

  /// Creates or updates a Draft clinical document (Signed/Superseded docs rejected on server).
  Future<ClinicalDocumentModel> saveDraft({
    String? documentId,
    required String patientId,
    required String visitId,
    String? templateId,
    required ClinicalDocType docType,
    required String title,
    required String bodyText,
    String? diagnosisSummary,
    int? restDays,
    String? unfitFrom,
    String? unfitTo,
    String? fitFrom,
    String? referredTo,
    String? referralReason,
  });

  /// Stamps Doctor registration number and signature, locking the document as Signed.
  Future<ClinicalDocumentModel> signDocument({
    required String documentId,
    String? signatureText,
  });

  /// Atomically supersedes a Signed document and returns Draft v(n+1).
  Future<ClinicalDocumentModel> createCorrection({
    required String documentId,
    required String reason,
  });

  /// Loads Clinic letterhead, Patient details, and document without private notes for A4 PDF printing.
  Future<ClinicalDocumentPrintBundleModel> getPrintBundle(String documentId);
}

/// Amplify AppSync implementation of [DocumentRepository].
class AmplifyDocumentRepository implements DocumentRepository {
  /// Creates an [AmplifyDocumentRepository].
  AmplifyDocumentRepository(this._amplify, [this._readBranchId]);

  final AmplifyService _amplify;
  final String? Function()? _readBranchId;

  @override
  Future<List<DocumentTemplateModel>> listTemplates({
    ClinicalDocType? docType,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'query($dt: String) { listClinicDocumentTemplates(docType: $dt) }',
      fieldName: 'listClinicDocumentTemplates',
      variables: {'dt': docType?.wire},
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => DocumentTemplateModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
  }

  @override
  Future<DocumentTemplateModel> saveTemplate({
    String? templateId,
    required ClinicalDocType docType,
    required String name,
    required String titleText,
    required String bodyTemplate,
    bool isActive = true,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { saveClinicDocumentTemplate(payloadJson: $p) }',
      fieldName: 'saveClinicDocumentTemplate',
      variables: {
        'p': jsonEncode({
          if (templateId != null && templateId.isNotEmpty)
            'templateId': templateId,
          'docType': docType.wire,
          'name': name.trim(),
          'titleText': titleText.trim(),
          'bodyTemplate': bodyTemplate.trim(),
          'isActive': isActive,
        }),
      },
      isMutation: true,
    );
    return DocumentTemplateModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<DocumentPrefillModel> prepareFromVisit({
    required String visitId,
    required ClinicalDocType docType,
    String? templateId,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'query($v: ID!, $dt: String!, $t: ID) { prepareDocumentFromVisit(visitId: $v, docType: $dt, templateId: $t) }',
      fieldName: 'prepareDocumentFromVisit',
      variables: {
        'v': visitId,
        'dt': docType.wire,
        if (templateId != null && templateId.isNotEmpty) 't': templateId,
      },
    );
    return DocumentPrefillModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<List<ClinicalDocumentModel>> listPatientDocuments(
    String patientId,
  ) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'query($p: ID!, $b: String) { listPatientClinicalDocuments(patientId: $p, branchId: $b) }',
      fieldName: 'listPatientClinicalDocuments',
      variables: {
        'p': patientId,
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
      },
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => ClinicalDocumentModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
  }

  @override
  Future<ClinicalDocumentModel> saveDraft({
    String? documentId,
    required String patientId,
    required String visitId,
    String? templateId,
    required ClinicalDocType docType,
    required String title,
    required String bodyText,
    String? diagnosisSummary,
    int? restDays,
    String? unfitFrom,
    String? unfitTo,
    String? fitFrom,
    String? referredTo,
    String? referralReason,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { saveClinicalDocumentDraft(payloadJson: $p) }',
      fieldName: 'saveClinicalDocumentDraft',
      variables: {
        'p': jsonEncode({
          if (documentId != null && documentId.isNotEmpty)
            'documentId': documentId,
          'patientId': patientId,
          'visitId': visitId,
          if (templateId != null && templateId.isNotEmpty)
            'templateId': templateId,
          'docType': docType.wire,
          'title': title.trim(),
          'bodyText': bodyText.trim(),
          if (diagnosisSummary != null && diagnosisSummary.trim().isNotEmpty)
            'diagnosisSummary': diagnosisSummary.trim(),
          if (restDays != null) 'restDays': restDays,
          if (unfitFrom != null && unfitFrom.trim().isNotEmpty)
            'unfitFrom': unfitFrom.trim(),
          if (unfitTo != null && unfitTo.trim().isNotEmpty)
            'unfitTo': unfitTo.trim(),
          if (fitFrom != null && fitFrom.trim().isNotEmpty)
            'fitFrom': fitFrom.trim(),
          if (referredTo != null && referredTo.trim().isNotEmpty)
            'referredTo': referredTo.trim(),
          if (referralReason != null && referralReason.trim().isNotEmpty)
            'referralReason': referralReason.trim(),
        }),
      },
      isMutation: true,
    );
    return ClinicalDocumentModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<ClinicalDocumentModel> signDocument({
    required String documentId,
    String? signatureText,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $s: String) { signClinicalDocument(documentId: $id, signatureText: $s) }',
      fieldName: 'signClinicalDocument',
      variables: {
        'id': documentId,
        if (signatureText != null && signatureText.trim().isNotEmpty)
          's': signatureText.trim(),
      },
      isMutation: true,
    );
    return ClinicalDocumentModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<ClinicalDocumentModel> createCorrection({
    required String documentId,
    required String reason,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $r: String!) { createClinicalDocumentCorrection(documentId: $id, reason: $r) }',
      fieldName: 'createClinicalDocumentCorrection',
      variables: {'id': documentId, 'r': reason.trim()},
      isMutation: true,
    );
    return ClinicalDocumentModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<ClinicalDocumentPrintBundleModel> getPrintBundle(
    String documentId,
  ) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'query($id: ID!) { getClinicalDocumentPrintBundle(documentId: $id) }',
      fieldName: 'getClinicalDocumentPrintBundle',
      variables: {'id': documentId},
    );
    return ClinicalDocumentPrintBundleModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }
}

/// Repository provider for Doctor clinical certificates & referrals.
final documentRepositoryProvider = Provider<DocumentRepository>(
  (ref) => AmplifyDocumentRepository(
    ref.watch(amplifyServiceProvider),
    () => ref.read(activeBranchIdProvider),
  ),
);

/// Lists editable document templates scoped to a Doctor session.
final documentTemplatesProvider =
    FutureProvider.autoDispose<List<DocumentTemplateModel>>((ref) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      if (session == null || session.role != ClinicRole.doctor) {
        return const [];
      }
      return ref.watch(documentRepositoryProvider).listTemplates();
    });

/// Lists clinical document versions for [patientId] scoped to Doctor session & active branch.
final patientDocumentsProvider = FutureProvider.autoDispose
    .family<List<ClinicalDocumentModel>, String>((ref, patientId) async {
      if (patientId.trim().isEmpty) return const [];
      final session = ref.watch(authControllerProvider).valueOrNull;
      ref.watch(activeBranchIdProvider);
      if (session == null || session.role != ClinicRole.doctor) {
        return const [];
      }
      return ref
          .watch(documentRepositoryProvider)
          .listPatientDocuments(patientId);
    });
