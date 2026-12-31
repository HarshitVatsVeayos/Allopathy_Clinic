// File: lib/features/consultation/presentation/consultation_review_screen.dart
// Purpose: S7 Pre-signing Review & Sign/Print screen with A4/A5 PDF and EN/HI/MR human-reviewed phrases.

import 'package:flutter/material.dart';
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
import '../../admin/domain/admin_models.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../data/allergy_checker.dart';
import '../data/rx_pdf_builder.dart';
import '../data/rx_phrase_catalog.dart';
import 'consultation_controller.dart';

/// Pre-signing Review screen before final `Sign & print` (A4 / A5 PDF).
/// Private clinical notes are strictly excluded from review output and generated PDFs.
class ConsultationReviewScreen extends ConsumerStatefulWidget {
  /// Creates a [ConsultationReviewScreen] for [patientId].
  const ConsultationReviewScreen({super.key, required this.patientId});

  final String patientId;

  @override
  ConsumerState<ConsultationReviewScreen> createState() =>
      _ConsultationReviewScreenState();
}

class _ConsultationReviewScreenState
    extends ConsumerState<ConsultationReviewScreen> {
  RxPdfPaperSize _paperSize = RxPdfPaperSize.a4;
  RxInstructionLanguage _language = RxInstructionLanguage.english;
  bool _printing = false;
  String? _printError;

  Future<void> _signAndPrint(
    ConsultationState state,
    ConsultationController ctrl,
    ClinicSettingsModel clinic,
    String fallbackDoctorName,
  ) async {
    setState(() {
      _printing = true;
      _printError = null;
    });
    try {
      if (state.draft.visitStatus != 'Signed') {
        await ctrl.signAndPrint();
        final updated = ref.read(
          consultationControllerProvider(widget.patientId),
        );
        if (updated.errorMessage != null ||
            updated.draft.visitStatus != 'Signed') {
          if (mounted) {
            setState(() => _printError = updated.errorMessage);
          }
          return;
        }
      }

      final latest = ref.read(consultationControllerProvider(widget.patientId));
      final patient = latest.patient;
      if (patient == null) return;

      final docData = PrintableRxDocument.fromDraft(
        clinic: clinic,
        patient: patient,
        draft: latest.draft,
        doctorName: clinic.doctorName ?? fallbackDoctorName,
        doctorRegNumber: clinic.doctorRegNumber ?? 'Pending',
        language: _language,
      );
      final letterhead = await resolveLetterheadPrintConfig(
        repo: ref.read(letterheadRepositoryProvider),
      );
      final bytes = await RxPdfBuilder.buildPdf(
        docData: docData,
        paperSize: _paperSize,
        letterhead: letterhead,
      );
      await Printing.layoutPdf(
        name:
            'Rx-${patient.uhid}-${letterhead != null ? 'A4' : _paperSize.label}.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (mounted) setState(() => _printError = e.toString());
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final session = ref.watch(authControllerProvider).valueOrNull;
    final role = session?.role;
    final state = ref.watch(consultationControllerProvider(widget.patientId));
    final ctrl = ref.read(
      consultationControllerProvider(widget.patientId).notifier,
    );
    final clinicAsync = ref.watch(clinicSettingsProvider);
    final conn = ref.watch(connectivityProvider);

    final clinic =
        clinicAsync.valueOrNull ??
        ClinicSettingsModel(
          clinicId: session?.clinicId ?? 'clinic-a',
          name: 'VEAYOS Clinic',
          defaultConsultFeePaise: 50000,
        );
    final doctorName =
        clinic.doctorName ?? session?.email.split('@').first ?? 'Clinic Doctor';
    final regNo = clinic.doctorRegNumber ?? 'Pending';
    final patient = state.patient;

    final allergyWarnings = AllergyChecker.findMatches(
      allergies: state.history.allergies,
      lines: state.draft.rxLines,
    );
    final missingOverride =
        allergyWarnings.isNotEmpty &&
        state.draft.allergyOverrideReason.trim().isEmpty;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: VeayosStateView(
        isLoading: state.isLoading,
        isEmpty: patient == null && !state.isLoading,
        connectionState: conn,
        errorMessage: patient == null ? state.errorMessage : null,
        emptyTitle: 'Patient not found',
        emptyMessage: 'Open a patient consultation before reviewing.',
        onRetry: ctrl.reload,
        child: patient == null
            ? const SizedBox.shrink()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_printError != null) ...[
                    VeayosAlertBanner(
                      severity: VeayosAlertSeverity.critical,
                      title: 'Sign & print blocked',
                      message: _printError!,
                    ),
                    const SizedBox(height: VeayosSpace.s3),
                  ],
                  if (missingOverride) ...[
                    VeayosAlertBanner(
                      severity: VeayosAlertSeverity.critical,
                      title: 'Allergy override reason required before signing',
                      message: allergyWarnings.join('\n'),
                    ),
                    const SizedBox(height: VeayosSpace.s3),
                  ],
                  VeayosSectionCard(
                    title: 'Review Prescription & Print Options',
                    trailing: VeayosChip(
                      label: state.draft.visitStatus == 'Signed'
                          ? 'Signed & Locked'
                          : 'Draft — Ready for Review',
                      tone: state.draft.visitStatus == 'Signed'
                          ? VeayosChipTone.success
                          : VeayosChipTone.warning,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: VeayosSpace.s4,
                          runSpacing: VeayosSpace.s3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Wrap(
                              spacing: VeayosSpace.s1,
                              children: [
                                Text(
                                  'Paper Size:',
                                  style: VeayosTypography.label.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                                for (final p in RxPdfPaperSize.values)
                                  ChoiceChip(
                                    label: Text(p.label),
                                    selected: _paperSize == p,
                                    onSelected: (_) =>
                                        setState(() => _paperSize = p),
                                  ),
                              ],
                            ),
                            Wrap(
                              spacing: VeayosSpace.s1,
                              children: [
                                Text(
                                  'Patient Instructions (Fixed Phrases):',
                                  style: VeayosTypography.label.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                                for (final lang in RxInstructionLanguage.values)
                                  ChoiceChip(
                                    label: Text(lang.label),
                                    selected: _language == lang,
                                    onSelected: (_) =>
                                        setState(() => _language = lang),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: VeayosSpace.s3),
                        const VeayosChip(
                          label:
                              'Private doctor notes are excluded from review & PDF',
                          tone: VeayosChipTone.neutral,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s4),
                  VeayosSectionCard(
                    title: 'Printable Letterhead Preview (${_paperSize.label})',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    clinic.name,
                                    style: VeayosTypography.headingH3.copyWith(
                                      color: c.textBrand,
                                    ),
                                  ),
                                  if ((clinic.address ?? '').isNotEmpty)
                                    Text(
                                      clinic.address!,
                                      style: VeayosTypography.caption.copyWith(
                                        color: c.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  doctorName,
                                  style: VeayosTypography.bodyDefaultStrong
                                      .copyWith(color: c.textPrimary),
                                ),
                                Text(
                                  'Reg. No: $regNo',
                                  style: VeayosTypography.dataSmall.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Divider(height: VeayosSpace.s5, color: c.borderDefault),
                        Text(
                          '${patient.name} · ${patient.ageYears}y · ${patient.sex} · UHID ${patient.uhid}',
                          style: VeayosTypography.bodyDefaultStrong.copyWith(
                            color: c.textPrimary,
                          ),
                        ),
                        if (state.draft.diagnosisText.trim().isNotEmpty) ...[
                          const SizedBox(height: VeayosSpace.s2),
                          Text(
                            'Diagnosis: ${state.draft.diagnosisText}${state.draft.icd10Code.isNotEmpty ? ' [${state.draft.icd10Code}]' : ''}',
                            style: VeayosTypography.bodySmall.copyWith(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                        const SizedBox(height: VeayosSpace.s3),
                        for (final line in state.draft.rxLines) ...[
                          Text(
                            '• ${line.medicineName} ${line.strength} (${line.form}) — Qty ${line.quantity}',
                            style: VeayosTypography.bodySmall.copyWith(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            '  ${line.dose} · ${RxPhraseCatalog.formatDosageInstruction(language: _language, frequency: line.frequency, mealTiming: line.mealTiming, route: line.route, durationDays: line.durationDays, customInstructions: line.instructions)}',
                            style: VeayosTypography.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: VeayosSpace.s2),
                        ],
                        if (state.draft.advice.trim().isNotEmpty) ...[
                          const SizedBox(height: VeayosSpace.s2),
                          Text(
                            'Advice: ${state.draft.advice.trim()}',
                            style: VeayosTypography.bodySmall.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                        ],
                        if (state.draft.followUpDate.trim().isNotEmpty) ...[
                          const SizedBox(height: VeayosSpace.s1),
                          Text(
                            'Follow-up: ${state.draft.followUpDate.trim()}',
                            style: VeayosTypography.dataSmall.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s4),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s2,
                    children: [
                      VeayosButton(
                        label: 'Back to Edit',
                        variant: VeayosButtonVariant.secondary,
                        onPressed: () =>
                            context.go('/consult/${widget.patientId}'),
                      ),
                      if (role == ClinicRole.doctor) ...[
                        VeayosButton(
                          label: 'Certificates / Referral',
                          variant: VeayosButtonVariant.secondary,
                          onPressed: () {
                            final vid = state.draft.visitId ?? '';
                            final qp = vid.isNotEmpty
                                ? 'patientId=${widget.patientId}&visitId=$vid'
                                : 'patientId=${widget.patientId}';
                            context.go('/documents?$qp');
                          },
                        ),
                        VeayosButton(
                          label: _printing
                              ? 'Generating PDF...'
                              : (state.draft.visitStatus == 'Signed'
                                    ? 'Print ${_paperSize.label} PDF'
                                    : 'Sign & print (${_paperSize.label})'),
                          variant: VeayosButtonVariant.accent,
                          onPressed: _printing || missingOverride
                              ? null
                              : () => _signAndPrint(
                                  state,
                                  ctrl,
                                  clinic,
                                  doctorName,
                                ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
