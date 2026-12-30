// File: lib/features/pharmacy/data/pharmacy_repository.dart
// Purpose: Pharmacy repository communicating with server-enforced stock, medicine, queue & dispense APIs.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../admin/data/branch_state.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../consultation/data/medicine_master.dart';
import '../domain/pharmacy_models.dart';

/// Contract for clinic pharmacy inventory, batch adjustments, and atomic dispensing.
abstract class PharmacyRepository {
  /// Lists stock batches for the signed-in clinic sorted FEFO (earliest expiry first).
  Future<List<StockBatchModel>> listStockBatches({String? medicineId});

  /// Creates a new stock batch (Pharmacist only on server).
  Future<StockBatchModel> createStockBatch({
    required String medicineId,
    required String batchNumber,
    required String expiryDate,
    required int quantityOnHand,
    required int lowStockThreshold,
    required int mrpPaise,
    int purchasePricePaise = 0,
    String? supplierName,
  });

  /// Atomically adjusts stock quantity by [delta] with a required audit reason.
  Future<StockBatchModel> adjustStockBatch({
    required String stockBatchId,
    required int delta,
    required String reason,
  });

  /// Creates a clinic medicine master entry (Pharmacist or Doctor).
  Future<MedicineMasterItem> createClinicMedicine({
    required String genericName,
    required String brandName,
    required String drugClass,
    required String form,
    required String strength,
    required String unit,
  });

  /// Lists clinic medicines merged with the labelled TEST starter list.
  Future<List<MedicineMasterItem>> listClinicMedicines();

  /// Lists finalised (`Signed`, non-`Superseded`) prescriptions for Pharmacist dispensing.
  Future<List<DispenseQueueRxModel>> listDispenseQueue();

  /// Atomically dispenses selected batch quantities for a finalised prescription.
  Future<DispenseRecordModel> dispensePrescription({
    required String prescriptionId,
    required List<DispenseLineRequestModel> items,
  });

  /// Lists dispense receipts for the clinic or a specific prescription.
  Future<List<DispenseRecordModel>> listDispenses({String? prescriptionId});
}

/// Amplify AppSync implementation of [PharmacyRepository].
class AmplifyPharmacyRepository implements PharmacyRepository {
  /// Creates an [AmplifyPharmacyRepository].
  AmplifyPharmacyRepository(this._amplify, [this._readBranchId]);

  final AmplifyService _amplify;
  final String? Function()? _readBranchId;

  @override
  Future<List<StockBatchModel>> listStockBatches({String? medicineId}) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'query($m: ID, $b: String) { listClinicStockBatches(medicineId: $m, branchId: $b) }',
      fieldName: 'listClinicStockBatches',
      variables: {
        'm': medicineId,
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
      },
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => StockBatchModel.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  @override
  Future<StockBatchModel> createStockBatch({
    required String medicineId,
    required String batchNumber,
    required String expiryDate,
    required int quantityOnHand,
    required int lowStockThreshold,
    required int mrpPaise,
    int purchasePricePaise = 0,
    String? supplierName,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createStockBatchRecord(payloadJson: $p) }',
      fieldName: 'createStockBatchRecord',
      variables: {
        'p': jsonEncode({
          if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
          'medicineId': medicineId.trim(),
          'batchNumber': batchNumber.trim(),
          'expiryDate': expiryDate.trim(),
          'quantityOnHand': quantityOnHand,
          'lowStockThreshold': lowStockThreshold,
          'mrpPaise': mrpPaise,
          'purchasePricePaise': purchasePricePaise,
          if (supplierName != null && supplierName.trim().isNotEmpty)
            'supplierName': supplierName.trim(),
        }),
      },
      isMutation: true,
    );
    return StockBatchModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<StockBatchModel> adjustStockBatch({
    required String stockBatchId,
    required int delta,
    required String reason,
  }) async {
    final data = await _amplify.executeGraphQL(
      document: r'mutation($p: AWSJSON!) { adjustStockBatch(payloadJson: $p) }',
      fieldName: 'adjustStockBatch',
      variables: {
        'p': jsonEncode({
          'stockBatchId': stockBatchId,
          'delta': delta,
          'reason': reason.trim(),
        }),
      },
      isMutation: true,
    );
    return StockBatchModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<MedicineMasterItem> createClinicMedicine({
    required String genericName,
    required String brandName,
    required String drugClass,
    required String form,
    required String strength,
    required String unit,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createClinicMedicine(payloadJson: $p) }',
      fieldName: 'createClinicMedicine',
      variables: {
        'p': jsonEncode({
          'genericName': genericName.trim(),
          'brandName': brandName.trim(),
          'drugClass': drugClass.trim(),
          'form': form.trim(),
          'strength': strength.trim(),
          'unit': unit.trim(),
        }),
      },
      isMutation: true,
    );
    return MedicineMasterItem.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<MedicineMasterItem>> listClinicMedicines() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listClinicMedicines }',
      fieldName: 'listClinicMedicines',
    );
    final serverMeds = (data as List<dynamic>? ?? [])
        .map(
          (e) =>
              MedicineMasterItem.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
    return [...serverMeds, ...kLabelledTestMedicines];
  }

  @override
  Future<List<DispenseQueueRxModel>> listDispenseQueue() async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'query($b: String) { listDispenseQueuePrescriptions(branchId: $b) }',
      fieldName: 'listDispenseQueuePrescriptions',
      variables: {if (branchId != null && branchId.isNotEmpty) 'b': branchId},
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => DispenseQueueRxModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
  }

  @override
  Future<DispenseRecordModel> dispensePrescription({
    required String prescriptionId,
    required List<DispenseLineRequestModel> items,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $items: AWSJSON!, $b: String) { dispensePrescription(prescriptionId: $id, itemsJson: $items, branchId: $b) }',
      fieldName: 'dispensePrescription',
      variables: {
        'id': prescriptionId,
        'items': jsonEncode(items.map((e) => e.toJson()).toList()),
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
      },
      isMutation: true,
    );
    return DispenseRecordModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<DispenseRecordModel>> listDispenses({
    String? prescriptionId,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'query($id: ID, $b: String) { listClinicDispenses(prescriptionId: $id, branchId: $b) }',
      fieldName: 'listClinicDispenses',
      variables: {
        'id': prescriptionId,
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
      },
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) =>
              DispenseRecordModel.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }
}

/// Repository provider for pharmacy stock and atomic dispensing.
final pharmacyRepositoryProvider = Provider<PharmacyRepository>(
  (ref) => AmplifyPharmacyRepository(
    ref.watch(amplifyServiceProvider),
    () => ref.read(activeBranchIdProvider),
  ),
);

/// Clinic branch stock batches scoped to the signed-in Pharmacist/Doctor session.
final stockBatchesProvider = FutureProvider.autoDispose<List<StockBatchModel>>((
  ref,
) async {
  final session = ref.watch(authControllerProvider).valueOrNull;
  ref.watch(activeBranchIdProvider);
  if (session == null) return const [];
  // Why: Admin, Receptionist, and Nurse are blocked from pharmacy stock data.
  if (session.role != ClinicRole.pharmacist &&
      session.role != ClinicRole.doctor) {
    return const [];
  }
  return ref.watch(pharmacyRepositoryProvider).listStockBatches();
});

/// Clinic medicines merged with labelled TEST medicines, scoped to session.
final pharmacyMedicinesProvider =
    FutureProvider.autoDispose<List<MedicineMasterItem>>((ref) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      if (session == null) return const [];
      if (session.role != ClinicRole.pharmacist &&
          session.role != ClinicRole.doctor) {
        return const [];
      }
      return ref.watch(pharmacyRepositoryProvider).listClinicMedicines();
    });

/// Finalised prescriptions ready for dispensing in active branch (Pharmacist only).
final dispenseQueueProvider =
    FutureProvider.autoDispose<List<DispenseQueueRxModel>>((ref) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      ref.watch(activeBranchIdProvider);
      if (session == null || session.role != ClinicRole.pharmacist) {
        return const [];
      }
      return ref.watch(pharmacyRepositoryProvider).listDispenseQueue();
    });

/// Dispense history receipts scoped to active branch & Pharmacist/Doctor session.
final clinicDispensesProvider =
    FutureProvider.autoDispose<List<DispenseRecordModel>>((ref) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      ref.watch(activeBranchIdProvider);
      if (session == null) return const [];
      if (session.role != ClinicRole.pharmacist &&
          session.role != ClinicRole.doctor) {
        return const [];
      }
      return ref.watch(pharmacyRepositoryProvider).listDispenses();
    });
