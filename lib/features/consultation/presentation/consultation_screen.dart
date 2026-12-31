// File: lib/features/consultation/presentation/consultation_screen.dart
// Purpose: Three-column Consultation workspace matching consultation-light/dark HTML and responsive rules.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../admin/data/admin_repository.dart';
import '../../admin/data/letterhead_repository.dart';
import '../../admin/data/onboarding_repository.dart';
import '../../admin/domain/admin_models.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../lab/presentation/consultation_lab_panel.dart';
import '../../patients/presentation/patient_visit_detail_dialog.dart';
import '../data/consultation_repository.dart';
import '../data/icd10_catalog.dart';
import '../data/rx_pdf_builder.dart';
import '../data/rx_phrase_catalog.dart';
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
/// - `>= 1340px`: 286px left rail + centre scrollable form + 326px AI rail
/// - `820px..1339px` (e.g. 1366px): AI rail collapses to 48px tab with overlay
/// - `< 820px` (phones): stacks into one column
class ConsultationScreen extends ConsumerStatefulWidget {
  /// Creates a [ConsultationScreen] for [patientId].
  const ConsultationScreen({super.key, required this.patientId});

  final String patientId;

  @override
  ConsumerState<ConsultationScreen> createState() => _ConsultationScreenState();
}

class _ConsultationScreenState extends ConsumerState<ConsultationScreen> {
  final ScrollController _formScrollCtrl = ScrollController();
  final List<GlobalKey> _sectionKeys = List<GlobalKey>.generate(
    7,
    (_) => GlobalKey(),
  );
  bool _programmaticScroll = false;
  bool _quickPrinting = false;

  @override
  void initState() {
    super.initState();
    _formScrollCtrl.addListener(_onFormScroll);
  }

  @override
  void dispose() {
    _formScrollCtrl.removeListener(_onFormScroll);
    _formScrollCtrl.dispose();
    super.dispose();
  }

  void _onFormScroll() {
    if (!mounted || _programmaticScroll || !_formScrollCtrl.hasClients) return;
    final viewportObj = _formScrollCtrl.position.context.storageContext
        .findRenderObject();
    if (viewportObj == null || !viewportObj.attached) return;

    int activeIdx = 0;
    for (var i = 0; i < _sectionKeys.length; i++) {
      final ctx = _sectionKeys[i].currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro is RenderBox && ro.attached) {
        final offset = ro.localToGlobal(Offset.zero, ancestor: viewportObj);
        if (offset.dy <= 110) {
          activeIdx = i;
        }
      }
    }
    final current = ref
        .read(consultationControllerProvider(widget.patientId))
        .selectedTab;
    if (activeIdx != current) {
      ref
          .read(consultationControllerProvider(widget.patientId).notifier)
          .selectTab(activeIdx);
    }
  }

  void _scrollToSection(int index, ConsultationController ctrl) {
    final target = index.clamp(0, 6);
    ctrl.selectTab(target);
    final ctx = _sectionKeys[target].currentContext;
    if (ctx != null) {
      _programmaticScroll = true;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      ).whenComplete(() {
        if (mounted) _programmaticScroll = false;
      });
    }
  }

  Future<void> _quickPrintRx(ConsultationState state) async {
    final patient = state.patient;
    if (patient == null) return;
    setState(() => _quickPrinting = true);
    try {
      final session = ref.read(authControllerProvider).valueOrNull;
      ClinicSettingsModel clinic;
      try {
        clinic = await ref.read(clinicSettingsProvider.future);
      } catch (_) {
        clinic = ClinicSettingsModel(
          clinicId: session?.clinicId ?? 'clinic-a',
          name: 'VEAYOS Clinic',
          defaultConsultFeePaise: 50000,
        );
      }
      final docData = PrintableRxDocument.fromDraft(
        clinic: clinic,
        patient: patient,
        draft: state.draft,
        doctorName:
            clinic.doctorName ??
            session?.email.split('@').first ??
            'Clinic Doctor',
        doctorRegNumber: clinic.doctorRegNumber ?? 'Pending',
        language: RxInstructionLanguage.english,
      );
      final letterhead = await resolveLetterheadPrintConfig(
        repo: ref.read(letterheadRepositoryProvider),
      );
      final bytes = await RxPdfBuilder.buildPdf(
        docData: docData,
        paperSize: RxPdfPaperSize.a4,
        letterhead: letterhead,
      );
      final vid = state.draft.visitId ?? '';
      if (vid.isNotEmpty) {
        try {
          await ref
              .read(onboardingRepositoryProvider)
              .recordPrintAuditEvent(
                resourceType: 'Visit',
                resourceId: vid,
                actionDetail: letterhead != null
                    ? 'A4_LHv${letterhead.version ?? 1}'
                    : 'A4 EN',
              );
        } catch (_) {}
      }
      await Printing.layoutPdf(
        name: 'Rx-${patient.uhid}-v${state.draft.visitVersion}.pdf',
        onLayout: (_) async => bytes,
      );
    } finally {
      if (mounted) setState(() => _quickPrinting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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

    final state = ref.watch(consultationControllerProvider(widget.patientId));
    final ctrl = ref.read(
      consultationControllerProvider(widget.patientId).notifier,
    );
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
        const SingleActivator(LogicalKeyboardKey.digit6, control: true):
            const _TabIntent(5),
        const SingleActivator(LogicalKeyboardKey.digit7, control: true):
            const _TabIntent(6),
        const SingleActivator(LogicalKeyboardKey.keyS, control: true):
            const _SaveIntent(),
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            const _SignIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _TabIntent: CallbackAction<_TabIntent>(
            onInvoke: (i) => _scrollToSection(i.index, ctrl),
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
      router.go('/consult/${widget.patientId}/review');
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: ConsultationReviewScreen(patientId: widget.patientId),
          ),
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

    final scrollableCentre = Column(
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
        ConsultationFormBody(
          selectedTab: state.selectedTab,
          sectionKeys: _sectionKeys,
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
          labPanel: ConsultationLabPanel(
            patientId: widget.patientId,
            visitId: state.draft.visitId,
            isOffline: isOffline,
          ),
          onOpenReview: () => _openReview(context),
          onQuickPrintRx: () => _quickPrintRx(state),
          onCreateAmendment: ctrl.createAmendment,
          quickPrinting: _quickPrinting,
        ),
      ],
    );

    final aiRail = ConsultationAiRail(
      isEnabled: state.aiEnabled,
      isOffline: isOffline,
      onToggleEnabled: ctrl.toggleAiEnabled,
    );

    final patientStrip = p == null
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${p.name} · ${p.uhid} · Visit v${state.draft.visitVersion} (${state.draft.visitStatus})',
                      style: VeayosTypography.label.copyWith(
                        color: context.veayosColors.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: VeayosSpace.s2),
                  VeayosButton(
                    label: 'Switch Patient',
                    icon: Icons.swap_horiz,
                    size: VeayosButtonSize.sm,
                    variant: VeayosButtonVariant.secondary,
                    onPressed: () {
                      final router = GoRouter.maybeOf(context);
                      if (router != null) router.go('/consultation');
                    },
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s2),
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
            ],
          );

    final stepBar = _TabAndModeBar(
      selectedTab: state.selectedTab,
      noteMode: state.draft.noteMode,
      onSelectTab: (idx) => _scrollToSection(idx, ctrl),
      onChangeMode: ctrl.setNoteMode,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        // At 1440px shell (1364px content) all 3 columns fit; at 1366px (1290px content) AI collapses to 48px tab.
        final isFullThreeCol = w >= 1340;
        final isMedium = w >= 820 && w < 1340;

        return Stack(
          children: [
            if (isFullThreeCol || isMedium)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (p != null) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        VeayosSpace.s4,
                        VeayosSpace.s3,
                        VeayosSpace.s4,
                        VeayosSpace.s3,
                      ),
                      child: patientStrip,
                    ),
                  ],
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: VeayosSize.railPatient + VeayosSpace.s4,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(
                              VeayosSpace.s4,
                              0,
                              0,
                              VeayosSpace.s4,
                            ),
                            child: leftRail,
                          ),
                        ),
                        const SizedBox(width: VeayosSpace.s4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(
                                  right: VeayosSpace.s2,
                                ),
                                child: stepBar,
                              ),
                              const SizedBox(height: VeayosSpace.s3),
                              Expanded(
                                child: Scrollbar(
                                  controller: _formScrollCtrl,
                                  thumbVisibility: true,
                                  child: SingleChildScrollView(
                                    controller: _formScrollCtrl,
                                    padding: const EdgeInsets.only(
                                      right: VeayosSpace.s3,
                                      bottom: VeayosSpace.s5,
                                    ),
                                    child: scrollableCentre,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isFullThreeCol) ...[
                          const SizedBox(width: VeayosSpace.s3),
                          SizedBox(
                            width: VeayosSize.railAi + VeayosSpace.s4,
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.only(
                                right: VeayosSpace.s4,
                                bottom: VeayosSpace.s4,
                              ),
                              child: aiRail,
                            ),
                          ),
                        ] else ...[
                          const SizedBox(width: VeayosSpace.s2),
                          Padding(
                            padding: const EdgeInsets.only(
                              right: VeayosSpace.s4,
                            ),
                            child: CollapsedAiTab(onTap: ctrl.toggleAiOverlay),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              )
            else
              SingleChildScrollView(
                controller: _formScrollCtrl,
                padding: const EdgeInsets.all(VeayosSpace.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (p != null) ...[
                      patientStrip,
                      const SizedBox(height: VeayosSpace.s4),
                    ],
                    leftRail,
                    const SizedBox(height: VeayosSpace.s4),
                    stepBar,
                    const SizedBox(height: VeayosSpace.s3),
                    scrollableCentre,
                    const SizedBox(height: VeayosSpace.s4),
                    aiRail,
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
    'Follow-up',
    'Summary',
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final stepsStrip = LayoutBuilder(
      builder: (context, stripConstraints) {
        if (stripConstraints.maxWidth < 460) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < _labels.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: VeayosSpace.s1),
                    child: _TabPill(
                      stepNumber: i + 1,
                      label: _labels[i],
                      selected: selectedTab == i,
                      onTap: () => onSelectTab(i),
                    ),
                  ),
              ],
            ),
          );
        }
        return Wrap(
          spacing: VeayosSpace.s1,
          runSpacing: VeayosSpace.s1,
          children: [
            for (var i = 0; i < _labels.length; i++)
              _TabPill(
                stepNumber: i + 1,
                label: _labels[i],
                selected: selectedTab == i,
                onTap: () => onSelectTab(i),
              ),
          ],
        );
      },
    );

    final modeBox = Container(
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
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 860) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              stepsStrip,
              const SizedBox(height: VeayosSpace.s2),
              Align(alignment: Alignment.centerRight, child: modeBox),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: stepsStrip),
            const SizedBox(width: VeayosSpace.s2),
            modeBox,
          ],
        );
      },
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.stepNumber,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final int stepNumber;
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
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? c.actionPrimary : c.surfaceSunken,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                '$stepNumber',
                style: VeayosTypography.caption.copyWith(
                  fontSize: 10,
                  color: selected ? Colors.white : c.textTertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: VeayosTypography.bodySmall.copyWith(
                color: selected ? c.textPrimary : c.textTertiary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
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
