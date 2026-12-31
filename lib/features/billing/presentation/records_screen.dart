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
import '../../admin/domain/admin_models.dart';
import '../../admin/domain/onboarding_models.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../documents/data/document_pdf_builder.dart';
import '../../documents/domain/document_models.dart';
import '../../patients/data/patient_repository.dart';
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
  String _selectedPatientId = '';
  String _billType = 'Consult';
  String _statusFilter = 'All';
  final _descCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _priceCtrl = TextEditingController();
  final _discCtrl = TextEditingController(text: '0');

  String? _activeBillId;
  bool _isRefundForm = false;
  String _payMode = 'Cash';
  final _payRupeesCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();

  String? _statusMsg;
  String? _errorMsg;

  @override
  void dispose() {
    for (final ctrl in [
      _descCtrl,
      _qtyCtrl,
      _priceCtrl,
      _discCtrl,
      _payRupeesCtrl,
      _refCtrl,
      _reasonCtrl,
    ]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _createSingleOrQuickBill(int clinicGstPct) async {
    if (_selectedPatientId.isEmpty) {
      setState(() => _errorMsg = 'Select a patient to create a bill.');
      return;
    }
    final desc = _descCtrl.text.trim().isEmpty
        ? '$_billType Charges'
        : '$_billType: ${_descCtrl.text.trim()}';
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 1;
    final priceRupees = double.tryParse(_priceCtrl.text.trim());
    final discRupees = double.tryParse(_discCtrl.text.trim()) ?? 0;
    if (qty <= 0 || priceRupees == null || priceRupees < 0) {
      setState(
        () =>
            _errorMsg = 'Enter a valid Price (₹) and Quantity greater than 0.',
      );
      return;
    }
    setState(() {
      _errorMsg = null;
      _statusMsg = null;
    });
    try {
      final created = await ref
          .read(billingRepositoryProvider)
          .createBill(
            patientId: _selectedPatientId,
            items: [
              BillLineItemModel(
                description: desc,
                qty: qty,
                unitPricePaise: (priceRupees * 100).round(),
                discountPaise: (discRupees * 100).round(),
                gstPct: clinicGstPct,
              ),
            ],
          );
      _descCtrl.clear();
      _priceCtrl.clear();
      _discCtrl.text = '0';
      ref.invalidate(billListProvider);
      if (mounted) {
        setState(
          () => _statusMsg =
              'Bill ${created.billNumber} created (₹${(created.totalPaise / 100).toStringAsFixed(2)}).',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    }
  }

  Future<void> _submitPaymentOrRefund(BillModel bill) async {
    final rupees = double.tryParse(_payRupeesCtrl.text.trim());
    final amountPaise = rupees == null ? 0 : (rupees * 100).round();
    if (amountPaise <= 0) {
      setState(() => _errorMsg = 'Amount must be greater than zero.');
      return;
    }
    setState(() {
      _errorMsg = null;
      _statusMsg = null;
    });
    try {
      final repo = ref.read(billingRepositoryProvider);
      if (_isRefundForm) {
        await repo.recordRefund(
          billId: bill.id,
          mode: _payMode,
          amountPaise: amountPaise,
          reason: _reasonCtrl.text,
          referenceNumber: _refCtrl.text,
        );
      } else {
        await repo.recordPayment(
          billId: bill.id,
          mode: _payMode,
          amountPaise: amountPaise,
          referenceNumber: _refCtrl.text,
        );
      }
      _payRupeesCtrl.clear();
      _refCtrl.clear();
      _reasonCtrl.clear();
      _activeBillId = null;
      ref.invalidate(billListProvider);
      if (mounted) {
        setState(
          () => _statusMsg = _isRefundForm
              ? 'Refund recorded on ${bill.billNumber}.'
              : 'Payment recorded on ${bill.billNumber}.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    }
  }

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
    final patients = ref.watch(patientListProvider).valueOrNull ?? const [];
    final clinic =
        ref.watch(clinicSettingsProvider).valueOrNull ??
        const ClinicSettingsModel(
          clinicId: 'clinic-a',
          name: 'VEAYOS Clinic',
          defaultConsultFeePaise: 50000,
        );
    final patientMap = {for (final p in patients) p.id: p};
    final rxList = bundleAsync.valueOrNull?.prescriptions ?? const [];
    final docList = bundleAsync.valueOrNull?.documents ?? const [];
    final allBills = billsAsync.valueOrNull ?? const [];
    final bills = allBills
        .where((b) => _statusFilter == 'All' || b.status == _statusFilter)
        .toList();
    final canCollect =
        role == ClinicRole.doctor || role == ClinicRole.receptionist;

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
            isEmpty: false,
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
                if (_tab == 'All' || _tab == 'Bills') ...[
                  if (canCollect)
                    VeayosSectionCard(
                      title: 'Add a bill (Server calculates GST & Totals)',
                      trailing: Wrap(
                        spacing: VeayosSpace.s2,
                        children: [
                          VeayosChip(
                            label:
                                'GSTIN: ${(clinic.gstin ?? '').isEmpty ? 'Unregistered' : clinic.gstin}',
                            tone: VeayosChipTone.neutral,
                          ),
                          VeayosChip(
                            label: 'GST: ${clinic.gstRatePct}%',
                            tone: VeayosChipTone.accent,
                          ),
                        ],
                      ),
                      child: Wrap(
                        spacing: VeayosSpace.s3,
                        runSpacing: VeayosSpace.s2,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: [
                          SizedBox(
                            width: 220,
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              value:
                                  patients.any(
                                    (p) => p.id == _selectedPatientId,
                                  )
                                  ? _selectedPatientId
                                  : null,
                              isDense: true,
                              decoration: InputDecoration(
                                labelText: 'Patient',
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: VeayosSpace.s3,
                                  vertical: VeayosSpace.s2,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(
                                    VeayosRadius.md,
                                  ),
                                ),
                              ),
                              items: [
                                for (final p in patients)
                                  DropdownMenuItem(
                                    value: p.id,
                                    child: Text(
                                      '${p.uhid} · ${p.name}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (v) =>
                                  setState(() => _selectedPatientId = v ?? ''),
                            ),
                          ),
                          SizedBox(
                            width: 135,
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              value: _billType,
                              isDense: true,
                              decoration: InputDecoration(
                                labelText: 'Type',
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: VeayosSpace.s3,
                                  vertical: VeayosSpace.s2,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(
                                    VeayosRadius.md,
                                  ),
                                ),
                              ),
                              items:
                                  const [
                                        'Consult',
                                        'Procedure',
                                        'Lab',
                                        'Medicine',
                                        'Other',
                                      ]
                                      .map(
                                        (t) => DropdownMenuItem(
                                          value: t,
                                          child: Text(t),
                                        ),
                                      )
                                      .toList(),
                              onChanged: (v) =>
                                  setState(() => _billType = v ?? 'Consult'),
                            ),
                          ),
                          SizedBox(
                            width: 210,
                            child: VeayosField(
                              label: 'Item Description',
                              hint: 'OPD Consultation Fee',
                              controller: _descCtrl,
                            ),
                          ),
                          SizedBox(
                            width: 72,
                            child: VeayosField(
                              label: 'Qty',
                              isNumeric: true,
                              controller: _qtyCtrl,
                            ),
                          ),
                          SizedBox(
                            width: 105,
                            child: VeayosField(
                              label: 'Price (₹)',
                              hint: '${clinic.defaultConsultFeePaise ~/ 100}',
                              isNumeric: true,
                              controller: _priceCtrl,
                            ),
                          ),
                          SizedBox(
                            width: 90,
                            child: VeayosField(
                              label: 'Disc (₹)',
                              isNumeric: true,
                              controller: _discCtrl,
                            ),
                          ),
                          VeayosButton(
                            label:
                                '+ Consult (₹${(clinic.defaultConsultFeePaise / 100).toStringAsFixed(0)})',
                            size: VeayosButtonSize.sm,
                            variant: VeayosButtonVariant.secondary,
                            onPressed: () {
                              setState(() {
                                _billType = 'Consult';
                                _descCtrl.text = 'OPD Consultation Fee';
                                _qtyCtrl.text = '1';
                                _priceCtrl.text =
                                    (clinic.defaultConsultFeePaise / 100)
                                        .toStringAsFixed(0);
                              });
                            },
                          ),
                          VeayosButton(
                            label: 'Create Bill',
                            size: VeayosButtonSize.sm,
                            onPressed: isOffline
                                ? null
                                : () => _createSingleOrQuickBill(
                                    clinic.gstRatePct,
                                  ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: VeayosSpace.s4),
                  VeayosSectionCard(
                    title: 'Bills, Receipts & Refunds (${bills.length})',
                    trailing: Wrap(
                      spacing: VeayosSpace.s1,
                      children: [
                        for (final s in const [
                          'All',
                          'Unpaid',
                          'Partial',
                          'Paid',
                          'Refunded',
                        ])
                          ChoiceChip(
                            label: Text(s),
                            selected: _statusFilter == s,
                            onSelected: (_) =>
                                setState(() => _statusFilter = s),
                          ),
                      ],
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
                              for (final b in bills) ...[
                                Container(
                                  margin: const EdgeInsets.only(
                                    bottom: VeayosSpace.s3,
                                  ),
                                  padding: const EdgeInsets.all(VeayosSpace.s3),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      VeayosRadius.md,
                                    ),
                                    border: Border.all(color: c.borderDefault),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${b.billNumber} · ${patientMap[b.patientId]?.name ?? b.patientId} (${patientMap[b.patientId]?.uhid ?? '—'})',
                                              style: VeayosTypography
                                                  .bodyDefaultStrong
                                                  .copyWith(
                                                    color: c.textPrimary,
                                                  ),
                                            ),
                                          ),
                                          VeayosChip(
                                            label: b.status,
                                            tone: switch (b.status) {
                                              'Paid' => VeayosChipTone.success,
                                              'Partial' =>
                                                VeayosChipTone.warning,
                                              'Refunded' =>
                                                VeayosChipTone.critical,
                                              _ => VeayosChipTone.brand,
                                            },
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: VeayosSpace.s1),
                                      Text(
                                        'Total ₹${(b.totalPaise / 100).toStringAsFixed(2)} · Paid ₹${(b.paidPaise / 100).toStringAsFixed(2)} · Refunded ₹${(b.refundedPaise / 100).toStringAsFixed(2)} · Due ₹${(b.duePaise / 100).toStringAsFixed(2)}',
                                        style: VeayosTypography.dataSmall
                                            .copyWith(color: c.textSecondary),
                                      ),
                                      const SizedBox(height: VeayosSpace.s2),
                                      Wrap(
                                        spacing: VeayosSpace.s2,
                                        children: [
                                          if (canCollect && b.duePaise > 0)
                                            VeayosButton(
                                              label: 'Record Payment',
                                              size: VeayosButtonSize.sm,
                                              onPressed: isOffline
                                                  ? null
                                                  : () => setState(() {
                                                      _activeBillId = b.id;
                                                      _isRefundForm = false;
                                                      _payRupeesCtrl.text =
                                                          (b.duePaise / 100)
                                                              .toStringAsFixed(
                                                                2,
                                                              );
                                                    }),
                                            ),
                                          if (canCollect &&
                                              b.netCollectedPaise > 0)
                                            VeayosButton(
                                              label: 'Issue Refund',
                                              size: VeayosButtonSize.sm,
                                              variant:
                                                  VeayosButtonVariant.secondary,
                                              onPressed: isOffline
                                                  ? null
                                                  : () => setState(() {
                                                      _activeBillId = b.id;
                                                      _isRefundForm = true;
                                                      _payRupeesCtrl.text =
                                                          (b.netCollectedPaise /
                                                                  100)
                                                              .toStringAsFixed(
                                                                2,
                                                              );
                                                    }),
                                            ),
                                          VeayosButton(
                                            label: 'Receipt PDF',
                                            size: VeayosButtonSize.sm,
                                            variant: VeayosButtonVariant.ghost,
                                            onPressed: () =>
                                                _printBillReceipt(b),
                                          ),
                                        ],
                                      ),
                                      if (_activeBillId == b.id) ...[
                                        const SizedBox(height: VeayosSpace.s2),
                                        Wrap(
                                          spacing: VeayosSpace.s2,
                                          runSpacing: VeayosSpace.s2,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.end,
                                          children: [
                                            DropdownButton<String>(
                                              value: _payMode,
                                              items: const ['Cash', 'UPI']
                                                  .map(
                                                    (m) => DropdownMenuItem(
                                                      value: m,
                                                      child: Text(m),
                                                    ),
                                                  )
                                                  .toList(),
                                              onChanged: (v) => setState(
                                                () => _payMode = v ?? 'Cash',
                                              ),
                                            ),
                                            SizedBox(
                                              width: 110,
                                              child: VeayosField(
                                                label: 'Amount (₹)',
                                                isNumeric: true,
                                                controller: _payRupeesCtrl,
                                              ),
                                            ),
                                            SizedBox(
                                              width: 140,
                                              child: VeayosField(
                                                label: _payMode == 'UPI'
                                                    ? 'UPI UTR'
                                                    : 'Ref (Optional)',
                                                controller: _refCtrl,
                                              ),
                                            ),
                                            if (_isRefundForm)
                                              SizedBox(
                                                width: 160,
                                                child: VeayosField(
                                                  label: 'Refund Reason',
                                                  controller: _reasonCtrl,
                                                ),
                                              ),
                                            VeayosButton(
                                              label: _isRefundForm
                                                  ? 'Submit Refund'
                                                  : 'Save Payment',
                                              size: VeayosButtonSize.sm,
                                              onPressed: () =>
                                                  _submitPaymentOrRefund(b),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                  ),
                ],
                if (_tab == 'All' || _tab == 'Prescriptions') ...[
                  const SizedBox(height: VeayosSpace.s4),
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
                ],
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}
