// File: lib/features/pharmacy/data/purchase_repository.dart
// Purpose: Repository and Riverpod providers for Suppliers, Purchase Entries, and Purchase Returns.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../admin/data/branch_state.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/purchase_models.dart';

/// Contract for pharmacy supplier directory, procurement invoices, and purchase returns.
abstract class PurchaseRepository {
  /// Lists clinic suppliers (Pharmacist & Doctor).
  Future<List<SupplierModel>> listSuppliers();

  /// Creates or updates a clinic supplier (Pharmacist only on server).
  Future<SupplierModel> saveSupplier({
    String? supplierId,
    required String name,
    String? contactPerson,
    String? phone,
    String? email,
    String? gstin,
    String? drugLicenseNo,
    String? address,
    bool isActive = true,
  });

  /// Lists clinic purchase invoices (Pharmacist & Doctor).
  Future<List<PurchaseEntryModel>> listPurchases({String? supplierId});

  /// Records a purchase invoice, creating or incrementing stock batches atomically.
  Future<PurchaseEntryModel> recordPurchaseEntry({
    required String supplierId,
    required String invoiceNumber,
    required String invoiceDate,
    String? notes,
    required List<PurchaseLineInputModel> items,
  });

  /// Lists clinic supplier purchase returns (Pharmacist & Doctor).
  Future<List<PurchaseReturnModel>> listPurchaseReturns({String? supplierId});

  /// Records a supplier purchase return, decreasing stock batches atomically.
  Future<PurchaseReturnModel> recordPurchaseReturn({
    required String supplierId,
    String? purchaseEntryId,
    required String returnDate,
    required String reason,
    required List<PurchaseReturnLineInputModel> items,
  });
}

/// Amplify AppSync implementation of [PurchaseRepository].
class AmplifyPurchaseRepository implements PurchaseRepository {
  /// Creates an [AmplifyPurchaseRepository].
  AmplifyPurchaseRepository(this._amplify, [this._readBranchId]);

  final AmplifyService _amplify;
  final String? Function()? _readBranchId;

  @override
  Future<List<SupplierModel>> listSuppliers() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listClinicSuppliers }',
      fieldName: 'listClinicSuppliers',
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => SupplierModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<SupplierModel> saveSupplier({
    String? supplierId,
    required String name,
    String? contactPerson,
    String? phone,
    String? email,
    String? gstin,
    String? drugLicenseNo,
    String? address,
    bool isActive = true,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createOrUpdateSupplier(payloadJson: $p) }',
      fieldName: 'createOrUpdateSupplier',
      variables: {
        'p': jsonEncode({
          if (supplierId != null && supplierId.isNotEmpty)
            'supplierId': supplierId,
          'name': name.trim(),
          if (contactPerson != null && contactPerson.trim().isNotEmpty)
            'contactPerson': contactPerson.trim(),
          if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
          if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
          if (gstin != null && gstin.trim().isNotEmpty) 'gstin': gstin.trim(),
          if (drugLicenseNo != null && drugLicenseNo.trim().isNotEmpty)
            'drugLicenseNo': drugLicenseNo.trim(),
          if (address != null && address.trim().isNotEmpty)
            'address': address.trim(),
          'isActive': isActive,
        }),
      },
      isMutation: true,
    );
    return SupplierModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<PurchaseEntryModel>> listPurchases({String? supplierId}) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'query($s: ID, $b: String) { listClinicPurchases(supplierId: $s, branchId: $b) }',
      fieldName: 'listClinicPurchases',
      variables: {
        's': supplierId,
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
      },
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) =>
              PurchaseEntryModel.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  @override
  Future<PurchaseEntryModel> recordPurchaseEntry({
    required String supplierId,
    required String invoiceNumber,
    required String invoiceDate,
    String? notes,
    required List<PurchaseLineInputModel> items,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { recordPurchaseEntry(payloadJson: $p) }',
      fieldName: 'recordPurchaseEntry',
      variables: {
        'p': jsonEncode({
          'supplierId': supplierId,
          if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
          'invoiceNumber': invoiceNumber.trim(),
          'invoiceDate': invoiceDate.trim(),
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
          'items': items.map((e) => e.toJson()).toList(),
        }),
      },
      isMutation: true,
    );
    return PurchaseEntryModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<PurchaseReturnModel>> listPurchaseReturns({
    String? supplierId,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'query($s: ID, $b: String) { listClinicPurchaseReturns(supplierId: $s, branchId: $b) }',
      fieldName: 'listClinicPurchaseReturns',
      variables: {
        's': supplierId,
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
      },
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) =>
              PurchaseReturnModel.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  @override
  Future<PurchaseReturnModel> recordPurchaseReturn({
    required String supplierId,
    String? purchaseEntryId,
    required String returnDate,
    required String reason,
    required List<PurchaseReturnLineInputModel> items,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { recordPurchaseReturn(payloadJson: $p) }',
      fieldName: 'recordPurchaseReturn',
      variables: {
        'p': jsonEncode({
          'supplierId': supplierId,
          if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
          if (purchaseEntryId != null && purchaseEntryId.isNotEmpty)
            'purchaseEntryId': purchaseEntryId,
          'returnDate': returnDate.trim(),
          'reason': reason.trim(),
          'items': items.map((e) => e.toJson()).toList(),
        }),
      },
      isMutation: true,
    );
    return PurchaseReturnModel.fromJson(Map<String, dynamic>.from(data as Map));
  }
}

/// Repository provider for clinic pharmacy suppliers, purchases, and returns.
final purchaseRepositoryProvider = Provider<PurchaseRepository>(
  (ref) => AmplifyPurchaseRepository(
    ref.watch(amplifyServiceProvider),
    () => ref.read(activeBranchIdProvider),
  ),
);

/// Clinic suppliers scoped to Pharmacist or Doctor session.
final suppliersProvider = FutureProvider.autoDispose<List<SupplierModel>>((
  ref,
) async {
  final session = ref.watch(authControllerProvider).valueOrNull;
  if (session == null ||
      (session.role != ClinicRole.pharmacist &&
          session.role != ClinicRole.doctor)) {
    return const [];
  }
  return ref.watch(purchaseRepositoryProvider).listSuppliers();
});

/// Branch purchase entries scoped to Pharmacist or Doctor session.
final purchasesProvider = FutureProvider.autoDispose<List<PurchaseEntryModel>>((
  ref,
) async {
  final session = ref.watch(authControllerProvider).valueOrNull;
  ref.watch(activeBranchIdProvider);
  if (session == null ||
      (session.role != ClinicRole.pharmacist &&
          session.role != ClinicRole.doctor)) {
    return const [];
  }
  return ref.watch(purchaseRepositoryProvider).listPurchases();
});

/// Branch purchase returns scoped to Pharmacist or Doctor session.
final purchaseReturnsProvider =
    FutureProvider.autoDispose<List<PurchaseReturnModel>>((ref) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      ref.watch(activeBranchIdProvider);
      if (session == null ||
          (session.role != ClinicRole.pharmacist &&
              session.role != ClinicRole.doctor)) {
        return const [];
      }
      return ref.watch(purchaseRepositoryProvider).listPurchaseReturns();
    });
