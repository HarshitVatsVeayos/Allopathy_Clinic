// File: lib/features/billing/presentation/billing_screen.dart
// Purpose: S10 Billing screen with server-computed integer paise, clinic GSTIN/GST rate, part payments (Cash/UPI), receipts, and refunds.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import '../../patients/data/patient_repository.dart';
import '../../patients/domain/patient_models.dart';
import '../data/billing_repository.dart';
import '../data/receipt_pdf_builder.dart';
import '../domain/billing_models.dart';

/// Clinic Billing, Part-Payments (`Cash`/`UPI`), Receipts & Refunds screen (`S10`).
class BillingScreen extends ConsumerStatefulWidget {
  /// Creates a [BillingScreen].
  const BillingScreen({super.key});

  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen> {
  String _selectedPatientId = '';
  String? _linkedDispenseId;
  String _statusFilter = 'All';
  final List<BillLineItemModel> _draftItems = [];

  @override
  void initState() {
    super.initState();
    final pending = ref.read(pendingPharmacyBillProvider);
    if (pending != null) {
      _selectedPatientId = pending.patientId;
      _linkedDispenseId = pending.dispenseId;
      _draftItems.addAll(pending.items);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(pendingPharmacyBillProvider.notifier).state = null;
        }
      });
    }
  }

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
  String? _actionError;

  @override
  void dispose() {
    for (final c in [
      _descCtrl,
      _qtyCtrl,
      _priceCtrl,
      _discCtrl,
      _payRupeesCtrl,
      _refCtrl,
      _reasonCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _addLine(int clinicGstPct) {
    final desc = _descCtrl.text.trim();
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    final priceRupees = double.tryParse(_priceCtrl.text.trim());
    final discRupees = double.tryParse(_discCtrl.text.trim()) ?? 0;
    if (desc.isEmpty || qty <= 0 || priceRupees == null || priceRupees < 0) {
      setState(
        () => _actionError = 'Enter item description, qty > 0, and unit price.',
      );
      return;
    }
    setState(() {
      _actionError = null;
      _draftItems.add(
        BillLineItemModel(
          description: desc,
          qty: qty,
          unitPricePaise: (priceRupees * 100).round(),
          discountPaise: (discRupees * 100).round(),
          gstPct: clinicGstPct,
        ),
      );
      _descCtrl.clear();
      _priceCtrl.clear();
      _discCtrl.text = '0';
    });
  }

  Future<void> _createBill() async {
    if (_selectedPatientId.isEmpty || _draftItems.isEmpty) {
      setState(
        () => _actionError = 'Select a patient and add at least one line item.',
      );
      return;
    }
    setState(() => _actionError = null);
    try {
      await ref
          .read(billingRepositoryProvider)
          .createBill(
            patientId: _selectedPatientId,
            items: _draftItems,
            dispenseId: _linkedDispenseId,
          );
      _draftItems.clear();
      _linkedDispenseId = null;
      ref.invalidate(billListProvider);
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  Future<void> _submitPaymentOrRefund(BillModel bill) async {
    final rupees = double.tryParse(_payRupeesCtrl.text.trim());
    final amountPaise = rupees == null ? 0 : (rupees * 100).round();
    if (amountPaise <= 0) {
      setState(() => _actionError = 'Amount must be greater than zero.');
      return;
    }
    setState(() => _actionError = null);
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
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  Future<void> _printReceipt(
    ClinicSettingsModel clinic,
    BillModel bill,
    PatientModel? patient,
  ) async {
    final letterhead = await resolveLetterheadPrintConfig(
      repo: ref.read(letterheadRepositoryProvider),
    );
    final bytes = await ReceiptPdfBuilder.buildReceipt(
      clinic: clinic,
      bill: bill,
      patient: patient,
      letterhead: letterhead,
    );
    await Printing.layoutPdf(
      name: 'Receipt-${bill.billNumber}.pdf',
      onLayout: (_) async => bytes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final conn = ref.watch(connectivityProvider);
    final role =
        ref.watch(authControllerProvider).valueOrNull?.role ??
        ClinicRole.receptionist;
    final canWrite =
        role == ClinicRole.receptionist ||
        role == ClinicRole.pharmacist ||
        role == ClinicRole.doctor;
    final patients = ref.watch(patientListProvider).valueOrNull ?? [];
    final patientMap = {for (final p in patients) p.id: p};
    final billsAsync = ref.watch(billListProvider);
    final clinic =
        ref.watch(clinicSettingsProvider).valueOrNull ??
        const ClinicSettingsModel(
          clinicId: 'clinic-a',
          name: 'VEAYOS Clinic',
          defaultConsultFeePaise: 50000,
        );

    final bills = (billsAsync.valueOrNull ?? []).where((b) {
      if (_statusFilter == 'All') return true;
      return b.status == _statusFilter;
    }).toList();

    if (role == ClinicRole.platformAdmin) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.info,
          title: 'Billing access restricted',
          message: 'Doctor, Receptionist, and Pharmacist handle clinic bills.',
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_actionError != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Billing error',
              message: _actionError!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          VeayosSectionCard(
            title: 'Clinic Billing Settings (Server Authoritative)',
            child: Wrap(
              spacing: VeayosSpace.s3,
              runSpacing: VeayosSpace.s2,
              children: [
                VeayosChip(
                  label: 'Clinic: ${clinic.name}',
                  tone: VeayosChipTone.brand,
                ),
                VeayosChip(
                  label:
                      'GSTIN: ${(clinic.gstin ?? '').isEmpty ? 'Unregistered' : clinic.gstin}',
                  tone: VeayosChipTone.neutral,
                ),
                VeayosChip(
                  label: 'GST Rate: ${clinic.gstRatePct}%',
                  tone: VeayosChipTone.accent,
                ),
                VeayosChip(
                  label:
                      'Consult Fee: ${formatPaise(clinic.defaultConsultFeePaise)}',
                  tone: VeayosChipTone.brand,
                ),
              ],
            ),
          ),
          const SizedBox(height: VeayosSpace.s4),
          if (!canWrite || role == ClinicRole.platformAdmin) ...[
            const VeayosAlertBanner(
              severity: VeayosAlertSeverity.info,
              title: 'Read-only billing view',
              message:
                  'Bills and Cash/UPI payments are created by this clinic\'s Doctor, Receptionist, or Pharmacist.',
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (canWrite && role != ClinicRole.platformAdmin) ...[
            VeayosSectionCard(
              title:
                  'Create Bill (Integer Paise · Server Calculates GST & Totals)',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DropdownButton<String>(
                        value: patients.any((p) => p.id == _selectedPatientId)
                            ? _selectedPatientId
                            : null,
                        hint: const Text('Select patient'),
                        items: [
                          for (final p in patients)
                            DropdownMenuItem(
                              value: p.id,
                              child: Text('${p.uhid} · ${p.name}'),
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _selectedPatientId = v ?? ''),
                      ),
                      if (role != ClinicRole.pharmacist)
                        VeayosButton(
                          label:
                              '+ Consult Fee (${formatPaise(clinic.defaultConsultFeePaise)})',
                          size: VeayosButtonSize.sm,
                          variant: VeayosButtonVariant.secondary,
                          onPressed: () => setState(() {
                            _draftItems.add(
                              BillLineItemModel(
                                description: 'OPD Consultation Fee',
                                qty: 1,
                                unitPricePaise: clinic.defaultConsultFeePaise,
                                gstPct: clinic.gstRatePct,
                              ),
                            );
                          }),
                        ),
                      if (_linkedDispenseId != null)
                        const VeayosChip(
                          label: 'Pharmacy dispense linked',
                          tone: VeayosChipTone.brand,
                        ),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        flex: 3,
                        child: VeayosField(
                          label: 'Item Description',
                          controller: _descCtrl,
                        ),
                      ),
                      const SizedBox(width: VeayosSpace.s2),
                      Expanded(
                        child: VeayosField(
                          label: 'Qty',
                          isNumeric: true,
                          controller: _qtyCtrl,
                        ),
                      ),
                      const SizedBox(width: VeayosSpace.s2),
                      Expanded(
                        child: VeayosField(
                          label: 'Price (₹)',
                          isNumeric: true,
                          controller: _priceCtrl,
                        ),
                      ),
                      const SizedBox(width: VeayosSpace.s2),
                      Expanded(
                        child: VeayosField(
                          label: 'Disc (₹)',
                          isNumeric: true,
                          controller: _discCtrl,
                        ),
                      ),
                      const SizedBox(width: VeayosSpace.s2),
                      VeayosButton(
                        label: 'Add Item',
                        size: VeayosButtonSize.sm,
                        variant: VeayosButtonVariant.secondary,
                        onPressed: () => _addLine(clinic.gstRatePct),
                      ),
                    ],
                  ),
                  if (_draftItems.isNotEmpty) ...[
                    const SizedBox(height: VeayosSpace.s3),
                    for (var i = 0; i < _draftItems.length; i++)
                      ListTile(
                        dense: true,
                        title: Text(_draftItems[i].description),
                        subtitle: Text(
                          'Qty ${_draftItems[i].qty} × ${formatPaise(_draftItems[i].unitPricePaise)} · Disc ${formatPaise(_draftItems[i].discountPaise)} · GST ${clinic.gstRatePct}%',
                          style: VeayosTypography.dataSmall.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () =>
                              setState(() => _draftItems.removeAt(i)),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: VeayosButton(
                        label: 'Create Bill',
                        onPressed: conn == VeayosConnectionState.offline
                            ? null
                            : _createBill,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: VeayosSpace.s4),
          ],
          VeayosSectionCard(
            title: 'Bills, Receipts & Refunds (${bills.length})',
            trailing: Wrap(
              spacing: VeayosSpace.s1,
              children: [
                for (final s in [
                  'All',
                  'Unpaid',
                  'Partial',
                  'Paid',
                  'Refunded',
                ])
                  ChoiceChip(
                    label: Text(s),
                    selected: _statusFilter == s,
                    onSelected: (_) => setState(() => _statusFilter = s),
                  ),
              ],
            ),
            child: VeayosStateView(
              isLoading: billsAsync.isLoading,
              isEmpty: bills.isEmpty,
              connectionState: conn,
              errorMessage: billsAsync.hasError
                  ? billsAsync.error.toString()
                  : null,
              emptyTitle: 'No bills recorded',
              emptyMessage:
                  'Create a bill with consultation or pharmacy charges.',
              onRetry: () => ref.invalidate(billListProvider),
              child: Column(
                children: [
                  for (final b in bills) ...[
                    _BillCard(
                      bill: b,
                      patient: patientMap[b.patientId],
                      canCollect: canWrite,
                      isOffline: conn == VeayosConnectionState.offline,
                      onStartPayment: () => setState(() {
                        _activeBillId = b.id;
                        _isRefundForm = false;
                        _payRupeesCtrl.text = (b.duePaise / 100)
                            .toStringAsFixed(2);
                      }),
                      onStartRefund: () => setState(() {
                        _activeBillId = b.id;
                        _isRefundForm = true;
                        _payRupeesCtrl.text = (b.netCollectedPaise / 100)
                            .toStringAsFixed(2);
                      }),
                      onPrint: () =>
                          _printReceipt(clinic, b, patientMap[b.patientId]),
                    ),
                    if (_activeBillId == b.id) ...[
                      const SizedBox(height: VeayosSpace.s2),
                      Container(
                        padding: const EdgeInsets.all(VeayosSpace.s3),
                        decoration: BoxDecoration(
                          color: c.surfaceSunken,
                          borderRadius: BorderRadius.circular(VeayosRadius.md),
                          border: Border.all(color: c.borderDefault),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isRefundForm
                                  ? 'Issue Manual Refund (${b.billNumber})'
                                  : 'Record Manual Payment (${b.billNumber})',
                              style: VeayosTypography.bodySmall.copyWith(
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary,
                              ),
                            ),
                            const SizedBox(height: VeayosSpace.s2),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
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
                                  onChanged: (v) =>
                                      setState(() => _payMode = v ?? 'Cash'),
                                ),
                                const SizedBox(width: VeayosSpace.s2),
                                Expanded(
                                  child: VeayosField(
                                    label: 'Amount (₹)',
                                    isNumeric: true,
                                    controller: _payRupeesCtrl,
                                  ),
                                ),
                                const SizedBox(width: VeayosSpace.s2),
                                Expanded(
                                  child: VeayosField(
                                    label: _payMode == 'UPI'
                                        ? 'UPI UTR (Required)'
                                        : 'Ref (Optional)',
                                    controller: _refCtrl,
                                  ),
                                ),
                                if (_isRefundForm) ...[
                                  const SizedBox(width: VeayosSpace.s2),
                                  Expanded(
                                    child: VeayosField(
                                      label: 'Refund Reason (Required)',
                                      controller: _reasonCtrl,
                                    ),
                                  ),
                                ],
                                const SizedBox(width: VeayosSpace.s2),
                                VeayosButton(
                                  label: _isRefundForm
                                      ? 'Submit Refund'
                                      : 'Save Payment',
                                  size: VeayosButtonSize.sm,
                                  onPressed: () => _submitPaymentOrRefund(b),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: VeayosSpace.s3),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BillCard extends StatelessWidget {
  const _BillCard({
    required this.bill,
    required this.patient,
    required this.canCollect,
    required this.isOffline,
    required this.onStartPayment,
    required this.onStartRefund,
    required this.onPrint,
  });

  final BillModel bill;
  final PatientModel? patient;
  final bool canCollect;
  final bool isOffline;
  final VoidCallback onStartPayment;
  final VoidCallback onStartRefund;
  final VoidCallback onPrint;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final tone = switch (bill.status) {
      'Paid' => VeayosChipTone.success,
      'Partial' => VeayosChipTone.warning,
      'Refunded' => VeayosChipTone.critical,
      _ => VeayosChipTone.brand,
    };

    return Container(
      padding: const EdgeInsets.all(VeayosSpace.s3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(VeayosRadius.md),
        border: Border.all(color: c.borderDefault),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${bill.billNumber} · ${patient?.name ?? bill.patientId} (${patient?.uhid ?? '—'})',
                  style: VeayosTypography.bodyDefaultStrong.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
              VeayosChip(label: bill.status, tone: tone),
            ],
          ),
          const SizedBox(height: VeayosSpace.s1),
          Text(
            'Subtotal ${formatPaise(bill.subtotalPaise)} + GST (${bill.gstRatePct}%) ${formatPaise(bill.gstPaise)} = Total ${formatPaise(bill.totalPaise)} · '
            'Paid ${formatPaise(bill.paidPaise)} · Refunded ${formatPaise(bill.refundedPaise)} · Due ${formatPaise(bill.duePaise)}',
            style: VeayosTypography.dataSmall.copyWith(color: c.textSecondary),
          ),
          if (bill.payments.isNotEmpty) ...[
            const SizedBox(height: VeayosSpace.s2),
            Wrap(
              spacing: VeayosSpace.s1,
              runSpacing: VeayosSpace.s1,
              children: [
                for (final p in bill.payments)
                  VeayosChip(
                    label:
                        '${p.receiptNumber ?? p.type}: ${p.mode} ${formatPaise(p.amountPaise)}${p.referenceNumber != null ? ' (${p.referenceNumber})' : ''}',
                    tone: p.type == 'Refund'
                        ? VeayosChipTone.critical
                        : VeayosChipTone.success,
                  ),
              ],
            ),
          ],
          const SizedBox(height: VeayosSpace.s2),
          Wrap(
            spacing: VeayosSpace.s2,
            children: [
              if (canCollect && bill.duePaise > 0)
                VeayosButton(
                  label: 'Record Payment',
                  size: VeayosButtonSize.sm,
                  onPressed: isOffline ? null : onStartPayment,
                ),
              if (canCollect && bill.netCollectedPaise > 0)
                VeayosButton(
                  label: 'Issue Refund',
                  size: VeayosButtonSize.sm,
                  variant: VeayosButtonVariant.secondary,
                  onPressed: isOffline ? null : onStartRefund,
                ),
              VeayosButton(
                label: 'Receipt PDF',
                size: VeayosButtonSize.sm,
                variant: VeayosButtonVariant.ghost,
                onPressed: onPrint,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
