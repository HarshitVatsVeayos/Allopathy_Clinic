// File: lib/features/pharmacy/presentation/pharmacy_return_dialog.dart
// Purpose: Modal dialog to record supplier purchase returns and decrement batch stock.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../consultation/data/medicine_master.dart';
import '../domain/pharmacy_models.dart';
import '../domain/purchase_models.dart';

/// Opens the Purchase Return dialog to decrement batch stock and record supplier credit.
Future<void> showPurchaseReturnDialog(
  BuildContext context, {
  required List<SupplierModel> suppliers,
  required List<StockBatchModel> batches,
  required List<MedicineMasterItem> medicines,
  required Future<void> Function({
    required String supplierId,
    required String returnDate,
    required String reason,
    required List<PurchaseReturnLineInputModel> items,
  })
  onSubmit,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PurchaseReturnDialog(
      suppliers: suppliers,
      batches: batches.where((b) => b.quantityOnHand > 0).toList(),
      medicines: medicines,
      onSubmit: onSubmit,
    ),
  );
}

class _PurchaseReturnDialog extends StatefulWidget {
  const _PurchaseReturnDialog({
    required this.suppliers,
    required this.batches,
    required this.medicines,
    required this.onSubmit,
  });

  final List<SupplierModel> suppliers;
  final List<StockBatchModel> batches;
  final List<MedicineMasterItem> medicines;
  final Future<void> Function({
    required String supplierId,
    required String returnDate,
    required String reason,
    required List<PurchaseReturnLineInputModel> items,
  })
  onSubmit;

  @override
  State<_PurchaseReturnDialog> createState() => _PurchaseReturnDialogState();
}

class _PurchaseReturnDialogState extends State<_PurchaseReturnDialog> {
  late String _supplierId;
  late String _batchId;
  final _qtyCtrl = TextEditingController(text: '1');
  final _gstCtrl = TextEditingController(text: '0');
  final _reasonCtrl = TextEditingController();
  final _dateCtrl = TextEditingController(
    text: DateTime.now().toIso8601String().substring(0, 10),
  );
  String? _err;

  @override
  void initState() {
    super.initState();
    _supplierId = widget.suppliers.isNotEmpty ? widget.suppliers.first.id : '';
    final eligible = _eligibleBatches();
    _batchId = eligible.isNotEmpty ? eligible.first.id : '';
  }

  List<StockBatchModel> _eligibleBatches() =>
      widget.batches.where(_suppliersMatch).toList();

  bool _suppliersMatch(StockBatchModel b) {
    // Why: Purchase-created batches are bound to supplierId to block cross-supplier returns.
    if ((b.supplierId ?? '').isNotEmpty) {
      return b.supplierId == _supplierId;
    }
    if ((b.supplierName ?? '').isEmpty) return true;
    final matchingSuppliers = widget.suppliers.where(
      (s) => s.id == _supplierId,
    );
    return matchingSuppliers.isEmpty ||
        b.supplierName == matchingSuppliers.first.name;
  }

  String _medicineLabel(String medicineId) {
    for (final m in widget.medicines) {
      if (m.id == medicineId) return m.brandName;
    }
    return medicineId;
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _gstCtrl.dispose();
    _reasonCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    final gst = int.tryParse(_gstCtrl.text.trim()) ?? 0;
    final reason = _reasonCtrl.text.trim();
    if (_supplierId.isEmpty ||
        _batchId.isEmpty ||
        qty <= 0 ||
        reason.length < 3) {
      setState(
        () => _err =
            'Select supplier & batch, quantity > 0, and reason (min 3 chars).',
      );
      return;
    }
    final batch = widget.batches.firstWhere((b) => b.id == _batchId);
    // Why: Prevent returning more stock than remains in the selected batch before submitting.
    if (qty > batch.quantityOnHand) {
      setState(
        () => _err =
            'Cannot return more than available quantity (${batch.quantityOnHand}).',
      );
      return;
    }
    Navigator.of(context).pop();
    await widget.onSubmit(
      supplierId: _supplierId,
      returnDate: _dateCtrl.text.trim(),
      reason: reason,
      items: [
        PurchaseReturnLineInputModel(
          stockBatchId: batch.id,
          quantityReturned: qty,
          unitCostPaise: batch.purchasePricePaise,
          gstPct: gst.clamp(0, 100),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final eligible = _eligibleBatches();
    if (_batchId.isNotEmpty && !eligible.any((b) => b.id == _batchId)) {
      _batchId = eligible.isNotEmpty ? eligible.first.id : '';
    }
    return AlertDialog(
      title: const Text('Record Purchase Return'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_err != null) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.critical,
                  title: 'Validation',
                  message: _err!,
                ),
                const SizedBox(height: VeayosSpace.s2),
              ],
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: _supplierId.isEmpty ? null : _supplierId,
                decoration: const InputDecoration(labelText: 'Supplier'),
                items: widget.suppliers
                    .map(
                      (s) => DropdownMenuItem(value: s.id, child: Text(s.name)),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _supplierId = v ?? ''),
              ),
              const SizedBox(height: VeayosSpace.s2),
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: _batchId.isEmpty ? null : _batchId,
                decoration: const InputDecoration(labelText: 'Stock Batch'),
                items: eligible
                    .map(
                      (b) => DropdownMenuItem(
                        value: b.id,
                        child: Text(
                          '${_medicineLabel(b.medicineId)} · ${b.batchNumber} (Exp ${b.expiryDate} · Qty ${b.quantityOnHand})',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _batchId = v ?? ''),
              ),
              const SizedBox(height: VeayosSpace.s2),
              Row(
                children: [
                  Expanded(
                    child: VeayosField(
                      label: 'Return Qty',
                      isNumeric: true,
                      controller: _qtyCtrl,
                    ),
                  ),
                  const SizedBox(width: VeayosSpace.s2),
                  SizedBox(
                    width: 90,
                    child: VeayosField(
                      label: 'GST %',
                      isNumeric: true,
                      controller: _gstCtrl,
                    ),
                  ),
                  const SizedBox(width: VeayosSpace.s2),
                  SizedBox(
                    width: 130,
                    child: VeayosField(
                      label: 'Return Date',
                      isNumeric: true,
                      controller: _dateCtrl,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'Return Reason',
                hint: 'Expired / Damaged / Near-expiry',
                controller: _reasonCtrl,
              ),
            ],
          ),
        ),
      ),
      actions: [
        VeayosButton(
          label: 'Cancel',
          variant: VeayosButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        VeayosButton(
          label: 'Confirm Return',
          variant: VeayosButtonVariant.critical,
          onPressed: _submit,
        ),
      ],
    );
  }
}
