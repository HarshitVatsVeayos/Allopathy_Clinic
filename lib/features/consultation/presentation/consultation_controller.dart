// File: lib/features/consultation/presentation/consultation_controller.dart
// Purpose: Riverpod controller managing Consultation state, encrypted autosave, and online sync.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/widgets/veayos_connection_bar.dart';
import '../../auth/data/auth_repository.dart';
import '../../patients/data/patient_repository.dart';
import '../../patients/domain/patient_models.dart';
import '../../vitals/data/vitals_repository.dart';
import '../../vitals/domain/vitals_models.dart';
import '../data/consultation_repository.dart';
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
    this.syncStatus = ConsultationSyncStatus.synced,
    this.isLoading = true,
    this.errorMessage,
    this.selectedTab = 0,
    this.aiEnabled = true,
    this.aiExpandedAtMedium = false,
  });

  /// Returns an updated copy.
  ConsultationState copyWith({
    ConsultationDraft? draft,
    PatientModel? patient,
    PatientClinicalHistory? history,
    List<VitalsModel>? vitals,
    List<PrescriptionTemplateModel>? templates,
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
      final templates = await _ref
          .read(consultationRepositoryProvider)
          .listTemplates();

      final draft = (localDraft ?? ConsultationDraft(patientId: patientId))
          .copyWith(noteMode: localDraft?.noteMode ?? mode);

      state = state.copyWith(
        patient: patient,
        history: history,
        vitals: vitals,
        templates: templates,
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

  /// Switches tab (0..4) via click or keyboard shortcut.
  void selectTab(int index) =>
      state = state.copyWith(selectedTab: index.clamp(0, 4));

  /// Toggles Medicine AI rail on or off.
  void toggleAiEnabled(bool enabled) =>
      state = state.copyWith(aiEnabled: enabled);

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
      state = state.copyWith(
        draft: synced,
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

  /// Syncs draft and signs/locks the visit on the server.
  Future<void> signAndPrint() async {
    await syncDraft();
    final visitId = state.draft.visitId;
    if (visitId == null) {
      state = state.copyWith(
        errorMessage: 'Must be online to sync and sign the visit.',
      );
      return;
    }
    try {
      await _ref.read(consultationRepositoryProvider).signVisitRemote(visitId);
      final signed = state.draft.copyWith(
        visitStatus: 'Signed',
        queuedForSync: false,
      );
      await _ref.read(encryptedDraftStoreProvider).saveDraft(_clinicId, signed);
      state = state.copyWith(
        draft: signed,
        syncStatus: ConsultationSyncStatus.synced,
        clearError: true,
      );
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
