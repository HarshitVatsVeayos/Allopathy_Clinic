// File: lib/features/pharmacy/presentation/pharmacy_screen.dart
// Purpose: S9 Pharmacy Stock, Expiry Alerts, and Atomic Dispensing screen for Pharmacist and Doctor.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../billing/data/billing_repository.dart';
import '../../billing/domain/billing_models.dart';
import '../../consultation/data/medicine_master.dart';
import '../data/pharmacy_repository.dart';
import '../domain/pharmacy_models.dart';
import 'pharmacy_dispense_panel.dart';
import 'pharmacy_inventory_panel.dart';

/// Pharmacy Inventory, Low-Stock/Expiry Alerts & Dispensing screen (`S9`).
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
  }

  Future<void> _handleCreateBatch({
    required String medicineId,
    required String batchNumber,
    required String expiryDate,
    required int quantityOnHand,
    required int lowStockThreshold,
    required int mrpPaise,
    required int purchasePricePaise,
    String? supplierName,
  }) async {
    setState(() {
      _submitting = true;
      _actionError = null;
      _statusNotice = null;
    });
    try {
      await ref
          .read(pharmacyRepositoryProvider)
          .createStockBatch(
            medicineId: medicineId,
            batchNumber: batchNumber,
            expiryDate: expiryDate,
            quantityOnHand: quantityOnHand,
            lowStockThreshold: lowStockThreshold,
            mrpPaise: mrpPaise,
            purchasePricePaise: purchasePricePaise,
            supplierName: supplierName,
          );
      _refreshAll();
      if (mounted) {
        setState(() => _statusNotice = 'Added batch $batchNumber.');
      }
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleAdjustBatch({
    required String stockBatchId,
    required int delta,
    required String reason,
  }) async {
    setState(() {
      _submitting = true;
      _actionError = null;
      _statusNotice = null;
    });
    try {
      await ref
          .read(pharmacyRepositoryProvider)
          .adjustStockBatch(
            stockBatchId: stockBatchId,
            delta: delta,
            reason: reason,
          );
      _refreshAll();
      if (mounted) {
        setState(() => _statusNotice = 'Updated batch stock ($delta).');
      }
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<MedicineMasterItem?> _handleCreateMedicine({
    required String genericName,
    required String brandName,
    required String drugClass,
    required String form,
    required String strength,
    required String unit,
  }) async {
    setState(() {
      _submitting = true;
      _actionError = null;
      _statusNotice = null;
    });
    try {
      final created = await ref
          .read(pharmacyRepositoryProvider)
          .createClinicMedicine(
            genericName: genericName,
            brandName: brandName,
            drugClass: drugClass,
            form: form,
            strength: strength,
            unit: unit,
          );
      ref.invalidate(pharmacyMedicinesProvider);
      if (mounted) {
        setState(() => _statusNotice = 'Saved medicine ${created.brandName}.');
      }
      return created;
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
      return null;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleDispense(
    String prescriptionId,
    List<DispenseLineRequestModel> items,
  ) async {
    setState(() {
      _submitting = true;
      _actionError = null;
      _statusNotice = null;
    });
    try {
      final res = await ref
          .read(pharmacyRepositoryProvider)
          .dispensePrescription(prescriptionId: prescriptionId, items: items);
      _refreshAll();
      if (mounted) {
        setState(
          () => _statusNotice = res.isPartial
              ? 'Recorded partial dispense and updated batch stock atomically.'
              : 'Completed full dispense and reduced batch stock atomically.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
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
              'Admin, Receptionist, and Nurse cannot access Pharmacy stock or dispensing.',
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

    final batches = batchesAsync.valueOrNull ?? const <StockBatchModel>[];
    final meds = medsAsync.valueOrNull ?? kLabelledTestMedicines;
    final medsById = {for (final m in meds) m.id: m};
    final queue = queueAsync.valueOrNull ?? const <DispenseQueueRxModel>[];
    final dispenses =
        dispensesAsync.valueOrNull ?? const <DispenseRecordModel>[];

    final isLoading =
        (batchesAsync.isLoading && !batchesAsync.hasValue) ||
        (isPharmacist && queueAsync.isLoading && !queueAsync.hasValue);
    final asyncErr = batchesAsync.hasError
        ? batchesAsync.error.toString()
        : (isPharmacist && queueAsync.hasError
              ? queueAsync.error.toString()
              : null);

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
                'Only the clinic Pharmacist can add stock batches, adjust quantities, or dispense medicines.',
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
          emptyMessage: 'Add stock batches or sign a prescription to dispense.',
          onRetry: _refreshAll,
          child: _tabIndex == 0 && isPharmacist
              ? PharmacyDispensePanel(
                  queue: queue,
                  batches: batches,
                  dispenses: dispenses,
                  medicinesById: medsById,
                  isOffline: isOffline,
                  isSubmitting: _submitting,
                  isPharmacist: isPharmacist,
                  onDispense: _handleDispense,
                  onSendToBilling: _sendToBilling,
                )
              : PharmacyInventoryPanel(
                  batches: batches,
                  medicines: meds,
                  isOffline: isOffline,
                  isSubmitting: _submitting,
                  isPharmacist: isPharmacist,
                  onCreateBatch: _handleCreateBatch,
                  onAdjustBatch: _handleAdjustBatch,
                  onCreateMedicine: _handleCreateMedicine,
                ),
        ),
      ],
    );
  }
}
