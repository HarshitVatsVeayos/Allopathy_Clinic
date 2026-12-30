// File: lib/features/pharmacy/presentation/pharmacy_supplier_dialog.dart
// Purpose: Modal dialog for adding and editing clinic pharmacy suppliers.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/purchase_models.dart';

/// Opens the Supplier create/edit dialog.
Future<void> showSupplierDialog(
  BuildContext context, {
  SupplierModel? existing,
  required Future<void> Function({
    String? supplierId,
    required String name,
    String? contactPerson,
    String? phone,
    String? email,
    String? gstin,
    String? drugLicenseNo,
    String? address,
    required bool isActive,
  })
  onSave,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SupplierDialog(existing: existing, onSave: onSave),
  );
}

class _SupplierDialog extends StatefulWidget {
  const _SupplierDialog({this.existing, required this.onSave});

  final SupplierModel? existing;
  final Future<void> Function({
    String? supplierId,
    required String name,
    String? contactPerson,
    String? phone,
    String? email,
    String? gstin,
    String? drugLicenseNo,
    String? address,
    required bool isActive,
  })
  onSave;

  @override
  State<_SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends State<_SupplierDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _contactCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _gstinCtrl;
  late final TextEditingController _dlCtrl;
  late final TextEditingController _addrCtrl;
  late bool _isActive;
  String? _err;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _contactCtrl = TextEditingController(text: e?.contactPerson ?? '');
    _phoneCtrl = TextEditingController(text: e?.phone ?? '');
    _emailCtrl = TextEditingController(text: e?.email ?? '');
    _gstinCtrl = TextEditingController(text: e?.gstin ?? '');
    _dlCtrl = TextEditingController(text: e?.drugLicenseNo ?? '');
    _addrCtrl = TextEditingController(text: e?.address ?? '');
    _isActive = e?.isActive ?? true;
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _contactCtrl,
      _phoneCtrl,
      _emailCtrl,
      _gstinCtrl,
      _dlCtrl,
      _addrCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.length < 2) {
      setState(() => _err = 'Enter supplier name (at least 2 characters).');
      return;
    }
    // Why: Indian GSTIN follows a strict 15-character format; catch typos before calling AppSync.
    final gstin = _gstinCtrl.text.trim().toUpperCase();
    if (gstin.isNotEmpty &&
        !RegExp(r'^[0-9]{2}[0-9A-Z]{13}$').hasMatch(gstin)) {
      setState(
        () => _err = 'GSTIN must be 15 alphanumeric characters or blank.',
      );
      return;
    }
    Navigator.of(context).pop();
    await widget.onSave(
      supplierId: widget.existing?.id,
      name: name,
      contactPerson: _contactCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      gstin: gstin,
      drugLicenseNo: _dlCtrl.text.trim(),
      address: _addrCtrl.text.trim(),
      isActive: _isActive,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add Supplier' : 'Edit Supplier'),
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
              VeayosField(
                label: 'Supplier Name',
                hint: 'MedLine Pharma TEST',
                controller: _nameCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(label: 'Contact Person', controller: _contactCtrl),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'Phone',
                isNumeric: true,
                controller: _phoneCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(label: 'Email', controller: _emailCtrl),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'GSTIN (Optional 15-char)',
                hint: '27AABCV1234F1Z5',
                controller: _gstinCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'Drug License No.',
                hint: 'DL-20B/21B',
                controller: _dlCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(label: 'Address', controller: _addrCtrl),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active Supplier'),
                value: _isActive,
                onChanged: (v) => setState(() => _isActive = v),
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
        VeayosButton(label: 'Save Supplier', onPressed: _submit),
      ],
    );
  }
}
