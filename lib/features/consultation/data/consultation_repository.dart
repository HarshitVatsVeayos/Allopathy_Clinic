// File: lib/features/consultation/data/consultation_repository.dart
// Purpose: Consultation repository managing remote AppSync persistence and encrypted draft sync.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/consultation_models.dart';
import 'encrypted_draft_store.dart';
import 'icd10_catalog.dart';
import 'medicine_master.dart';

/// Contract for Consultation persistence, templates, and encrypted draft sync.
abstract class ConsultationRepository {
  /// Syncs a draft to the server and returns the updated draft with `visitId`.
  Future<ConsultationDraft> saveDraftRemote(ConsultationDraft draft);

  /// Signs and locks the visit on the server.
  Future<void> signVisitRemote(String visitId);

  /// Creates an amended v2+ Draft from a Signed visit on the server.
  Future<ConsultationDraft> createVisitCorrectionRemote(
    ConsultationDraft current,
  ) async => current.copyWith(
    visitStatus: 'Draft',
    visitVersion: current.visitVersion + 1,
    queuedForSync: false,
  );

  /// Lists the doctor's saved templates.
  Future<List<PrescriptionTemplateModel>> listTemplates();

  /// Saves a doctor template.
  Future<PrescriptionTemplateModel> saveTemplate({
    required String name,
    required String advice,
    required List<DraftRxLine> items,
  });

  /// Fetches visit, diagnoses, prescriptions (and Doctor-only privateNote if Doctor).
  Future<Map<String, dynamic>> getVisitBundle(String visitId) async => const {};

  /// Lists clinic medicines from the Medicine master, merged with clearly labelled TEST entries.
  Future<List<MedicineMasterItem>> listMedicines();

  /// Creates and signs a prescription on the server (server enforces allergy override check).
  Future<void> createAndSignPrescription({
    required String visitId,
    required String patientId,
    required List<DraftRxLine> items,
    String? allergyOverrideReason,
  });
}

/// Amplify AppSync implementation of [ConsultationRepository].
class AmplifyConsultationRepository implements ConsultationRepository {
  /// Creates an [AmplifyConsultationRepository].
  AmplifyConsultationRepository(this._amplify);

  final AmplifyService _amplify;

  @override
  Future<ConsultationDraft> saveDraftRemote(ConsultationDraft draft) async {
    final payload = jsonEncode({
      'patientId': draft.patientId,
      if (draft.visitId != null) 'visitId': draft.visitId,
      'noteMode': draft.noteMode.wireValue,
      'chiefComplaint': draft.noteMode == ConsultationNoteMode.freeText
          ? draft.complaintsFreeText
          : draft.chiefComplaint,
      'onset': draft.onset,
      'duration': draft.duration,
      'severity': draft.severity,
      'aggravatingFactors': draft.aggravatingFactors,
      'relievingFactors': draft.relievingFactors,
      'historyNotes': draft.historyNotes,
      'examinationNotes': draft.examinationNotes,
      'diagnosisText': draft.diagnosisText,
      'icd10Code': draft.icd10Code,
      'advice': draft.advice,
      'followUpDate': draft.noFollowUp ? '' : draft.followUpDate,
      'privateNoteText': draft.privateNoteText,
      'rxLines': draft.noMedicines
          ? const []
          : draft.rxLines.map((e) => e.toJson()).toList(),
    });
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { saveConsultationDraft(payloadJson: $p) }',
      fieldName: 'saveConsultationDraft',
      variables: {'p': payload},
      isMutation: true,
    );
    final map = Map<String, dynamic>.from(data as Map);
    return draft.copyWith(
      visitId: map['id'] as String?,
      visitVersion: (map['version'] as num?)?.toInt() ?? draft.visitVersion,
      visitStatus: map['status'] as String? ?? 'Draft',
      queuedForSync: false,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
  }

  @override
  Future<ConsultationDraft> createVisitCorrectionRemote(
    ConsultationDraft current,
  ) async {
    final visitId = current.visitId;
    if (visitId == null || visitId.isEmpty) return current;
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $c: AWSJSON!) { createVisitCorrection(visitId: $id, changesJson: $c) }',
      fieldName: 'createVisitCorrection',
      variables: {'id': visitId, 'c': '{}'},
      isMutation: true,
    );
    final map = Map<String, dynamic>.from(data as Map);
    return current.copyWith(
      visitId: map['id'] as String? ?? visitId,
      visitVersion:
          (map['version'] as num?)?.toInt() ?? (current.visitVersion + 1),
      visitStatus: map['status'] as String? ?? 'Draft',
      queuedForSync: false,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
  }

  @override
  Future<void> signVisitRemote(String visitId) async {
    await _amplify.executeGraphQL(
      document: r'mutation($id: ID!) { signVisit(visitId: $id) }',
      fieldName: 'signVisit',
      variables: {'id': visitId},
      isMutation: true,
    );
  }

  @override
  Future<Map<String, dynamic>> getVisitBundle(String visitId) async {
    final data = await _amplify.executeGraphQL(
      document: r'query($id: ID!) { getConsultationBundle(visitId: $id) }',
      fieldName: 'getConsultationBundle',
      variables: {'id': visitId},
    );
    return Map<String, dynamic>.from(data as Map);
  }

  @override
  Future<List<PrescriptionTemplateModel>> listTemplates() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listDoctorTemplates }',
      fieldName: 'listDoctorTemplates',
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => PrescriptionTemplateModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
  }

  @override
  Future<PrescriptionTemplateModel> saveTemplate({
    required String name,
    required String advice,
    required List<DraftRxLine> items,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { savePrescriptionTemplate(payloadJson: $p) }',
      fieldName: 'savePrescriptionTemplate',
      variables: {
        'p': jsonEncode({
          'name': name,
          'advice': advice,
          'items': items.map((e) => e.toJson()).toList(),
        }),
      },
      isMutation: true,
    );
    return PrescriptionTemplateModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<List<MedicineMasterItem>> listMedicines() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listClinicMedicines }',
      fieldName: 'listClinicMedicines',
    );
    final serverMeds = (data as List<dynamic>? ?? [])
        .map(
          (e) =>
              MedicineMasterItem.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
    return [...serverMeds, ...kLabelledTestMedicines];
  }

  @override
  Future<void> createAndSignPrescription({
    required String visitId,
    required String patientId,
    required List<DraftRxLine> items,
    String? allergyOverrideReason,
  }) async {
    final draftRes = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createPrescriptionDraft(payloadJson: $p) }',
      fieldName: 'createPrescriptionDraft',
      variables: {
        'p': jsonEncode({
          'visitId': visitId,
          'patientId': patientId,
          'items': items.map((e) => e.toJson()).toList(),
        }),
      },
      isMutation: true,
    );
    final rxId = (draftRes as Map)['id'] as String;
    await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $r: String) { signPrescription(prescriptionId: $id, allergyOverrideReason: $r) }',
      fieldName: 'signPrescription',
      variables: {
        'id': rxId,
        if (allergyOverrideReason != null && allergyOverrideReason.isNotEmpty)
          'r': allergyOverrideReason,
      },
      isMutation: true,
    );
  }
}

/// Encrypted local storage provider (override with [InMemorySecureKvStore] in tests).
final secureKvStoreProvider = Provider<SecureKvStore>(
  (ref) => AmplifyEncryptedKvStore(),
);

/// Encrypted consultation draft store provider.
final encryptedDraftStoreProvider = Provider<EncryptedDraftStore>(
  (ref) => EncryptedDraftStore(ref.watch(secureKvStoreProvider)),
);

/// User-provided ICD-10 catalog provider (defaults to empty — never invents codes).
final icd10CatalogProvider = Provider<Icd10Catalog>(
  (ref) => const Icd10Catalog(),
);

/// Consultation repository provider.
final consultationRepositoryProvider = Provider<ConsultationRepository>(
  (ref) => AmplifyConsultationRepository(ref.watch(amplifyServiceProvider)),
);
