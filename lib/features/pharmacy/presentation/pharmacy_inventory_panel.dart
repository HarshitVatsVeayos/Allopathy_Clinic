// File: lib/features/pharmacy/presentation/pharmacy_inventory_panel.dart
// Purpose: Pharmacy StockBatch inventory, expiry/low-stock alerts, batch creation, and atomic adjustments.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../consultation/data/medicine_master.dart';
import '../domain/pharmacy_models.dart';

/// Displays clinic inventory batches, low-stock/expiry alerts, batch entry, and adjustments.
class PharmacyInventoryPanel extends StatefulWidget {
  /// Creates a [PharmacyInventoryPanel].
  const PharmacyInventoryPanel({
    super.key,
    required this.batches,
    required this.medicines,
    required this.isOffline,
    required this.isSubmitting,
    required this.isPharmacist,
    required this.onCreateBatch,
    required this.onAdjustBatch,
    required this.onCreateMedicine,
  });

  final List<StockBatchModel> batches;
  final List<MedicineMasterItem> medicines;
  final bool isOffline;
  final bool isSubmitting;
  final bool isPharmacist;
  final Future<void> Function({
    required String medicineId,
    required String batchNumber,
    required String expiryDate,
    required int quantityOnHand,
    required int lowStockThreshold,
    required int mrpPaise,
    required int purchasePricePaise,
    String? supplierName,
  })
  onCreateBatch;
  final Future<void> Function({
    required String stockBatchId,
    required int delta,
    required String reason,
  })
  onAdjustBatch;
  final Future<MedicineMasterItem?> Function({
    required String genericName,
    required String brandName,
    required String drugClass,
    required String form,
    required String strength,
    required String unit,
  })
  onCreateMedicine;

  @override
  State<PharmacyInventoryPanel> createState() => _PharmacyInventoryPanelState();
}

class _PharmacyInventoryPanelState extends State<PharmacyInventoryPanel> {
  String _search = '';
  String _alertFilter = 'All';

  String _selectedMedId = '';
  final _batchNoCtrl = TextEditingController();
  final _expiryCtrl = TextEditingController(text: '2028-12-31');
  final _qtyCtrl = TextEditingController(text: '20');
  final _threshCtrl = TextEditingController(text: '5');
  final _mrpCtrl = TextEditingController(text: '10.00');
  final _purchaseCtrl = TextEditingController(text: '7.00');
  final _supplierCtrl = TextEditingController();

  bool _showNewMedForm = false;
  final _genericCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _classCtrl = TextEditingController(text: 'Other');
  final _strengthCtrl = TextEditingController();
  String _medForm = 'Tablet';

  String? _adjustBatchId;
  final _deltaCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  String? _localError;

  @override
  void dispose() {
    for (final c in [
      _batchNoCtrl,
      _expiryCtrl,
      _qtyCtrl,
      _threshCtrl,
      _mrpCtrl,
      _purchaseCtrl,
      _supplierCtrl,
      _genericCtrl,
      _brandCtrl,
      _classCtrl,
      _strengthCtrl,
      _deltaCtrl,
      _reasonCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submitNewBatch() async {
    final meds = widget.medicines;
    final medId = meds.any((m) => m.id == _selectedMedId)
        ? _selectedMedId
        : (meds.isNotEmpty ? meds.first.id : '');
    final batchNo = _batchNoCtrl.text.trim();
    final expiry = _expiryCtrl.text.trim();
    final qty = int.tryParse(_qtyCtrl.text.trim());
    final thresh = int.tryParse(_threshCtrl.text.trim()) ?? 10;
    final mrpRupees = double.tryParse(_mrpCtrl.text.trim());
    final purRupees = double.tryParse(_purchaseCtrl.text.trim()) ?? 0;

    if (medId.isEmpty ||
        batchNo.isEmpty ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(expiry) ||
        qty == null ||
        qty < 0 ||
        mrpRupees == null ||
        mrpRupees < 0) {
      setState(
        () => _localError =
            'Enter medicine, batch number, YYYY-MM-DD expiry, qty >= 0, and MRP >= 0.',
      );
      return;
    }

    setState(() => _localError = null);
    await widget.onCreateBatch(
      medicineId: medId,
      batchNumber: batchNo,
      expiryDate: expiry,
      quantityOnHand: qty,
      lowStockThreshold: thresh < 0 ? 0 : thresh,
      mrpPaise: (mrpRupees * 100).round(),
      purchasePricePaise: (purRupees * 100).round(),
      supplierName: _supplierCtrl.text.trim().isEmpty
          ? null
          : _supplierCtrl.text.trim(),
    );
    if (!mounted) return;
    _batchNoCtrl.clear();
    _supplierCtrl.clear();
  }

  Future<void> _submitNewMedicine() async {
    final gen = _genericCtrl.text.trim();
    final brand = _brandCtrl.text.trim();
    final str = _strengthCtrl.text.trim();
    if (gen.isEmpty || brand.isEmpty || str.isEmpty) {
      setState(
        () => _localError =
            'Enter generic name, brand name, and strength for the new medicine.',
      );
      return;
    }
    setState(() => _localError = null);
    final created = await widget.onCreateMedicine(
      genericName: gen,
      brandName: brand,
      drugClass: _classCtrl.text.trim().isEmpty
          ? 'Other'
          : _classCtrl.text.trim(),
      form: _medForm,
      strength: str,
      unit: _medForm,
    );
    if (!mounted || created == null) return;
    _genericCtrl.clear();
    _brandCtrl.clear();
    _strengthCtrl.clear();
    setState(() {
      _selectedMedId = created.id;
      _showNewMedForm = false;
    });
  }

  Future<void> _submitAdjustment(StockBatchModel batch) async {
    final delta = int.tryParse(_deltaCtrl.text.trim());
    final reason = _reasonCtrl.text.trim();
    if (delta == null || delta == 0 || reason.length < 3) {
      setState(
        () => _localError =
            'Enter a non-zero integer delta and reason (min 3 chars).',
      );
      return;
    }
    setState(() => _localError = null);
    await widget.onAdjustBatch(
      stockBatchId: batch.id,
      delta: delta,
      reason: reason,
    );
    if (!mounted) return;
    _deltaCtrl.clear();
    _reasonCtrl.clear();
    setState(() => _adjustBatchId = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final medMap = {for (final m in widget.medicines) m.id: m};
    final lowCount = widget.batches.where((b) => b.isLowStock).length;
    final expSoonCount = widget.batches.where((b) => b.isExpiringSoon).length;
    final expiredCount = widget.batches.where((b) => b.isExpired).length;

    final filtered = widget.batches.where((b) {
      if (_alertFilter == 'LowStock' && !b.isLowStock) return false;
      if (_alertFilter == 'ExpiringSoon' && !b.isExpiringSoon) return false;
      if (_alertFilter == 'Expired' && !b.isExpired) return false;
      if (_search.trim().isEmpty) return true;
      final q = _search.trim().toLowerCase();
      final med = medMap[b.medicineId];
      return b.batchNumber.toLowerCase().contains(q) ||
          (med?.brandName.toLowerCase().contains(q) ?? false) ||
          (med?.genericName.toLowerCase().contains(q) ?? false);
    }).toList();

    final currentMedId = widget.medicines.any((m) => m.id == _selectedMedId)
        ? _selectedMedId
        : (widget.medicines.isNotEmpty ? widget.medicines.first.id : '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (expiredCount > 0 || lowCount > 0 || expSoonCount > 0) ...[
          VeayosAlertBanner(
            severity: expiredCount > 0
                ? VeayosAlertSeverity.critical
                : VeayosAlertSeverity.warning,
            title: 'Inventory Alerts',
            message:
                'Low stock: $lowCount · Expiring <=30d: $expSoonCount · Expired: $expiredCount (expired batches cannot be dispensed).',
          ),
          const SizedBox(height: VeayosSpace.s4),
        ],
        if (_localError != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'Validation notice',
            message: _localError!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        if (widget.isPharmacist) ...[
          VeayosSectionCard(
            title: 'Add Stock Batch',
            trailing: VeayosButton(
              label: _showNewMedForm ? 'Hide New Medicine' : '+ New Medicine',
              size: VeayosButtonSize.sm,
              variant: VeayosButtonVariant.ghost,
              onPressed: () =>
                  setState(() => _showNewMedForm = !_showNewMedForm),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_showNewMedForm) ...[
                  Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s2,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      SizedBox(
                        width: 170,
                        child: VeayosField(
                          label: 'Generic name',
                          controller: _genericCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: VeayosField(
                          label: 'Brand name',
                          controller: _brandCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 130,
                        child: VeayosField(
                          label: 'Strength',
                          hint: '500 mg',
                          controller: _strengthCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 130,
                        child: DropdownButtonFormField<String>(
                          value: _medForm,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Form'),
                          items: const [
                            DropdownMenuItem(
                              value: 'Tablet',
                              child: Text('Tablet'),
                            ),
                            DropdownMenuItem(
                              value: 'Capsule',
                              child: Text('Capsule'),
                            ),
                            DropdownMenuItem(
                              value: 'Syrup',
                              child: Text('Syrup'),
                            ),
                            DropdownMenuItem(
                              value: 'Injection',
                              child: Text('Injection'),
                            ),
                          ],
                          onChanged: (v) =>
                              setState(() => _medForm = v ?? 'Tablet'),
                        ),
                      ),
                      SizedBox(
                        width: 130,
                        child: VeayosField(
                          label: 'Drug class',
                          controller: _classCtrl,
                        ),
                      ),
                      VeayosButton(
                        label: 'Save Medicine',
                        size: VeayosButtonSize.sm,
                        variant: VeayosButtonVariant.secondary,
                        onPressed: (widget.isOffline || widget.isSubmitting)
                            ? null
                            : _submitNewMedicine,
                      ),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s4),
                ],
                Wrap(
                  spacing: VeayosSpace.s3,
                  runSpacing: VeayosSpace.s3,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    if (widget.medicines.isNotEmpty)
                      SizedBox(
                        width: 260,
                        child: DropdownButtonFormField<String>(
                          value: currentMedId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Medicine',
                          ),
                          items: widget.medicines
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m.id,
                                  child: Text(
                                    m.displayLabel,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _selectedMedId = v ?? ''),
                        ),
                      ),
                    SizedBox(
                      width: 140,
                      child: VeayosField(
                        label: 'Batch number',
                        controller: _batchNoCtrl,
                      ),
                    ),
                    SizedBox(
                      width: 170,
                      child: VeayosDateField(
                        label: 'Expiry (YYYY-MM-DD)',
                        controller: _expiryCtrl,
                      ),
                    ),
                    SizedBox(
                      width: 95,
                      child: VeayosField(
                        label: 'Qty',
                        isNumeric: true,
                        controller: _qtyCtrl,
                      ),
                    ),
                    SizedBox(
                      width: 115,
                      child: VeayosField(
                        label: 'Low alert <=',
                        isNumeric: true,
                        controller: _threshCtrl,
                      ),
                    ),
                    SizedBox(
                      width: 105,
                      child: VeayosField(
                        label: 'MRP (₹)',
                        isNumeric: true,
                        controller: _mrpCtrl,
                      ),
                    ),
                    SizedBox(
                      width: 115,
                      child: VeayosField(
                        label: 'Purchase (₹)',
                        isNumeric: true,
                        controller: _purchaseCtrl,
                      ),
                    ),
                    SizedBox(
                      width: 160,
                      child: VeayosField(
                        label: 'Supplier (optional)',
                        controller: _supplierCtrl,
                      ),
                    ),
                    VeayosButton(
                      label: widget.isSubmitting
                          ? 'Saving...'
                          : 'Add Stock Batch',
                      onPressed: (widget.isOffline || widget.isSubmitting)
                          ? null
                          : _submitNewBatch,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: VeayosSpace.s4),
        ],
        VeayosSectionCard(
          title: 'Stock Batches — FEFO Order (${filtered.length})',
          trailing: SizedBox(
            width: 240,
            child: VeayosField(
              label: 'Search medicine or batch',
              onChanged: (v) => setState(() => _search = v),
            ),
          ),
          // Keep filter chips visible even when a filter yields 0 batches.
          state: VeayosSectionState.normal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s2,
                children: [
                  FilterChip(
                    label: Text('All (${widget.batches.length})'),
                    selected: _alertFilter == 'All',
                    onSelected: (_) => setState(() => _alertFilter = 'All'),
                  ),
                  FilterChip(
                    label: Text('Low Stock ($lowCount)'),
                    selected: _alertFilter == 'LowStock',
                    onSelected: (_) =>
                        setState(() => _alertFilter = 'LowStock'),
                  ),
                  FilterChip(
                    label: Text('Expiring Soon ($expSoonCount)'),
                    selected: _alertFilter == 'ExpiringSoon',
                    onSelected: (_) =>
                        setState(() => _alertFilter = 'ExpiringSoon'),
                  ),
                  FilterChip(
                    label: Text('Expired ($expiredCount)'),
                    selected: _alertFilter == 'Expired',
                    onSelected: (_) => setState(() => _alertFilter = 'Expired'),
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              if (filtered.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(VeayosSpace.s4),
                  decoration: BoxDecoration(
                    color: c.surfaceSunken,
                    borderRadius: BorderRadius.circular(VeayosRadius.md),
                    border: Border.all(
                      color: c.borderDefault,
                      width: VeayosStroke.hairline,
                    ),
                  ),
                  child: Text(
                    'No stock batches match the selected filter.',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                )
              else
                for (final b in filtered) _buildBatchRow(context, c, b, medMap),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBatchRow(
    BuildContext context,
    dynamic c,
    StockBatchModel b,
    Map<String, MedicineMasterItem> medMap,
  ) {
    final med = medMap[b.medicineId];
    final medLabel = med?.displayLabel ?? b.medicineId;
    final adjusting = _adjustBatchId == b.id;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: VeayosSpace.s2),
      padding: const EdgeInsets.all(VeayosSpace.s3),
      decoration: BoxDecoration(
        color: b.isExpired ? c.statusCriticalBg : c.surfaceSunken,
        borderRadius: BorderRadius.circular(VeayosRadius.md),
        border: Border.all(
          color: b.isExpired ? c.borderCritical : c.borderDefault,
          width: VeayosStroke.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s2,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    medLabel,
                    style: VeayosTypography.headingH4.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s1),
                  Text(
                    'Batch ${b.batchNumber} · Exp ${b.expiryDate} · On hand: ${b.quantityOnHand} (Min ${b.lowStockThreshold}) · MRP ${formatPharmacyPaise(b.mrpPaise)}',
                    style: VeayosTypography.dataDefault.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: VeayosSpace.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (b.isExpired)
                    const VeayosChip(
                      label: 'Expired',
                      tone: VeayosChipTone.critical,
                    )
                  else if (b.isExpiringSoon)
                    const VeayosChip(
                      label: 'Expiring <=30d',
                      tone: VeayosChipTone.warning,
                    ),
                  if (b.isLowStock)
                    const VeayosChip(
                      label: 'Low Stock',
                      tone: VeayosChipTone.warning,
                    )
                  else if (!b.isExpired)
                    const VeayosChip(
                      label: 'In Stock',
                      tone: VeayosChipTone.success,
                    ),
                  if (widget.isPharmacist)
                    VeayosButton(
                      label: adjusting ? 'Cancel' : 'Adjust Stock',
                      size: VeayosButtonSize.sm,
                      variant: VeayosButtonVariant.secondary,
                      onPressed: widget.isOffline
                          ? null
                          : () => setState(
                              () => _adjustBatchId = adjusting ? null : b.id,
                            ),
                    ),
                ],
              ),
            ],
          ),
          if (adjusting) ...[
            const SizedBox(height: VeayosSpace.s3),
            Wrap(
              spacing: VeayosSpace.s3,
              runSpacing: VeayosSpace.s2,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                SizedBox(
                  width: 120,
                  child: VeayosField(
                    label: 'Delta (+/-)',
                    hint: '-2 or 10',
                    isNumeric: true,
                    controller: _deltaCtrl,
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: VeayosField(
                    label: 'Reason (audited)',
                    hint: 'Damaged pack / Stock count',
                    controller: _reasonCtrl,
                  ),
                ),
                VeayosButton(
                  label: 'Apply Adjustment',
                  size: VeayosButtonSize.sm,
                  onPressed: widget.isSubmitting
                      ? null
                      : () => _submitAdjustment(b),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
