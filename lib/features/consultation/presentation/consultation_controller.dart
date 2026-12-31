// File: lib/features/consultation/presentation/consultation_controller.dart
// Purpose: Riverpod controller managing Consultation state, encrypted autosave, and online sync.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/widgets/veayos_connection_bar.dart';
import '../../admin/data/onboarding_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../patients/data/patient_repository.dart';
import '../../patients/domain/patient_models.dart';
import '../../vitals/data/vitals_repository.dart';
import '../../vitals/domain/vitals_models.dart';
import '../data/allergy_checker.dart';
import '../data/consultation_repository.dart';
import '../data/medicine_master.dart';
import '../domain/consultation_models.dart';

/// Immutable UI state for [ConsultationController].
class ConsultationState {
  /// Creates a [ConsultationState].
  const ConsultationState({
    required this.draft,
    this.patient,
    this.history = const PatientClinicalHistory(),
    this.vitals = const [],
    this.templates = const [],
    this.medicines = kLabelledTestMedicines,
    this.favouriteMedicineIds = const {},
    this.syncStatus = ConsultationSyncStatus.synced,
    this.isLoading = true,
    this.errorMessage,
    this.selectedTab = 0,
    this.aiEnabled = false,
    this.aiExpandedAtMedium = false,
  });

  /// Returns an updated copy.
  ConsultationState copyWith({
    ConsultationDraft? draft,
    PatientModel? patient,
    PatientClinicalHistory? history,
    List<VitalsModel>? vitals,
    List<PrescriptionTemplateModel>? templates,
    List<MedicineMasterItem>? medicines,
    Set<String>? favouriteMedicineIds,
    ConsultationSyncStatus? syncStatus,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    int? selectedTab,
    bool? aiEnabled,
    bool? aiExpandedAtMedium,
  }) => ConsultationState(
    draft: draft ?? this.draft,
    patient: patient ?? this.patient,
    history: history ?? this.history,
    vitals: vitals ?? this.vitals,
    templates: templates ?? this.templates,
    medicines: medicines ?? this.medicines,
    favouriteMedicineIds: favouriteMedicineIds ?? this.favouriteMedicineIds,
    syncStatus: syncStatus ?? this.syncStatus,
    isLoading: isLoading ?? this.isLoading,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    selectedTab: selectedTab ?? this.selectedTab,
    aiEnabled: aiEnabled ?? this.aiEnabled,
    aiExpandedAtMedium: aiExpandedAtMedium ?? this.aiExpandedAtMedium,
  );

  final ConsultationDraft draft;
  final PatientModel? patient;
  final PatientClinicalHistory history;
  final List<VitalsModel> vitals;
  final List<PrescriptionTemplateModel> templates;
  final List<MedicineMasterItem> medicines;
  final Set<String> favouriteMedicineIds;
  final ConsultationSyncStatus syncStatus;
  final bool isLoading;
  final String? errorMessage;
  final int selectedTab;
  final bool aiEnabled;
  final bool aiExpandedAtMedium;
}

/// Manages consultation drafts, per-doctor note mode, encrypted storage, and sync.
class ConsultationController extends StateNotifier<ConsultationState> {
  /// Creates a [ConsultationController] for [patientId].
  ConsultationController(this._ref, this.patientId)
    : super(ConsultationState(draft: ConsultationDraft(patientId: patientId))) {
    _load();
    _ref.listen<VeayosConnectionState>(connectivityProvider, (prev, next) {
      if (next == VeayosConnectionState.online && state.draft.queuedForSync) {
        syncDraft();
      }
    });
  }

  final Ref _ref;
  final String patientId;
  Timer? _syncDebounce;

  String get _clinicId =>
      _ref.read(authControllerProvider).valueOrNull?.clinicId ?? 'clinic-a';
  String get _doctorId =>
      _ref.read(authControllerProvider).valueOrNull?.userId ?? 'doctor';

  Future<void> _load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final store = _ref.read(encryptedDraftStoreProvider);
      final mode = await store.loadDoctorNoteMode(_doctorId);
      final localDraft = await store.loadDraft(_clinicId, patientId);
      final favs = await store.loadDoctorFavouriteMedicines(_doctorId);

      final patients = await _ref
          .read(patientRepositoryProvider)
          .listPatients();
      final patient = patients.where((p) => p.id == patientId).firstOrNull;
      final history = await _ref
          .read(patientRepositoryProvider)
          .getClinicalHistory(patientId);
      final vitals = await _ref
          .read(vitalsRepositoryProvider)
          .getVitalsHistory(patientId);
      final consultRepo = _ref.read(consultationRepositoryProvider);
      final templates = await consultRepo.listTemplates();
      List<MedicineMasterItem> medicines = kLabelledTestMedicines;
      try {
        medicines = await consultRepo.listMedicines();
      } catch (_) {
        // Offline or unreachable catalog falls back to labelled TEST data only.
        medicines = kLabelledTestMedicines;
      }

      final draft = (localDraft ?? ConsultationDraft(patientId: patientId))
          .copyWith(noteMode: localDraft?.noteMode ?? mode);

      state = state.copyWith(
        patient: patient,
        history: history,
        vitals: vitals,
        templates: templates,
        medicines: medicines,
        favouriteMedicineIds: favs,
        draft: draft,
        syncStatus: draft.queuedForSync
            ? ConsultationSyncStatus.savedLocallyQueued
            : ConsultationSyncStatus.synced,
        isLoading: false,
      );

      if (draft.queuedForSync &&
          _ref.read(connectivityProvider) == VeayosConnectionState.online) {
        unawaited(syncDraft());
      }
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
    }
  }

  /// Reloads patient context and vitals.
  Future<void> reload() => _load();

  /// Switches active consultation section (0..6) via click, scroll, or shortcut.
  void selectTab(int index) =>
      state = state.copyWith(selectedTab: index.clamp(0, 6));

  /// Toggles Medicine AI rail on or off.
  void toggleAiEnabled(bool enabled) =>
      state = state.copyWith(aiEnabled: enabled);

  /// Records an allergy on the patient's chart directly from Consultation and refreshes history.
  Future<void> addPatientAllergy({
    required String allergen,
    String type = 'Drug',
    String severity = 'Severe',
  }) async {
    final trimmed = allergen.trim();
    if (trimmed.isEmpty) return;
    try {
      final repo = _ref.read(patientRepositoryProvider);
      await repo.addAllergy(
        patientId: patientId,
        allergen: trimmed,
        type: type,
        severity: severity,
      );
      final refreshed = await repo.getClinicalHistory(patientId);
      state = state.copyWith(history: refreshed, clearError: true);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  /// Toggles a medicine as a doctor favourite and persists in encrypted local storage.
  Future<void> toggleFavouriteMedicine(String medicineId) async {
    final next = {...state.favouriteMedicineIds};
    if (!next.add(medicineId)) {
      next.remove(medicineId);
    }
    state = state.copyWith(favouriteMedicineIds: next);
    await _ref
        .read(encryptedDraftStoreProvider)
        .saveDoctorFavouriteMedicines(_doctorId, next);
  }

  /// Expands or collapses the 48px AI rail overlay on 1366px screens.
  void toggleAiOverlay() =>
      state = state.copyWith(aiExpandedAtMedium: !state.aiExpandedAtMedium);

  /// Remembers Structured vs Free text mode per doctor in encrypted local storage.
  Future<void> setNoteMode(ConsultationNoteMode mode) async {
    await _ref
        .read(encryptedDraftStoreProvider)
        .saveDoctorNoteMode(_doctorId, mode);
    await updateDraft(state.draft.copyWith(noteMode: mode));
  }

  /// Autosaves every edit into encrypted local storage immediately and queues remote sync.
  Future<void> updateDraft(ConsultationDraft next) async {
    final nowIso = DateTime.now().toIso8601String();
    final queued = next.copyWith(queuedForSync: true, updatedAtIso: nowIso);
    state = state.copyWith(
      draft: queued,
      syncStatus: ConsultationSyncStatus.savedLocallyQueued,
      clearError: true,
    );
    await _ref.read(encryptedDraftStoreProvider).saveDraft(_clinicId, queued);

    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(milliseconds: 900), () {
      if (_ref.read(connectivityProvider) == VeayosConnectionState.online) {
        syncDraft();
      }
    });
  }

  /// Syncs the locally encrypted draft to AppSync/DynamoDB when online.
  Future<void> syncDraft() async {
    if (_ref.read(connectivityProvider) == VeayosConnectionState.offline) {
      state = state.copyWith(
        syncStatus: ConsultationSyncStatus.savedLocallyQueued,
      );
      return;
    }
    state = state.copyWith(syncStatus: ConsultationSyncStatus.syncing);
    try {
      final synced = await _ref
          .read(consultationRepositoryProvider)
          .saveDraftRemote(state.draft);
      await _ref.read(encryptedDraftStoreProvider).saveDraft(_clinicId, synced);
      List<MedicineMasterItem> meds = state.medicines;
      if (state.draft.rxLines.isNotEmpty) {
        try {
          meds = await _ref
              .read(consultationRepositoryProvider)
              .listMedicines();
        } catch (_) {}
      }
      state = state.copyWith(
        draft: synced,
        medicines: meds,
        syncStatus: ConsultationSyncStatus.synced,
      );
    } catch (e) {
      state = state.copyWith(
        syncStatus: ConsultationSyncStatus.syncError,
        errorMessage: 'Saved locally encrypted; sync pending: $e',
      );
    }
  }

  /// Allows Doctor to record a new vitals reading inline during Examination.
  Future<void> addDoctorVitals({
    int? bpSystolic,
    int? bpDiastolic,
    int? pulseBpm,
    double? tempF,
    int? spo2Pct,
    double? weightKg,
  }) async {
    try {
      final added = await _ref
          .read(vitalsRepositoryProvider)
          .recordVitals(
            patientId: patientId,
            bpSystolic: bpSystolic,
            bpDiastolic: bpDiastolic,
            pulseBpm: pulseBpm,
            tempF: tempF,
            spo2Pct: spo2Pct,
            weightKg: weightKg,
          );
      state = state.copyWith(
        vitals: [...state.vitals, added],
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  /// Applies a doctor template to advice and draft prescription lines.
  Future<void> applyTemplate(PrescriptionTemplateModel template) async {
    await updateDraft(
      state.draft.copyWith(
        advice: template.advice.isNotEmpty
            ? template.advice
            : state.draft.advice,
        rxLines: [...state.draft.rxLines, ...template.items],
      ),
    );
  }

  /// Saves the current advice & Rx lines as a reusable doctor template.
  Future<void> saveAsTemplate(String name) async {
    if (name.trim().isEmpty) return;
    try {
      final saved = await _ref
          .read(consultationRepositoryProvider)
          .saveTemplate(
            name: name.trim(),
            advice: state.draft.advice,
            items: state.draft.rxLines,
          );
      state = state.copyWith(
        templates: [...state.templates, saved],
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  /// Discards local encrypted draft and resets fields.
  Future<void> discardDraft() async {
    await _ref
        .read(encryptedDraftStoreProvider)
        .deleteDraft(_clinicId, patientId);
    final mode = await _ref
        .read(encryptedDraftStoreProvider)
        .loadDoctorNoteMode(_doctorId);
    state = state.copyWith(
      draft: ConsultationDraft(patientId: patientId, noteMode: mode),
      syncStatus: ConsultationSyncStatus.synced,
      clearError: true,
    );
  }

  /// Syncs draft, checks allergies, and signs/locks the visit and prescription on the server.
  Future<void> signAndPrint() async {
    // Why: Prevent signing a matched allergy without an explicit clinician override reason.
    final allergyHits = AllergyChecker.findMatches(
      allergies: state.history.allergies,
      lines: state.draft.rxLines,
    );
    final override = state.draft.allergyOverrideReason.trim();
    if (allergyHits.isNotEmpty && override.isEmpty) {
      state = state.copyWith(
        selectedTab: 4,
        errorMessage:
            'Recorded allergy matches prescribed medicine. Confirm with an allergy override reason before signing.',
      );
      return;
    }

    await syncDraft();
    final visitId = state.draft.visitId;
    if (visitId == null) {
      state = state.copyWith(
        errorMessage: 'Must be online to sync and sign the visit.',
      );
      return;
    }
    try {
      final repo = _ref.read(consultationRepositoryProvider);
      if (!state.draft.noMedicines && state.draft.rxLines.isNotEmpty) {
        await repo.createAndSignPrescription(
          visitId: visitId,
          patientId: patientId,
          items: state.draft.rxLines,
          allergyOverrideReason: override.isEmpty ? null : override,
        );
      }
      await repo.signVisitRemote(visitId);
      final signed = state.draft.copyWith(
        visitStatus: 'Signed',
        queuedForSync: false,
      );
      await _ref.read(encryptedDraftStoreProvider).saveDraft(_clinicId, signed);
      List<MedicineMasterItem> meds = state.medicines;
      try {
        meds = await repo.listMedicines();
      } catch (_) {}
      state = state.copyWith(
        draft: signed,
        medicines: meds,
        syncStatus: ConsultationSyncStatus.synced,
        clearError: true,
      );
      // Why: Keep /print-rx and /records immediately populated for Signed visits (with or without Rx lines).
      _ref.invalidate(printableFinalisedItemsProvider);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  /// Creates an amended v2+ Draft from the Signed visit so the Doctor can edit and re-sign.
  Future<void> createAmendment() async {
    if (state.draft.visitStatus != 'Signed') return;
    try {
      final repo = _ref.read(consultationRepositoryProvider);
      final amended = await repo.createVisitCorrectionRemote(state.draft);
      await _ref
          .read(encryptedDraftStoreProvider)
          .saveDraft(_clinicId, amended);
      state = state.copyWith(
        draft: amended,
        syncStatus: ConsultationSyncStatus.synced,
        clearError: true,
      );
      _ref.invalidate(printableFinalisedItemsProvider);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  @override
  void dispose() {
    _syncDebounce?.cancel();
    super.dispose();
  }
}

/// Family provider keyed by `patientId` for the Consultation workspace.
final consultationControllerProvider = StateNotifierProvider.autoDispose
    .family<ConsultationController, ConsultationState, String>(
      (ref, patientId) => ConsultationController(ref, patientId),
    );
