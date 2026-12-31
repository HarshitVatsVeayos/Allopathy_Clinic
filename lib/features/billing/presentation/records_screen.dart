// File: lib/features/billing/presentation/records_screen.dart
// Purpose: Finalised front-desk & Doctor Records view (Signed prescriptions, finalised certificates/referrals PDF, and billing receipts; zero diagnosis/notes/editing for Reception).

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
import '../../admin/data/onboarding_repository.dart';
import '../../admin/domain/onboarding_models.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../documents/data/document_pdf_builder.dart';
import '../../documents/domain/document_models.dart';
import '../../patients/domain/patient_models.dart';
import '../data/billing_repository.dart';
import '../data/receipt_pdf_builder.dart';
import '../domain/billing_models.dart';

/// Read-only finalised clinic records screen (`/records`) for Receptionist and Doctor.
class ReceptionRecordsScreen extends ConsumerStatefulWidget {
  /// Creates a [ReceptionRecordsScreen].
  const ReceptionRecordsScreen({super.key});

  @override
  ConsumerState<ReceptionRecordsScreen> createState() =>
      _ReceptionRecordsScreenState();
}

class _ReceptionRecordsScreenState
    extends ConsumerState<ReceptionRecordsScreen> {
  String _tab = 'All';
  String? _statusMsg;
  String? _errorMsg;

  Future<void> _printFinalisedDoc(
    PrintableFinalisedDocModel docItem,
    ClinicRole role,
  ) async {
    setState(() {
      _errorMsg = null;
      _statusMsg = null;
    });
    try {
      final clinic = await ref.read(clinicSettingsProvider.future);
      final patient = PatientModel(
        id: docItem.patientId,
        clinicId: clinic.clinicId,
        uhid: docItem.patientUhid,
        name: docItem.patientName,
        ageYears: 0,
        sex: '',
        phone: '',
      );
      final model = ClinicalDocumentModel(
        id: docItem.id,
        clinicId: clinic.clinicId,
        patientId: docItem.patientId,
        visitId: docItem.visitId,
        docType: ClinicalDocType.fromWire(docItem.docType),
        version: docItem.version,
        status: 'Signed',
        title: docItem.title,
        bodyText: docItem.bodyText,
        diagnosisSummary: role == ClinicRole.doctor
            ? docItem.diagnosisSummary
            : null,
        restDays: docItem.restDays,
        unfitFrom: docItem.unfitFrom,
        unfitTo: docItem.unfitTo,
        doctorName: docItem.doctorName,
        doctorRegNumber: docItem.doctorRegNumber,
        signedAtIso: docItem.signedAt,
      );
      final letterhead = await resolveLetterheadPrintConfig(
        repo: ref.read(letterheadRepositoryProvider),
        explicitOrPinned: docItem.letterhead,
      );
      final bytes = await DocumentPdfBuilder.buildA4Pdf(
        bundle: ClinicalDocumentPrintBundleModel(
          clinic: clinic,
          patient: patient,
          document: model,
          letterhead: docItem.letterhead,
        ),
        letterhead: letterhead,
      );
      await ref
          .read(onboardingRepositoryProvider)
          .recordPrintAuditEvent(
            resourceType: 'ClinicalDocument',
            resourceId: docItem.id,
            actionDetail: 'Records A4 v${docItem.version}',
          );
      await Printing.layoutPdf(
        name:
            '${docItem.patientUhid}_${docItem.docType}_v${docItem.version}.pdf',
        onLayout: (_) async => bytes,
      );
      if (mounted) {
        setState(
          () => _statusMsg =
              'Printed finalised ${docItem.title} v${docItem.version} and logged in AuditLog.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    }
  }

  Future<void> _printBillReceipt(BillModel bill) async {
    try {
      final clinic = await ref.read(clinicSettingsProvider.future);
      final letterhead = await resolveLetterheadPrintConfig(
        repo: ref.read(letterheadRepositoryProvider),
      );
      final bytes = await ReceiptPdfBuilder.buildReceipt(
        clinic: clinic,
        bill: bill,
        letterhead: letterhead,
      );
      await Printing.layoutPdf(
        name: '${bill.billNumber}_receipt.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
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
          title: 'Records restricted',
          message:
              'Only Doctor and Receptionist can open clinic print records.',
        ),
      );
    }

    final conn = ref.watch(connectivityProvider);
    final isOffline = conn == VeayosConnectionState.offline;
    final bundleAsync = ref.watch(printableFinalisedItemsProvider);
    final billsAsync = ref.watch(billListProvider);
    final rxList = bundleAsync.valueOrNull?.prescriptions ?? const [];
    final docList = bundleAsync.valueOrNull?.documents ?? const [];
    final bills = billsAsync.valueOrNull ?? const [];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s2,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Records (Finalised & Billing)',
                    style: VeayosTypography.headingH2.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    'Finalised signed prescriptions, certificates, referrals & payment receipts',
                    style: VeayosTypography.caption.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s2,
                children: [
                  for (final t in const [
                    'All',
                    'Prescriptions',
                    'Certificates',
                    'Bills',
                  ])
                    ChoiceChip(
                      label: Text(t),
                      selected: _tab == t,
                      onSelected: (_) => setState(() => _tab = t),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s4),
          if (_statusMsg != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.success,
              title: 'Print recorded',
              message: _statusMsg!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (_errorMsg != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Records action failed',
              message: _errorMsg!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          VeayosStateView(
            isLoading: bundleAsync.isLoading && billsAsync.isLoading,
            isEmpty:
                rxList.isEmpty &&
                docList.isEmpty &&
                bills.isEmpty &&
                !bundleAsync.isLoading &&
                !billsAsync.isLoading,
            connectionState: conn,
            errorMessage: bundleAsync.hasError
                ? bundleAsync.error.toString()
                : null,
            emptyTitle: 'No finalised records yet',
            emptyMessage:
                'Signed prescriptions, certificates, and bills will appear here.',
            onRetry: () {
              ref.invalidate(printableFinalisedItemsProvider);
              ref.invalidate(billListProvider);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_tab == 'All' || _tab == 'Prescriptions')
                  VeayosSectionCard(
                    title: 'Finalised Prescriptions (${rxList.length})',
                    trailing: const VeayosChip(
                      label: 'Signed Only · No Drafts',
                      tone: VeayosChipTone.success,
                    ),
                    child: rxList.isEmpty
                        ? Text(
                            'No finalised prescriptions available to print.',
                            style: VeayosTypography.bodySmall.copyWith(
                              color: c.textSecondary,
                            ),
                          )
                        : Column(
                            children: [
                              for (final rx in rxList)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    '${rx.patientUhid} · ${rx.patientName} (${rx.rxLines.length} medicine line(s))',
                                    style: VeayosTypography.bodySmall.copyWith(
                                      color: c.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Signed: ${rx.signedAt} · Doctor: ${rx.doctorName}',
                                    style: VeayosTypography.caption.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                  trailing: VeayosButton(
                                    label: 'Open Print Rx',
                                    size: VeayosButtonSize.sm,
                                    onPressed: () {
                                      final router = GoRouter.maybeOf(context);
                                      if (router != null) {
                                        router.go(
                                          '/print-rx?visitId=${rx.visitId}',
                                        );
                                      }
                                    },
                                  ),
                                ),
                            ],
                          ),
                  ),
                if (_tab == 'All' || _tab == 'Certificates') ...[
                  const SizedBox(height: VeayosSpace.s4),
                  VeayosSectionCard(
                    title:
                        'Finalised Certificates & Referrals (${docList.length})',
                    trailing: const VeayosChip(
                      label: 'Read-only Print',
                      tone: VeayosChipTone.brand,
                    ),
                    child: docList.isEmpty
                        ? Text(
                            'No signed certificates or referral letters yet.',
                            style: VeayosTypography.bodySmall.copyWith(
                              color: c.textSecondary,
                            ),
                          )
                        : Column(
                            children: [
                              for (final d in docList)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    '${d.title} (v${d.version}) · ${d.patientUhid} ${d.patientName}',
                                    style: VeayosTypography.bodySmall.copyWith(
                                      color: c.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Signed: ${d.signedAt} · ${d.doctorName}',
                                    style: VeayosTypography.caption.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                  trailing: VeayosButton(
                                    label: 'Print PDF',
                                    size: VeayosButtonSize.sm,
                                    variant: VeayosButtonVariant.secondary,
                                    onPressed: isOffline
                                        ? null
                                        : () => _printFinalisedDoc(d, role!),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
                if (_tab == 'All' || _tab == 'Bills') ...[
                  const SizedBox(height: VeayosSpace.s4),
                  VeayosSectionCard(
                    title: 'Bills, Receipts & Refunds (${bills.length})',
                    trailing: VeayosButton(
                      label: 'Open Billing',
                      size: VeayosButtonSize.sm,
                      variant: VeayosButtonVariant.secondary,
                      onPressed: () {
                        final router = GoRouter.maybeOf(context);
                        if (router != null) router.go('/billing');
                      },
                    ),
                    child: bills.isEmpty
                        ? Text(
                            'No bills recorded yet.',
                            style: VeayosTypography.bodySmall.copyWith(
                              color: c.textSecondary,
                            ),
                          )
                        : Column(
                            children: [
                              for (final b in bills)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    '${b.billNumber} · ${b.status} · Total ₹${(b.totalPaise / 100).toStringAsFixed(2)}',
                                    style: VeayosTypography.bodySmall.copyWith(
                                      color: c.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Paid ₹${(b.paidPaise / 100).toStringAsFixed(2)} · Refunded ₹${(b.refundedPaise / 100).toStringAsFixed(2)} · Due ₹${(b.duePaise / 100).toStringAsFixed(2)}',
                                    style: VeayosTypography.caption.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                  trailing: VeayosButton(
                                    label: 'Receipt PDF',
                                    size: VeayosButtonSize.sm,
                                    variant: VeayosButtonVariant.secondary,
                                    onPressed: () => _printBillReceipt(b),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
