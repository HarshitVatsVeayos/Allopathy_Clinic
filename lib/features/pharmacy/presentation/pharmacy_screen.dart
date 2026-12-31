// File: lib/features/pharmacy/presentation/pharmacy_screen.dart
// Purpose: S9 Pharmacy Stock, Suppliers, Purchases, Returns & Atomic Dispensing screen for Pharmacist and Doctor.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../admin/data/admin_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../billing/data/billing_repository.dart';
import '../../billing/domain/billing_models.dart';
import '../../consultation/data/medicine_master.dart';
import '../data/pharmacy_repository.dart';
import '../data/purchase_repository.dart';
import '../domain/pharmacy_models.dart';
import '../domain/purchase_models.dart';
import 'pharmacy_dispense_panel.dart';
import 'pharmacy_inventory_panel.dart';
import 'pharmacy_purchases_panel.dart';

/// Pharmacy Dispense Queue, Inventory Alerts & Suppliers/Purchases screen (`S9`).
class PharmacyScreen extends ConsumerStatefulWidget {
  /// Creates a [PharmacyScreen].
  const PharmacyScreen({super.key});

  @override
  ConsumerState<PharmacyScreen> createState() => _PharmacyScreenState();
}

class _PharmacyScreenState extends ConsumerState<PharmacyScreen> {
  int _tabIndex = 0;
  bool _initializedRoleTab = false;
  bool _submitting = false;
  String? _actionError;
  String? _statusNotice;

  void _refreshAll() {
    ref.invalidate(stockBatchesProvider);
    ref.invalidate(pharmacyMedicinesProvider);
    ref.invalidate(dispenseQueueProvider);
    ref.invalidate(clinicDispensesProvider);
    ref.invalidate(suppliersProvider);
    ref.invalidate(purchasesProvider);
    ref.invalidate(purchaseReturnsProvider);
  }

  Future<T?> _runAction<T>(
    Future<T> Function() fn,
    String Function(T result) successText,
  ) async {
    setState(() {
      _submitting = true;
      _actionError = null;
      _statusNotice = null;
    });
    try {
      final result = await fn();
      _refreshAll();
      if (mounted) setState(() => _statusNotice = successText(result));
      return result;
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
      return null;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _sendToBilling(
    DispenseRecordModel dispense,
    Map<String, String> medNames,
  ) {
    final billItems = dispense.items
        .map(
          (it) => BillLineItemModel(
            description:
                '${medNames[it.medicineId] ?? it.medicineId} (${it.batchNumber})',
            qty: it.quantityDispensed,
            unitPricePaise: it.unitPricePaise,
          ),
        )
        .toList();
    ref.read(pendingPharmacyBillProvider.notifier).state = PendingPharmacyBill(
      patientId: dispense.patientId,
      dispenseId: dispense.id,
      items: billItems,
    );
    GoRouter.maybeOf(context)?.go('/billing');
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.pharmacist && role != ClinicRole.doctor) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Pharmacy access restricted',
          message:
              'PlatformAdmin and Receptionist cannot access Pharmacy stock or dispensing.',
        ),
      );
    }

    final clinic = ref.watch(clinicSettingsProvider).valueOrNull;
    if (role == ClinicRole.doctor &&
        clinic != null &&
        !clinic.inventoryEnabled) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.info,
          title: 'Pharmacy & Inventory Add-on not enabled',
          message:
              'Your clinic is on the Standard OPD plan. Ask VEAYOS Admin to enable the Pharmacy & Inventory add-on to unlock stock batches, purchases, and dispensing.',
        ),
      );
    }

    final isPharmacist = role == ClinicRole.pharmacist;
    if (!_initializedRoleTab) {
      _initializedRoleTab = true;
      _tabIndex = isPharmacist ? 0 : 1;
    }

    final conn = ref.watch(connectivityProvider);
    final isOffline = conn == VeayosConnectionState.offline;

    final batchesAsync = ref.watch(stockBatchesProvider);
    final medsAsync = ref.watch(pharmacyMedicinesProvider);
    final queueAsync = isPharmacist
        ? ref.watch(dispenseQueueProvider)
        : const AsyncValue<List<DispenseQueueRxModel>>.data([]);
    final dispensesAsync = ref.watch(clinicDispensesProvider);
    final suppliersAsync = ref.watch(suppliersProvider);
    final purchasesAsync = ref.watch(purchasesProvider);
    final returnsAsync = ref.watch(purchaseReturnsProvider);

    final batches = batchesAsync.valueOrNull ?? const <StockBatchModel>[];
    final meds = medsAsync.valueOrNull ?? kLabelledTestMedicines;
    final medsById = {for (final m in meds) m.id: m};
    final queue = queueAsync.valueOrNull ?? const <DispenseQueueRxModel>[];
    final dispenses =
        dispensesAsync.valueOrNull ?? const <DispenseRecordModel>[];
    final suppliers = suppliersAsync.valueOrNull ?? const <SupplierModel>[];
    final purchases =
        purchasesAsync.valueOrNull ?? const <PurchaseEntryModel>[];
    final returns = returnsAsync.valueOrNull ?? const <PurchaseReturnModel>[];

    // Why: Keep Dispense Queue (tab 0) and Inventory (tab 1) resilient even if supplier/purchase queries fail.
    final isTab2 = _tabIndex == 2;
    final isLoading = isTab2
        ? (suppliersAsync.isLoading && !suppliersAsync.hasValue) ||
              (purchasesAsync.isLoading && !purchasesAsync.hasValue)
        : (batchesAsync.isLoading && !batchesAsync.hasValue) ||
              (isPharmacist && queueAsync.isLoading && !queueAsync.hasValue);
    final asyncErr = isTab2
        ? (suppliersAsync.hasError
              ? suppliersAsync.error.toString()
              : (purchasesAsync.hasError
                    ? purchasesAsync.error.toString()
                    : (returnsAsync.hasError
                          ? returnsAsync.error.toString()
                          : null)))
        : (batchesAsync.hasError
              ? batchesAsync.error.toString()
              : (isPharmacist && queueAsync.hasError
                    ? queueAsync.error.toString()
                    : null));

    final repo = ref.read(pharmacyRepositoryProvider);
    final pRepo = ref.read(purchaseRepositoryProvider);

    return ListView(
      padding: const EdgeInsets.all(VeayosSpace.s6),
      children: [
        Wrap(
          spacing: VeayosSpace.s2,
          runSpacing: VeayosSpace.s2,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: VeayosSpace.s2,
              runSpacing: VeayosSpace.s2,
              children: [
                if (isPharmacist)
                  ChoiceChip(
                    label: Text('Dispense Queue (${queue.length})'),
                    selected: _tabIndex == 0,
                    onSelected: (_) => setState(() => _tabIndex = 0),
                  ),
                ChoiceChip(
                  label: Text('Inventory & Alerts (${batches.length})'),
                  selected: _tabIndex == 1,
                  onSelected: (_) => setState(() => _tabIndex = 1),
                ),
                ChoiceChip(
                  label: Text('Suppliers & Purchases (${purchases.length})'),
                  selected: _tabIndex == 2,
                  onSelected: (_) => setState(() => _tabIndex = 2),
                ),
              ],
            ),
            VeayosButton(
              label: 'Refresh',
              size: VeayosButtonSize.sm,
              variant: VeayosButtonVariant.ghost,
              onPressed: isOffline ? null : _refreshAll,
            ),
          ],
        ),
        if (!isPharmacist) ...[
          const SizedBox(height: VeayosSpace.s3),
          const VeayosAlertBanner(
            severity: VeayosAlertSeverity.info,
            title: 'Read-only stock view',
            message:
                'Only the clinic Pharmacist can add stock batches, adjust quantities, record purchases/returns, or dispense medicines.',
          ),
        ],
        if (_statusNotice != null) ...[
          const SizedBox(height: VeayosSpace.s3),
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.success,
            title: 'Saved',
            message: _statusNotice!,
          ),
        ],
        if (_actionError != null) ...[
          const SizedBox(height: VeayosSpace.s3),
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'Pharmacy operation blocked',
            message: _actionError!,
          ),
        ],
        const SizedBox(height: VeayosSpace.s4),
        VeayosStateView(
          isLoading: isLoading,
          isEmpty: false,
          connectionState: conn,
          errorMessage: asyncErr,
          emptyTitle: 'No pharmacy records',
          emptyMessage: 'Add stock batches or suppliers to begin.',
          onRetry: _refreshAll,
          child: switch (_tabIndex) {
            0 when isPharmacist => PharmacyDispensePanel(
              queue: queue,
              batches: batches,
              dispenses: dispenses,
              medicinesById: medsById,
              isOffline: isOffline,
              isSubmitting: _submitting,
              isPharmacist: isPharmacist,
              onDispense: (rxId, items) => _runAction<DispenseRecordModel>(
                () => repo.dispensePrescription(
                  prescriptionId: rxId,
                  items: items,
                ),
                (res) => res.isPartial
                    ? 'Recorded partial dispense and updated batch stock atomically.'
                    : 'Completed full dispense and reduced batch stock atomically.',
              ),
              onSendToBilling: _sendToBilling,
            ),
            2 => PharmacyPurchasesPanel(
              suppliers: suppliers,
              purchases: purchases,
              returns: returns,
              batches: batches,
              medicines: meds,
              isOffline: isOffline,
              isSubmitting: _submitting,
              isPharmacist: isPharmacist,
              onSaveSupplier:
                  ({
                    supplierId,
                    required name,
                    contactPerson,
                    phone,
                    email,
                    gstin,
                    drugLicenseNo,
                    address,
                    required isActive,
                  }) => _runAction<SupplierModel>(
                    () => pRepo.saveSupplier(
                      supplierId: supplierId,
                      name: name,
                      contactPerson: contactPerson,
                      phone: phone,
                      email: email,
                      gstin: gstin,
                      drugLicenseNo: drugLicenseNo,
                      address: address,
                      isActive: isActive,
                    ),
                    (s) => 'Saved supplier ${s.name}.',
                  ),
              onRecordPurchase:
                  ({
                    required supplierId,
                    required invoiceNumber,
                    required invoiceDate,
                    notes,
                    required items,
                  }) => _runAction<PurchaseEntryModel>(
                    () => pRepo.recordPurchaseEntry(
                      supplierId: supplierId,
                      invoiceNumber: invoiceNumber,
                      invoiceDate: invoiceDate,
                      notes: notes,
                      items: items,
                    ),
                    (pe) =>
                        'Posted purchase ${pe.invoiceNumber} and updated batches in one transaction.',
                  ),
              onRecordReturn:
                  ({
                    required supplierId,
                    required returnDate,
                    required reason,
                    required items,
                  }) => _runAction<PurchaseReturnModel>(
                    () => pRepo.recordPurchaseReturn(
                      supplierId: supplierId,
                      returnDate: returnDate,
                      reason: reason,
                      items: items,
                    ),
                    (pr) =>
                        'Recorded return ${pr.returnNumber} and decreased batch stock atomically.',
                  ),
            ),
            _ => PharmacyInventoryPanel(
              batches: batches,
              medicines: meds,
              isOffline: isOffline,
              isSubmitting: _submitting,
              isPharmacist: isPharmacist,
              onCreateBatch:
                  ({
                    required medicineId,
                    required batchNumber,
                    required expiryDate,
                    required quantityOnHand,
                    required lowStockThreshold,
                    required mrpPaise,
                    required purchasePricePaise,
                    supplierName,
                  }) => _runAction(
                    () => repo.createStockBatch(
                      medicineId: medicineId,
                      batchNumber: batchNumber,
                      expiryDate: expiryDate,
                      quantityOnHand: quantityOnHand,
                      lowStockThreshold: lowStockThreshold,
                      mrpPaise: mrpPaise,
                      purchasePricePaise: purchasePricePaise,
                      supplierName: supplierName,
                    ),
                    (_) => 'Added batch $batchNumber.',
                  ),
              onAdjustBatch:
                  ({required stockBatchId, required delta, required reason}) =>
                      _runAction(
                        () => repo.adjustStockBatch(
                          stockBatchId: stockBatchId,
                          delta: delta,
                          reason: reason,
                        ),
                        (_) => 'Updated batch stock ($delta).',
                      ),
              onCreateMedicine:
                  ({
                    required genericName,
                    required brandName,
                    required drugClass,
                    required form,
                    required strength,
                    required unit,
                  }) => _runAction(
                    () => repo.createClinicMedicine(
                      genericName: genericName,
                      brandName: brandName,
                      drugClass: drugClass,
                      form: form,
                      strength: strength,
                      unit: unit,
                    ),
                    (m) => 'Saved medicine ${m.brandName}.',
                  ),
            ),
          },
        ),
      ],
    );
  }
}
