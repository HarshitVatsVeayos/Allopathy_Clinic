// File: lib/features/consultation/presentation/consultation_screen.dart
// Purpose: Three-column Consultation workspace matching consultation-light/dark HTML and responsive rules.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../admin/data/onboarding_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../lab/presentation/consultation_lab_panel.dart';
import '../../patients/presentation/patient_visit_detail_dialog.dart';
import '../data/consultation_repository.dart';
import '../data/icd10_catalog.dart';
import '../domain/consultation_models.dart';
import 'consultation_ai_rail.dart';
import 'consultation_commit_bar.dart';
import 'consultation_controller.dart';
import 'consultation_form_sections.dart';
import 'consultation_left_rail.dart';
import 'consultation_review_screen.dart';

class _TabIntent extends Intent {
  const _TabIntent(this.index);
  final int index;
}

class _SaveIntent extends Intent {
  const _SaveIntent();
}

class _SignIntent extends Intent {
  const _SignIntent();
}

/// Three-column Consultation workspace (`S6`):
/// - `>= 1400px`: 286px left rail + centre form + 326px AI rail
/// - `900px..1399px` (e.g. 1366px): AI rail collapses to 48px tab with overlay
/// - `< 900px` (phones): stacks into one column
class ConsultationScreen extends ConsumerWidget {
  /// Creates a [ConsultationScreen] for [patientId].
  const ConsultationScreen({super.key, required this.patientId});

  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Consultation restricted',
          message: 'Only Doctors can open the Consultation workspace.',
        ),
      );
    }

    final state = ref.watch(consultationControllerProvider(patientId));
    final ctrl = ref.read(consultationControllerProvider(patientId).notifier);
    final conn = ref.watch(connectivityProvider);
    final baseCatalog = ref.watch(icd10CatalogProvider);
    final clinicPresets = ref.watch(clinicPresetsProvider).valueOrNull;
    final seenCodes = {for (final e in baseCatalog.entries) e.code};
    final icdCatalog = Icd10Catalog(
      entries: [
        ...baseCatalog.entries,
        if (clinicPresets != null)
          for (final d in clinicPresets.diagnosisPresets)
            if (seenCodes.add(d.code)) Icd10Entry(code: d.code, title: d.name),
      ],
    );
    final isOffline = conn == VeayosConnectionState.offline;

    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        const SingleActivator(LogicalKeyboardKey.digit1, control: true):
            const _TabIntent(0),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true):
            const _TabIntent(1),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true):
            const _TabIntent(2),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true):
            const _TabIntent(3),
        const SingleActivator(LogicalKeyboardKey.digit5, control: true):
            const _TabIntent(4),
        const SingleActivator(LogicalKeyboardKey.keyS, control: true):
            const _SaveIntent(),
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            const _SignIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _TabIntent: CallbackAction<_TabIntent>(
            onInvoke: (i) => ctrl.selectTab(i.index),
          ),
          _SaveIntent: CallbackAction<_SaveIntent>(
            onInvoke: (_) => ctrl.syncDraft(),
          ),
          _SignIntent: CallbackAction<_SignIntent>(
            onInvoke: (_) => _openReview(context),
          ),
        },
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Column(
            children: [
              Expanded(
                child: VeayosStateView(
                  isLoading: state.isLoading,
                  isEmpty: state.patient == null && !state.isLoading,
                  connectionState: conn,
                  errorMessage: state.patient == null
                      ? state.errorMessage
                      : null,
                  emptyTitle: 'Patient not found',
                  emptyMessage:
                      'Select a patient from Queue or Patients to consult.',
                  onRetry: ctrl.reload,
                  child: _buildWorkspace(
                    context,
                    ref,
                    state,
                    ctrl,
                    icdCatalog,
                    isOffline,
                  ),
                ),
              ),
              ConsultationCommitBar(
                syncStatus: state.syncStatus,
                updatedAtIso: state.draft.updatedAtIso,
                isSigned: state.draft.visitStatus == 'Signed',
                onDiscard: ctrl.discardDraft,
                onSaveDraft: ctrl.syncDraft,
                onSignAndPrint: () => _openReview(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openReview(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/consult/$patientId/review');
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              Scaffold(body: ConsultationReviewScreen(patientId: patientId)),
        ),
      );
    }
  }

  Widget _buildWorkspace(
    BuildContext context,
    WidgetRef ref,
    ConsultationState state,
    ConsultationController ctrl,
    dynamic icdCatalog,
    bool isOffline,
  ) {
    final p = state.patient;
    final latestV = state.vitals.isNotEmpty ? state.vitals.last : null;
    final headerVitals = [
      if (latestV?.bpSystolic != null && latestV?.bpDiastolic != null)
        VeayosHeaderVital(
          label: 'BP',
          value: '${latestV!.bpSystolic}/${latestV.bpDiastolic}',
          unit: 'mmHg',
        ),
      if (latestV?.pulseBpm != null)
        VeayosHeaderVital(
          label: 'Pulse',
          value: '${latestV!.pulseBpm}',
          unit: 'bpm',
        ),
      if (latestV?.tempF != null)
        VeayosHeaderVital(
          label: 'Temp',
          value: '${latestV!.tempF}',
          unit: '°F',
        ),
      if (latestV?.spo2Pct != null)
        VeayosHeaderVital(
          label: 'SpO2',
          value: '${latestV!.spo2Pct}',
          unit: '%',
        ),
      if (latestV?.weightKg != null)
        VeayosHeaderVital(
          label: 'Weight',
          value: '${latestV!.weightKg}',
          unit: 'kg',
        ),
    ];

    final leftRail = ConsultationLeftRail(
      history: state.history,
      currentComplaint: state.draft.noteMode == ConsultationNoteMode.freeText
          ? state.draft.complaintsFreeText
          : state.draft.chiefComplaint,
      onAddAllergy: (allergen, severity) =>
          ctrl.addPatientAllergy(allergen: allergen, severity: severity),
      onCompareVisit: (v) => showVisitDetailDialog(
        context,
        ref,
        visitId: v.id,
        headerLabel: 'Earlier Visit v${v.version} (${v.status})',
      ),
    );

    final centre = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.errorMessage != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.warning,
            title: 'Sync / Validation notice',
            message: state.errorMessage!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        if (state.history.allergies.isNotEmpty) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title:
                'Allergy on record: ${state.history.allergies.map((a) => a.allergen).join(', ')}',
            message: 'Confirm before prescribing any medicine.',
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        _TabAndModeBar(
          selectedTab: state.selectedTab,
          noteMode: state.draft.noteMode,
          onSelectTab: ctrl.selectTab,
          onChangeMode: ctrl.setNoteMode,
        ),
        const SizedBox(height: VeayosSpace.s3),
        ConsultationFormBody(
          selectedTab: state.selectedTab,
          draft: state.draft,
          history: state.history,
          vitals: state.vitals,
          templates: state.templates,
          medicines: state.medicines,
          favouriteIds: state.favouriteMedicineIds,
          icd10Catalog: icdCatalog,
          onDraftChanged: ctrl.updateDraft,
          onAddVitals: ctrl.addDoctorVitals,
          onToggleFavourite: ctrl.toggleFavouriteMedicine,
          onApplyTemplate: ctrl.applyTemplate,
          onSaveTemplate: ctrl.saveAsTemplate,
        ),
        if (state.selectedTab == 3) ...[
          const SizedBox(height: VeayosSpace.s4),
          ConsultationLabPanel(
            patientId: patientId,
            visitId: state.draft.visitId,
            isOffline: isOffline,
          ),
        ],
      ],
    );

    final aiRail = ConsultationAiRail(
      isEnabled: state.aiEnabled,
      isOffline: isOffline,
      onToggleEnabled: ctrl.toggleAiEnabled,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        // At 1440px shell (1364px content) all 3 columns fit; at 1366px (1290px content) AI collapses to 48px tab.
        final isFullThreeCol = w >= 1340;
        final isMedium = w >= 820 && w < 1340;

        return Stack(
          children: [
            SingleChildScrollView(
              padding: const EdgeInsets.all(VeayosSpace.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (p != null) ...[
                    VeayosPatientHeader(
                      initials: p.name.isNotEmpty
                          ? p.name.substring(0, 1).toUpperCase()
                          : 'P',
                      name: p.name,
                      ageSex: '${p.ageYears} · ${p.sex}',
                      uhid: p.uhid,
                      phone: p.phone,
                      abhaNumber: p.abhaNumber,
                      allergies: state.history.allergies
                          .map((a) => a.allergen)
                          .toList(),
                      vitals: headerVitals,
                    ),
                    const SizedBox(height: VeayosSpace.s4),
                  ],
                  if (isFullThreeCol)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: VeayosSize.railPatient,
                          child: leftRail,
                        ),
                        const SizedBox(width: VeayosSpace.s4),
                        Expanded(child: centre),
                        const SizedBox(width: VeayosSpace.s4),
                        SizedBox(width: VeayosSize.railAi, child: aiRail),
                      ],
                    )
                  else if (isMedium)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: VeayosSize.railPatient,
                          child: leftRail,
                        ),
                        const SizedBox(width: VeayosSpace.s4),
                        Expanded(child: centre),
                        const SizedBox(width: VeayosSpace.s3),
                        CollapsedAiTab(onTap: ctrl.toggleAiOverlay),
                      ],
                    )
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        leftRail,
                        const SizedBox(height: VeayosSpace.s4),
                        centre,
                        const SizedBox(height: VeayosSpace.s4),
                        aiRail,
                      ],
                    ),
                ],
              ),
            ),
            if (isMedium && state.aiExpandedAtMedium)
              Positioned(
                top: VeayosSpace.s4,
                right: VeayosSpace.s4,
                bottom: VeayosSpace.s4,
                width: VeayosSize.railAi,
                child: Material(
                  elevation: 8,
                  color: context.veayosColors.surfaceDefault,
                  borderRadius: BorderRadius.circular(VeayosRadius.lg),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(VeayosSpace.s4),
                    child: ConsultationAiRail(
                      isEnabled: state.aiEnabled,
                      isOffline: isOffline,
                      onToggleEnabled: ctrl.toggleAiEnabled,
                      onCloseOverlay: ctrl.toggleAiOverlay,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TabAndModeBar extends StatelessWidget {
  const _TabAndModeBar({
    required this.selectedTab,
    required this.noteMode,
    required this.onSelectTab,
    required this.onChangeMode,
  });

  final int selectedTab;
  final ConsultationNoteMode noteMode;
  final ValueChanged<int> onSelectTab;
  final ValueChanged<ConsultationNoteMode> onChangeMode;

  static const _labels = [
    'Complaints',
    'History',
    'Examination',
    'Assessment',
    'Prescription',
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return Wrap(
      spacing: VeayosSpace.s2,
      runSpacing: VeayosSpace.s2,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Wrap(
          spacing: VeayosSpace.s1,
          runSpacing: VeayosSpace.s1,
          children: [
            for (var i = 0; i < _labels.length; i++)
              _TabPill(
                label: _labels[i],
                selected: selectedTab == i,
                onTap: () => onSelectTab(i),
              ),
          ],
        ),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            borderRadius: BorderRadius.circular(VeayosRadius.md),
            border: Border.all(
              color: c.borderDefault,
              width: VeayosStroke.hairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ModeToggleChip(
                label: 'Structured',
                selected: noteMode == ConsultationNoteMode.structured,
                onTap: () => onChangeMode(ConsultationNoteMode.structured),
              ),
              _ModeToggleChip(
                label: 'Free text',
                selected: noteMode == ConsultationNoteMode.freeText,
                onTap: () => onChangeMode(ConsultationNoteMode.freeText),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return InkWell(
      borderRadius: BorderRadius.circular(VeayosRadius.md),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: VeayosSpace.s3,
          vertical: VeayosSpace.s2,
        ),
        decoration: BoxDecoration(
          color: selected ? c.surfaceDefault : Colors.transparent,
          borderRadius: BorderRadius.circular(VeayosRadius.md),
          border: selected
              ? Border.all(color: c.borderDefault, width: VeayosStroke.hairline)
              : null,
        ),
        child: Text(
          label,
          style: VeayosTypography.bodySmall.copyWith(
            color: selected ? c.textPrimary : c.textTertiary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

class _ModeToggleChip extends StatelessWidget {
  const _ModeToggleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return InkWell(
      borderRadius: BorderRadius.circular(VeayosRadius.sm),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: VeayosSpace.s3,
          vertical: 5,
        ),
        decoration: BoxDecoration(
          color: selected ? c.surfaceDefault : Colors.transparent,
          borderRadius: BorderRadius.circular(VeayosRadius.sm),
        ),
        child: Text(
          label,
          style: VeayosTypography.caption.copyWith(
            color: selected ? c.textPrimary : c.textTertiary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
