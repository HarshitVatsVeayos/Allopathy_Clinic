// File: lib/features/pharmacy/presentation/pharmacy_purchases_panel.dart
// Purpose: Suppliers directory, Purchase Invoices (GRN), and Purchase Returns UI panel.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../consultation/data/medicine_master.dart';
import '../domain/pharmacy_models.dart';
import '../domain/purchase_models.dart';
import 'pharmacy_purchase_dialogs.dart';
import 'pharmacy_return_dialog.dart';
import 'pharmacy_supplier_dialog.dart';

/// Displays pharmacy suppliers, purchase invoices, and purchase returns (`S9` tab).
class PharmacyPurchasesPanel extends StatelessWidget {
  /// Creates a [PharmacyPurchasesPanel].
  const PharmacyPurchasesPanel({
    super.key,
    required this.suppliers,
    required this.purchases,
    required this.returns,
    required this.batches,
    required this.medicines,
    required this.isOffline,
    required this.isSubmitting,
    required this.isPharmacist,
    required this.onSaveSupplier,
    required this.onRecordPurchase,
    required this.onRecordReturn,
  });

  final List<SupplierModel> suppliers;
  final List<PurchaseEntryModel> purchases;
  final List<PurchaseReturnModel> returns;
  final List<StockBatchModel> batches;
  final List<MedicineMasterItem> medicines;
  final bool isOffline;
  final bool isSubmitting;
  final bool isPharmacist;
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
  onSaveSupplier;
  final Future<void> Function({
    required String supplierId,
    required String invoiceNumber,
    required String invoiceDate,
    String? notes,
    required List<PurchaseLineInputModel> items,
  })
  onRecordPurchase;
  final Future<void> Function({
    required String supplierId,
    required String returnDate,
    required String reason,
    required List<PurchaseReturnLineInputModel> items,
  })
  onRecordReturn;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final disabled = isOffline || isSubmitting;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VeayosSectionCard(
          title: 'Suppliers (${suppliers.length})',
          state: suppliers.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage:
              'No suppliers added yet. Add a supplier before recording purchases.',
          trailing: isPharmacist
              ? VeayosButton(
                  label: 'Add Supplier',
                  size: VeayosButtonSize.sm,
                  onPressed: disabled
                      ? null
                      : () =>
                            showSupplierDialog(context, onSave: onSaveSupplier),
                )
              : null,
          child: Column(
            children: [
              for (final s in suppliers)
                ListTile(
                  leading: VeayosChip(
                    label: s.isActive ? 'Active' : 'Inactive',
                    tone: s.isActive
                        ? VeayosChipTone.success
                        : VeayosChipTone.neutral,
                  ),
                  title: Text(
                    s.name,
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    [
                      if ((s.gstin ?? '').isNotEmpty) 'GSTIN: ${s.gstin}',
                      if ((s.drugLicenseNo ?? '').isNotEmpty)
                        'DL: ${s.drugLicenseNo}',
                      if ((s.phone ?? '').isNotEmpty) 'Ph: ${s.phone}',
                    ].join(' · '),
                    style: VeayosTypography.caption.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  trailing: isPharmacist
                      ? VeayosButton(
                          label: 'Edit',
                          size: VeayosButtonSize.sm,
                          variant: VeayosButtonVariant.secondary,
                          onPressed: disabled
                              ? null
                              : () => showSupplierDialog(
                                  context,
                                  existing: s,
                                  onSave: onSaveSupplier,
                                ),
                        )
                      : null,
                ),
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'Purchase Entries / GRN (${purchases.length})',
          state: purchases.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage: 'No purchase invoices recorded.',
          trailing: isPharmacist && suppliers.any((s) => s.isActive)
              ? VeayosButton(
                  label: 'Record Purchase',
                  size: VeayosButtonSize.sm,
                  onPressed: disabled
                      ? null
                      : () => showPurchaseEntryDialog(
                          context,
                          suppliers: suppliers,
                          medicines: medicines,
                          onSubmit: onRecordPurchase,
                        ),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final p in purchases) ...[
                Container(
                  padding: const EdgeInsets.all(VeayosSpace.s3),
                  margin: const EdgeInsets.only(bottom: VeayosSpace.s2),
                  decoration: BoxDecoration(
                    color: c.surfaceSunken,
                    borderRadius: BorderRadius.circular(VeayosRadius.md),
                    border: Border.all(
                      color: c.borderDefault,
                      width: VeayosStroke.hairline,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: VeayosSpace.s2,
                        runSpacing: VeayosSpace.s1,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${p.invoiceNumber} · ${p.supplierName}',
                            style: VeayosTypography.bodyDefaultStrong.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                          VeayosChip(
                            label: p.invoiceDate,
                            tone: VeayosChipTone.neutral,
                          ),
                          VeayosChip(
                            label:
                                'Total: ${formatPharmacyPaise(p.totalPaise)}',
                            tone: VeayosChipTone.brand,
                          ),
                        ],
                      ),
                      const SizedBox(height: VeayosSpace.s1),
                      for (final it in p.items)
                        Text(
                          '• ${it.medicineName} [${it.batchNumber} · Exp ${it.expiryDate}] +${it.quantityPurchased + it.freeQuantity} (${it.batchAction}) · ${formatPharmacyPaise(it.lineTotalPaise)}',
                          style: VeayosTypography.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'Purchase Returns (${returns.length})',
          state: returns.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage: 'No supplier purchase returns recorded.',
          trailing:
              isPharmacist &&
                  suppliers.isNotEmpty &&
                  batches.any((b) => b.quantityOnHand > 0)
              ? VeayosButton(
                  label: 'Record Return',
                  size: VeayosButtonSize.sm,
                  variant: VeayosButtonVariant.secondary,
                  onPressed: disabled
                      ? null
                      : () => showPurchaseReturnDialog(
                          context,
                          suppliers: suppliers,
                          batches: batches,
                          medicines: medicines,
                          onSubmit: onRecordReturn,
                        ),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final r in returns)
                ListTile(
                  leading: VeayosChip(
                    label: r.returnNumber,
                    tone: VeayosChipTone.warning,
                  ),
                  title: Text(
                    '${r.supplierName} · ${r.reason}',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${r.returnDate} · Credit: ${formatPharmacyPaise(r.totalCreditPaise)} (${r.items.map((i) => '${i.batchNumber}: -${i.quantityReturned}').join(', ')})',
                    style: VeayosTypography.caption.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
