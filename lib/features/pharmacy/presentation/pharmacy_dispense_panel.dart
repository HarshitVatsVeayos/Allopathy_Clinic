// File: lib/features/pharmacy/presentation/pharmacy_dispense_panel.dart
// Purpose: Signed-Rx Dispense Queue with DPDP masking, allergy alerts, FEFO batch selection & partial dispense.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../consultation/data/medicine_master.dart';
import '../domain/pharmacy_models.dart';

/// Displays finalised (`Signed`) prescriptions for FEFO batch selection and atomic dispensing.
class PharmacyDispensePanel extends StatefulWidget {
  /// Creates a [PharmacyDispensePanel].
  const PharmacyDispensePanel({
    super.key,
    required this.queue,
    required this.batches,
    required this.dispenses,
    required this.medicinesById,
    required this.isOffline,
    required this.isSubmitting,
    required this.isPharmacist,
    required this.onDispense,
    required this.onSendToBilling,
  });

  final List<DispenseQueueRxModel> queue;
  final List<StockBatchModel> batches;
  final List<DispenseRecordModel> dispenses;
  final Map<String, MedicineMasterItem> medicinesById;
  final bool isOffline;
  final bool isSubmitting;
  final bool isPharmacist;
  final Future<void> Function(
    String prescriptionId,
    List<DispenseLineRequestModel> items,
  )
  onDispense;
  final void Function(
    DispenseRecordModel dispense,
    Map<String, String> medNames,
  )
  onSendToBilling;

  @override
  State<PharmacyDispensePanel> createState() => _PharmacyDispensePanelState();
}

class _PharmacyDispensePanelState extends State<PharmacyDispensePanel> {
  String _filter = 'Pending';
  final Map<String, String> _selectedBatchByLineKey = {};
  final Map<String, TextEditingController> _qtyCtrls = {};
  String? _validationError;

  @override
  void dispose() {
    for (final c in _qtyCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlFor(String key, int defaultQty) {
    return _qtyCtrls.putIfAbsent(
      key,
      () => TextEditingController(text: defaultQty > 0 ? '$defaultQty' : ''),
    );
  }

  List<StockBatchModel> _eligibleBatches(String medicineId) =>
      widget.batches
          .where(
            (b) =>
                b.medicineId == medicineId &&
                !b.isExpired &&
                b.quantityOnHand > 0,
          )
          .toList()
        ..sort((a, b) => a.expiryDate.compareTo(b.expiryDate));

  Future<void> _submitRxDispense(DispenseQueueRxModel rx) async {
    final requests = <DispenseLineRequestModel>[];
    for (final item in rx.items) {
      if (item.remaining <= 0) continue;
      final lineKey = '${rx.id}|${item.medicineId}';
      final eligible = _eligibleBatches(item.medicineId);
      if (eligible.isEmpty) continue;

      final selectedId = _selectedBatchByLineKey[lineKey] ?? eligible.first.id;
      final batch = eligible.firstWhere(
        (b) => b.id == selectedId,
        orElse: () => eligible.first,
      );
      final ctrl = _ctrlFor(
        lineKey,
        item.remaining.clamp(1, batch.quantityOnHand),
      );
      final qty = int.tryParse(ctrl.text.trim()) ?? 0;
      if (qty <= 0) continue;
      if (qty > item.remaining) {
        setState(
          () => _validationError =
              'Cannot dispense $qty of ${item.medicineName}; only ${item.remaining} remaining.',
        );
        return;
      }
      if (qty > batch.quantityOnHand) {
        setState(
          () => _validationError =
              'Batch ${batch.batchNumber} has only ${batch.quantityOnHand} on hand.',
        );
        return;
      }
      requests.add(
        DispenseLineRequestModel(
          medicineId: item.medicineId,
          stockBatchId: batch.id,
          quantityDispensed: qty,
        ),
      );
    }

    if (requests.isEmpty) {
      setState(
        () => _validationError =
            'Select a non-expired batch and enter a positive dispense quantity.',
      );
      return;
    }

    setState(() => _validationError = null);
    await widget.onDispense(rx.id, requests);
    if (!mounted) return;
    for (final c in _qtyCtrls.values) {
      c.dispose();
    }
    setState(() {
      _qtyCtrls.clear();
      _selectedBatchByLineKey.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final filteredQueue = widget.queue.where((rx) {
      if (_filter == 'All') return true;
      return rx.dispenseStatus != 'Dispensed';
    }).toList();

    final medNames = {
      for (final m in widget.medicinesById.values) m.id: m.brandName,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_validationError != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'Check dispense quantities',
            message: _validationError!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        if (widget.isPharmacist)
          VeayosSectionCard(
            title:
                'Signed Prescription Dispense Queue (${filteredQueue.length})',
            trailing: Wrap(
              spacing: VeayosSpace.s2,
              children: [
                FilterChip(
                  label: const Text('Pending / Partial'),
                  selected: _filter == 'Pending',
                  onSelected: (_) => setState(() => _filter = 'Pending'),
                ),
                FilterChip(
                  label: const Text('All Signed'),
                  selected: _filter == 'All',
                  onSelected: (_) => setState(() => _filter = 'All'),
                ),
              ],
            ),
            state: filteredQueue.isEmpty
                ? VeayosSectionState.empty
                : VeayosSectionState.normal,
            emptyMessage:
                'No finalised (Signed) prescriptions waiting to dispense. Draft and Superseded prescriptions are excluded.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: filteredQueue
                  .map((rx) => _buildRxCard(context, rx))
                  .toList(),
            ),
          ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'Dispense History (${widget.dispenses.length})',
          state: widget.dispenses.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage: 'No pharmacy dispense records yet.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: widget.dispenses.take(20).map((disp) {
              return Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: VeayosSpace.s2),
                padding: const EdgeInsets.all(VeayosSpace.s3),
                decoration: BoxDecoration(
                  color: c.surfaceSunken,
                  borderRadius: BorderRadius.circular(VeayosRadius.md),
                  border: Border.all(
                    color: c.borderDefault,
                    width: VeayosStroke.hairline,
                  ),
                ),
                child: Wrap(
                  spacing: VeayosSpace.s3,
                  runSpacing: VeayosSpace.s2,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Dispense ${disp.id.substring(0, disp.id.length > 8 ? 8 : disp.id.length)} · ${formatPharmacyPaise(disp.estimatedTotalPaise)}',
                          style: VeayosTypography.dataDefault.copyWith(
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: VeayosSpace.s1),
                        Text(
                          disp.items
                              .map(
                                (it) =>
                                    '${medNames[it.medicineId] ?? it.medicineId} x${it.quantityDispensed} (${it.batchNumber})',
                              )
                              .join(', '),
                          style: VeayosTypography.bodySmall.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: VeayosSpace.s2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        VeayosChip(
                          label: disp.isPartial ? 'Partial' : 'Completed',
                          tone: disp.isPartial
                              ? VeayosChipTone.warning
                              : VeayosChipTone.success,
                        ),
                        if (widget.isPharmacist)
                          VeayosButton(
                            label: 'Create Pharmacy Bill',
                            size: VeayosButtonSize.sm,
                            variant: VeayosButtonVariant.secondary,
                            onPressed: widget.isOffline
                                ? null
                                : () => widget.onSendToBilling(disp, medNames),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildRxCard(BuildContext context, DispenseQueueRxModel rx) {
    final c = context.veayosColors;
    final p = rx.patient;
    final statusTone = switch (rx.dispenseStatus) {
      'Dispensed' => VeayosChipTone.success,
      'Partial' => VeayosChipTone.warning,
      _ => VeayosChipTone.neutral,
    };
    final hasRemaining = rx.items.any((i) => i.remaining > 0);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: VeayosSpace.s3),
      padding: const EdgeInsets.all(VeayosSpace.s4),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: BorderRadius.circular(VeayosRadius.md),
        border: Border.all(
          color: c.borderDefault,
          width: VeayosStroke.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: VeayosSpace.s2,
            runSpacing: VeayosSpace.s2,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              VeayosChip(
                label: 'Status: ${rx.dispenseStatus}',
                tone: statusTone,
              ),
              if (rx.signedAtIso != null)
                Text(
                  'Signed: ${rx.signedAtIso!.length >= 10 ? rx.signedAtIso!.substring(0, 10) : rx.signedAtIso!}',
                  style: VeayosTypography.caption.copyWith(
                    color: c.textSecondary,
                  ),
                ),
            ],
          ),
          if (p != null) ...[
            const SizedBox(height: VeayosSpace.s2),
            VeayosPatientHeader(
              initials: p.name.isEmpty ? '?' : p.name[0].toUpperCase(),
              name: p.name,
              ageSex: '${p.ageYears}y · ${p.sex}',
              uhid: p.uhid,
              phone: p.phone,
              abhaNumber: p.abhaNumber,
              allergies: rx.allergies,
              maskedByRole: 'Pharmacist',
            ),
          ],
          if (rx.allergies.isNotEmpty) ...[
            const SizedBox(height: VeayosSpace.s2),
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Allergies on record: ${rx.allergies.join(', ')}',
              message: (rx.allergyOverrideReason ?? '').isNotEmpty
                  ? 'Doctor override noted: ${rx.allergyOverrideReason}'
                  : 'Verify prescribed medicines against allergies before handing over.',
            ),
          ],
          const SizedBox(height: VeayosSpace.s3),
          for (final item in rx.items) ...[
            _buildMedicineDispenseRow(context, rx, item),
            const SizedBox(height: VeayosSpace.s2),
          ],
          if (hasRemaining)
            Align(
              alignment: Alignment.centerRight,
              child: VeayosButton(
                label: widget.isSubmitting
                    ? 'Dispensing...'
                    : 'Dispense & Reduce Stock',
                onPressed: (widget.isOffline || widget.isSubmitting)
                    ? null
                    : () => _submitRxDispense(rx),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMedicineDispenseRow(
    BuildContext context,
    DispenseQueueRxModel rx,
    PharmacyRxItemModel item,
  ) {
    final eligible = _eligibleBatches(item.medicineId);
    final expiredCount = widget.batches
        .where((b) => b.medicineId == item.medicineId && b.isExpired)
        .length;
    final lineKey = '${rx.id}|${item.medicineId}';
    final selectedBatchId = eligible.isEmpty
        ? null
        : (_selectedBatchByLineKey[lineKey] ?? eligible.first.id);
    final selectedBatch = eligible.isEmpty
        ? null
        : eligible.firstWhere(
            (b) => b.id == selectedBatchId,
            orElse: () => eligible.first,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VeayosMedicineLine(
          medicineName: item.medicineName,
          dosageSummary:
              '${item.dose} · ${item.frequency} · ${item.durationDays}d',
          quantityText:
              'Rx ${item.quantity} · Disp ${item.dispensedQuantity} · Rem ${item.remaining}',
          state: rx.allergies.isNotEmpty
              ? VeayosMedicineLineState.flagged
              : VeayosMedicineLineState.normal,
          flagReason: rx.allergies.isNotEmpty
              ? 'Check patient allergies'
              : null,
        ),
        if (item.remaining > 0) ...[
          const SizedBox(height: VeayosSpace.s2),
          if (eligible.isEmpty)
            VeayosChip(
              label: expiredCount > 0
                  ? 'No non-expired stock ($expiredCount expired batch blocked)'
                  : 'Out of stock for this medicine',
              tone: VeayosChipTone.critical,
            )
          else
            Wrap(
              spacing: VeayosSpace.s3,
              runSpacing: VeayosSpace.s2,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                SizedBox(
                  width: 310,
                  child: DropdownButtonFormField<String>(
                    value: selectedBatch!.id,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'FEFO Batch (Non-expired only)',
                    ),
                    items: eligible
                        .map(
                          (b) => DropdownMenuItem(
                            value: b.id,
                            child: Text(
                              '${b.batchNumber} · Exp ${b.expiryDate} · Qty ${b.quantityOnHand} · ${formatPharmacyPaise(b.mrpPaise)}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _selectedBatchByLineKey[lineKey] = v);
                    },
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: VeayosField(
                    label: 'Dispense qty',
                    isNumeric: true,
                    controller: _ctrlFor(
                      lineKey,
                      item.remaining.clamp(1, selectedBatch.quantityOnHand),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ],
    );
  }
}
