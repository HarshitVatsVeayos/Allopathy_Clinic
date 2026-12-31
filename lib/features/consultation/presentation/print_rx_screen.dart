// File: lib/features/consultation/presentation/print_rx_screen.dart
// Purpose: Finalised-only Print Rx screen matching print-01/02 for Doctor & Receptionist (zero private notes, zero draft/superseded, zero Rx editing, diagnosis hidden from Receptionist).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../admin/data/letterhead_repository.dart';
import '../../admin/data/onboarding_repository.dart';
import '../../admin/domain/onboarding_models.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../data/rx_pdf_builder.dart';
import '../data/rx_phrase_catalog.dart';
import '../domain/consultation_models.dart';

/// Read-only finalised prescription printing workspace (`S7` / `/print-rx`).
class PrintRxScreen extends ConsumerStatefulWidget {
  /// Creates a [PrintRxScreen], optionally targeting [initialVisitId].
  const PrintRxScreen({super.key, this.initialVisitId});

  final String? initialVisitId;

  @override
  ConsumerState<PrintRxScreen> createState() => _PrintRxScreenState();
}

class _PrintRxScreenState extends ConsumerState<PrintRxScreen> {
  String _selectedVisitId = '';
  RxPdfPaperSize _paperSize = RxPdfPaperSize.a4;
  RxInstructionLanguage _language = RxInstructionLanguage.english;
  bool _printing = false;
  String? _statusMsg;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _selectedVisitId = widget.initialVisitId ?? '';
  }

  @override
  void didUpdateWidget(covariant PrintRxScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialVisitId != null &&
        widget.initialVisitId != oldWidget.initialVisitId) {
      _selectedVisitId = widget.initialVisitId!;
    }
  }

  Future<void> _printSelected(PrintableFinalisedRxModel rx) async {
    setState(() {
      _printing = true;
      _errorMsg = null;
      _statusMsg = null;
    });
    try {
      final docData = PrintableRxDocument.fromFinalisedSummary(
        clinicName: rx.clinicName,
        clinicAddress: rx.clinicAddress,
        clinicPhone: rx.clinicPhone,
        clinicTimings: rx.clinicTimings,
        clinicLetterhead: rx.clinicLetterhead,
        doctorName: rx.doctorName,
        doctorRegNumber: rx.doctorRegNumber.isEmpty
            ? 'Pending'
            : rx.doctorRegNumber,
        patientName: rx.patientName,
        patientAgeYears: rx.patientAgeYears,
        patientSex: rx.patientSex,
        patientUhid: rx.patientUhid,
        patientPhone: rx.patientPhone,
        diagnosis: rx.diagnosisText,
        icd10Code: rx.icd10Code,
        advice: rx.advice,
        followUpDate: rx.followUpDate,
        rxLines: rx.rxLines.map(DraftRxLine.fromJson).toList(),
        language: _language,
      );

      final letterhead = await resolveLetterheadPrintConfig(
        repo: ref.read(letterheadRepositoryProvider),
        explicitOrPinned: rx.letterhead,
      );
      final bytes = await RxPdfBuilder.buildPdf(
        docData: docData,
        paperSize: _paperSize,
        letterhead: letterhead,
      );

      await ref
          .read(onboardingRepositoryProvider)
          .recordPrintAuditEvent(
            resourceType: 'Prescription',
            resourceId: rx.prescriptionId,
            actionDetail:
                '${letterhead != null ? 'A4_LHv${letterhead.version ?? 1}' : _paperSize.label} ${_language.shortCode}',
          );

      await Printing.layoutPdf(
        name:
            '${rx.patientUhid}_final_rx_${letterhead != null ? 'A4' : _paperSize.label}.pdf',
        onLayout: (_) async => bytes,
      );
      if (mounted) {
        setState(() {
          _statusMsg =
              'Printed finalised Rx (${_paperSize.label} · ${_language.label}) and recorded in AuditLog.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor && role != ClinicRole.receptionist) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Print Rx restricted',
          message:
              'Only Doctor and Receptionist can print finalised prescriptions.',
        ),
      );
    }

    final conn = ref.watch(connectivityProvider);
    final isOffline = conn == VeayosConnectionState.offline;
    final bundleAsync = ref.watch(printableFinalisedItemsProvider);
    final list = bundleAsync.valueOrNull?.prescriptions ?? const [];

    PrintableFinalisedRxModel? activeRx;
    if (list.isNotEmpty) {
      activeRx = list.firstWhere(
        (r) =>
            r.visitId == _selectedVisitId ||
            r.prescriptionId == _selectedVisitId,
        orElse: () => list.first,
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Print prescription',
                      style: VeayosTypography.headingH2.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    Text(
                      'Finalised visits only · Single clinic letterhead · Every print recorded in AuditLog',
                      style: VeayosTypography.caption.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              VeayosButton(
                label: 'Refresh',
                variant: VeayosButtonVariant.secondary,
                size: VeayosButtonSize.sm,
                onPressed: () =>
                    ref.invalidate(printableFinalisedItemsProvider),
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s4),
          if (_statusMsg != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.success,
              title: 'Print logged',
              message: _statusMsg!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (_errorMsg != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Print blocked',
              message: _errorMsg!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          VeayosStateView(
            isLoading: bundleAsync.isLoading,
            isEmpty: list.isEmpty,
            connectionState: conn,
            errorMessage: bundleAsync.hasError
                ? bundleAsync.error.toString()
                : null,
            emptyTitle: 'No finalised prescriptions ready',
            emptyMessage:
                'Only Signed, non-superseded prescriptions appear here for printing.',
            onRetry: () => ref.invalidate(printableFinalisedItemsProvider),
            child: activeRx == null
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      VeayosSectionCard(
                        title: 'Select Finalised Visit & Print Format',
                        child: Wrap(
                          spacing: VeayosSpace.s3,
                          runSpacing: VeayosSpace.s3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            DropdownButton<String>(
                              value: activeRx.visitId,
                              items: [
                                for (final r in list)
                                  DropdownMenuItem(
                                    value: r.visitId,
                                    child: Text(
                                      '${r.patientUhid} · ${r.patientName} (${r.signedAt.length >= 10 ? r.signedAt.substring(0, 10) : r.signedAt})',
                                    ),
                                  ),
                              ],
                              onChanged: (v) =>
                                  setState(() => _selectedVisitId = v ?? ''),
                            ),
                            for (final p in RxPdfPaperSize.values)
                              ChoiceChip(
                                label: Text(p.label),
                                selected: _paperSize == p,
                                onSelected: (_) =>
                                    setState(() => _paperSize = p),
                              ),
                            for (final l in RxInstructionLanguage.values)
                              ChoiceChip(
                                label: Text(l.label),
                                selected: _language == l,
                                onSelected: (_) =>
                                    setState(() => _language = l),
                              ),
                            VeayosButton(
                              label: _printing
                                  ? 'Generating PDF...'
                                  : 'Print Prescription',
                              icon: Icons.print_outlined,
                              onPressed: (_printing || isOffline)
                                  ? null
                                  : () => _printSelected(activeRx!),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: VeayosSpace.s4),
                      VeayosSectionCard(
                        title: 'Letterhead Print Preview (Finalised Copy Only)',
                        trailing: VeayosChip(
                          label: role == ClinicRole.receptionist
                              ? 'Read-only Reception Print'
                              : 'Signed Rx',
                          tone: VeayosChipTone.success,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              activeRx.clinicName,
                              style: VeayosTypography.headingH3.copyWith(
                                color: c.textPrimary,
                              ),
                            ),
                            Text(
                              '${activeRx.doctorName}'
                              '${activeRx.doctorRegNumber.isEmpty ? '' : ' · Reg: ${activeRx.doctorRegNumber}'}'
                              '${activeRx.clinicAddress.isEmpty ? '' : ' · ${activeRx.clinicAddress}'}',
                              style: VeayosTypography.bodySmall.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                            const Divider(height: VeayosSpace.s5),
                            Text(
                              'Patient: ${activeRx.patientName} (${activeRx.patientAgeYears}y / ${activeRx.patientSex}) · UHID ${activeRx.patientUhid}',
                              style: VeayosTypography.bodyDefault.copyWith(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: VeayosSpace.s2),
                            if (role == ClinicRole.doctor &&
                                activeRx.diagnosisText.isNotEmpty) ...[
                              Text(
                                'Diagnosis: ${activeRx.icd10Code.isEmpty ? '' : '[${activeRx.icd10Code}] '}${activeRx.diagnosisText}',
                                style: VeayosTypography.bodySmall.copyWith(
                                  color: c.textPrimary,
                                ),
                              ),
                              const SizedBox(height: VeayosSpace.s2),
                            ] else if (role == ClinicRole.receptionist) ...[
                              Text(
                                'Diagnosis & clinical notes withheld for Receptionist role.',
                                style: VeayosTypography.caption.copyWith(
                                  color: c.textTertiary,
                                ),
                              ),
                              const SizedBox(height: VeayosSpace.s2),
                            ],
                            for (final rawLine in activeRx.rxLines)
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: VeayosSpace.s1,
                                ),
                                child: Text(
                                  '• ${rawLine['medicineName'] ?? ''} ${rawLine['strength'] ?? ''} — ${rawLine['dose'] ?? ''} · ${rawLine['frequency'] ?? ''} · ${rawLine['durationDays'] ?? ''}d',
                                  style: VeayosTypography.bodySmall.copyWith(
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                            const SizedBox(height: VeayosSpace.s2),
                            Text(
                              'Follow-up: ${activeRx.followUpDate.isEmpty ? 'Not planned' : activeRx.followUpDate}',
                              style: VeayosTypography.caption.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
