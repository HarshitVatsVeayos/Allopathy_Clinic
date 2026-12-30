// File: lib/features/pharmacy/presentation/pharmacy_purchase_dialogs.dart
// Purpose: Stateful dialog to record Purchase Invoices (GRN) and add/create StockBatch lines.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../consultation/data/medicine_master.dart';
import '../domain/pharmacy_models.dart';
import '../domain/purchase_models.dart';

/// Opens the Purchase Entry dialog to record an invoice and create/add to batches.
Future<void> showPurchaseEntryDialog(
  BuildContext context, {
  required List<SupplierModel> suppliers,
  required List<MedicineMasterItem> medicines,
  required Future<void> Function({
    required String supplierId,
    required String invoiceNumber,
    required String invoiceDate,
    String? notes,
    required List<PurchaseLineInputModel> items,
  })
  onSubmit,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PurchaseEntryDialog(
      suppliers: suppliers.where((s) => s.isActive).toList(),
      medicines: medicines,
      onSubmit: onSubmit,
    ),
  );
}

class _PurchaseEntryDialog extends StatefulWidget {
  const _PurchaseEntryDialog({
    required this.suppliers,
    required this.medicines,
    required this.onSubmit,
  });

  final List<SupplierModel> suppliers;
  final List<MedicineMasterItem> medicines;
  final Future<void> Function({
    required String supplierId,
    required String invoiceNumber,
    required String invoiceDate,
    String? notes,
    required List<PurchaseLineInputModel> items,
  })
  onSubmit;

  @override
  State<_PurchaseEntryDialog> createState() => _PurchaseEntryDialogState();
}

class _PurchaseEntryDialogState extends State<_PurchaseEntryDialog> {
  late String _supplierId;
  late String _medicineId;
  final _invCtrl = TextEditingController();
  final _dateCtrl = TextEditingController(
    text: DateTime.now().toIso8601String().substring(0, 10),
  );
  final _notesCtrl = TextEditingController();
  final _batchCtrl = TextEditingController();
  final _expCtrl = TextEditingController(text: '2028-12-31');
  final _qtyCtrl = TextEditingController(text: '10');
  final _freeCtrl = TextEditingController(text: '0');
  final _costCtrl = TextEditingController(text: '5.00');
  final _mrpCtrl = TextEditingController(text: '8.00');
  final _gstCtrl = TextEditingController(text: '12');
  final List<PurchaseLineInputModel> _lines = [];
  String? _err;

  @override
  void initState() {
    super.initState();
    _supplierId = widget.suppliers.isNotEmpty ? widget.suppliers.first.id : '';
    _medicineId = widget.medicines.isNotEmpty ? widget.medicines.first.id : '';
  }

  @override
  void dispose() {
    for (final c in [
      _invCtrl,
      _dateCtrl,
      _notesCtrl,
      _batchCtrl,
      _expCtrl,
      _qtyCtrl,
      _freeCtrl,
      _costCtrl,
      _mrpCtrl,
      _gstCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _appendCurrentLine() {
    final batchNo = _batchCtrl.text.trim();
    final exp = _expCtrl.text.trim();
    final qty = int.tryParse(_qtyCtrl.text.trim());
    final free = int.tryParse(_freeCtrl.text.trim()) ?? 0;
    final costR = double.tryParse(_costCtrl.text.trim());
    final mrpR = double.tryParse(_mrpCtrl.text.trim());
    final gst = int.tryParse(_gstCtrl.text.trim()) ?? 0;
    if (_medicineId.isEmpty ||
        batchNo.isEmpty ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(exp) ||
        qty == null ||
        qty <= 0 ||
        costR == null ||
        costR < 0 ||
        mrpR == null ||
        mrpR <= 0 ||
        mrpR < costR) {
      setState(
        () => _err =
            'Enter medicine, batch no, valid YYYY-MM-DD expiry, qty > 0, and MRP >= cost.',
      );
      return false;
    }
    final med = widget.medicines.firstWhere(
      (m) => m.id == _medicineId,
      orElse: () => widget.medicines.first,
    );
    setState(() {
      _err = null;
      _lines.add(
        PurchaseLineInputModel(
          medicineId: med.id,
          medicineName: med.brandName,
          batchNumber: batchNo,
          expiryDate: exp,
          quantityPurchased: qty,
          freeQuantity: free < 0 ? 0 : free,
          purchasePricePaise: (costR * 100).round(),
          mrpPaise: (mrpR * 100).round(),
          gstPct: gst.clamp(0, 100),
        ),
      );
      _batchCtrl.clear();
    });
    return true;
  }

  Future<void> _submit() async {
    if (_supplierId.isEmpty || _invCtrl.text.trim().isEmpty) {
      setState(() => _err = 'Select active supplier and enter invoice number.');
      return;
    }
    if (_lines.isEmpty && !_appendCurrentLine()) return;
    if (_batchCtrl.text.trim().isNotEmpty && !_appendCurrentLine()) return;
    Navigator.of(context).pop();
    await widget.onSubmit(
      supplierId: _supplierId,
      invoiceNumber: _invCtrl.text.trim(),
      invoiceDate: _dateCtrl.text.trim(),
      notes: _notesCtrl.text.trim(),
      items: [..._lines],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return AlertDialog(
      title: const Text('Record Purchase Invoice (GRN)'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_err != null) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.critical,
                  title: 'Purchase check',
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
              Row(
                children: [
                  Expanded(
                    child: VeayosField(
                      label: 'Invoice Number',
                      hint: 'INV-2026-01',
                      controller: _invCtrl,
                    ),
                  ),
                  const SizedBox(width: VeayosSpace.s2),
                  SizedBox(
                    width: 140,
                    child: VeayosField(
                      label: 'Invoice Date',
                      isNumeric: true,
                      controller: _dateCtrl,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              Text(
                'Add Batch Line (creates or increments batch)',
                style: VeayosTypography.label.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: VeayosSpace.s2),
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: _medicineId.isEmpty ? null : _medicineId,
                decoration: const InputDecoration(labelText: 'Medicine'),
                items: widget.medicines
                    .map(
                      (m) => DropdownMenuItem(
                        value: m.id,
                        child: Text(
                          '${m.brandName} (${m.genericName} ${m.strength})',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _medicineId = v ?? ''),
              ),
              const SizedBox(height: VeayosSpace.s2),
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s2,
                children: [
                  SizedBox(
                    width: 130,
                    child: VeayosField(
                      label: 'Batch No.',
                      hint: 'B-2026',
                      controller: _batchCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: VeayosField(
                      label: 'Expiry',
                      isNumeric: true,
                      controller: _expCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 75,
                    child: VeayosField(
                      label: 'Qty',
                      isNumeric: true,
                      controller: _qtyCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 75,
                    child: VeayosField(
                      label: 'Free',
                      isNumeric: true,
                      controller: _freeCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: VeayosField(
                      label: 'Cost (₹)',
                      isNumeric: true,
                      controller: _costCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: VeayosField(
                      label: 'MRP (₹)',
                      isNumeric: true,
                      controller: _mrpCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 75,
                    child: VeayosField(
                      label: 'GST %',
                      isNumeric: true,
                      controller: _gstCtrl,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosButton(
                label: 'Add Line to Invoice (${_lines.length})',
                size: VeayosButtonSize.sm,
                variant: VeayosButtonVariant.secondary,
                onPressed: _appendCurrentLine,
              ),
              for (final l in _lines)
                Padding(
                  padding: const EdgeInsets.only(top: VeayosSpace.s1),
                  child: Text(
                    '• ${l.medicineName} · ${l.batchNumber} (${l.expiryDate}) · ${l.quantityPurchased}+${l.freeQuantity} free @ ${formatPharmacyPaise(l.purchasePricePaise)}',
                    style: VeayosTypography.caption.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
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
        VeayosButton(label: 'Post Purchase', onPressed: _submit),
      ],
    );
  }
}
