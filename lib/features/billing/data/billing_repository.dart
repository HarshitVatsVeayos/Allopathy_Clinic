// File: lib/features/billing/data/billing_repository.dart
// Purpose: Billing repository communicating with server-enforced AppSync mutations and queries.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../admin/data/branch_state.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/billing_models.dart';

/// Pre-filled billing draft handed over from a Pharmacy dispense transaction.
class PendingPharmacyBill {
  /// Creates a [PendingPharmacyBill].
  const PendingPharmacyBill({
    required this.patientId,
    required this.dispenseId,
    required this.items,
  });

  final String patientId;
  final String dispenseId;
  final List<BillLineItemModel> items;
}

/// Optional pending pharmacy bill passed when Pharmacist selects "Create Pharmacy Bill".
final pendingPharmacyBillProvider = StateProvider<PendingPharmacyBill?>(
  (ref) => null,
);

/// Contract for Billing, manual Cash/UPI payments, receipts, and refunds.
abstract class BillingRepository {
  /// Lists bills and payment/refund history for the signed-in user's clinic.
  Future<List<BillModel>> listBills();

  /// Creates a bill using server-calculated subtotal, clinic GST, and total paise.
  Future<BillModel> createBill({
    required String patientId,
    required List<BillLineItemModel> items,
    String? visitId,
    String? dispenseId,
  });

  /// Records a full or partial manual Cash/UPI payment against a bill.
  Future<void> recordPayment({
    required String billId,
    required String mode,
    required int amountPaise,
    String? referenceNumber,
  });

  /// Issues a manual Cash/UPI refund with mandatory clinical/billing reason.
  Future<void> recordRefund({
    required String billId,
    required String mode,
    required int amountPaise,
    required String reason,
    String? referenceNumber,
  });
}

/// Amplify AppSync implementation of [BillingRepository].
class AmplifyBillingRepository implements BillingRepository {
  /// Creates an [AmplifyBillingRepository].
  AmplifyBillingRepository(this._amplify, [this._readBranchId]);

  final AmplifyService _amplify;
  final String? Function()? _readBranchId;

  @override
  Future<List<BillModel>> listBills() async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document: r'query($b: String) { listClinicBills(branchId: $b) }',
      fieldName: 'listClinicBills',
      variables: {if (branchId != null && branchId.isNotEmpty) 'b': branchId},
    );
    return (data as List<dynamic>? ?? [])
        .map((e) => BillModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<BillModel> createBill({
    required String patientId,
    required List<BillLineItemModel> items,
    String? visitId,
    String? dispenseId,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document: r'mutation($p: AWSJSON!) { createOrPayBill(payloadJson: $p) }',
      fieldName: 'createOrPayBill',
      variables: {
        'p': jsonEncode({
          'patientId': patientId,
          if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
          if (visitId != null && visitId.isNotEmpty) 'visitId': visitId,
          if (dispenseId != null && dispenseId.isNotEmpty)
            'dispenseId': dispenseId,
          'items': items.map((e) => e.toJson()).toList(),
        }),
      },
      isMutation: true,
    );
    return BillModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<void> recordPayment({
    required String billId,
    required String mode,
    required int amountPaise,
    String? referenceNumber,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { recordBillPayment(payloadJson: $p) }',
      fieldName: 'recordBillPayment',
      variables: {
        'p': jsonEncode({
          'billId': billId,
          'mode': mode,
          'amountPaise': amountPaise,
          if (referenceNumber != null && referenceNumber.trim().isNotEmpty)
            'referenceNumber': referenceNumber.trim(),
        }),
      },
      isMutation: true,
    );
  }

  @override
  Future<void> recordRefund({
    required String billId,
    required String mode,
    required int amountPaise,
    required String reason,
    String? referenceNumber,
  }) async {
    await _amplify.executeGraphQL(
      document: r'mutation($p: AWSJSON!) { recordBillRefund(payloadJson: $p) }',
      fieldName: 'recordBillRefund',
      variables: {
        'p': jsonEncode({
          'billId': billId,
          'mode': mode,
          'amountPaise': amountPaise,
          'reason': reason.trim(),
          if (referenceNumber != null && referenceNumber.trim().isNotEmpty)
            'referenceNumber': referenceNumber.trim(),
        }),
      },
      isMutation: true,
    );
  }
}

/// Billing repository provider.
final billingRepositoryProvider = Provider<BillingRepository>(
  (ref) => AmplifyBillingRepository(
    ref.watch(amplifyServiceProvider),
    () => ref.read(activeBranchIdProvider),
  ),
);

/// Clinic branch bills provider scoped to the signed-in session.
final billListProvider = FutureProvider.autoDispose<List<BillModel>>((ref) {
  final session = ref.watch(authControllerProvider).valueOrNull;
  ref.watch(activeBranchIdProvider);
  if (session == null || session.role == ClinicRole.platformAdmin) {
    return const [];
  }
  return ref.watch(billingRepositoryProvider).listBills();
});
