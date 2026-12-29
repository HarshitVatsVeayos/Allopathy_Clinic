// File: lib/features/billing/domain/billing_models.dart
// Purpose: Integer-paise Billing, line item, payment, and refund models (server calculates all totals).

import 'dart:convert';

/// Formats integer paise cleanly as Indian Rupees (e.g. `50000` -> `₹500.00`).
String formatPaise(int paise) {
  final sign = paise < 0 ? '-' : '';
  final absVal = paise.abs();
  final rupees = absVal ~/ 100;
  final rem = (absVal % 100).toString().padLeft(2, '0');
  return '$sign₹$rupees.$rem';
}

/// Line item submitted when creating a Bill (server applies Clinic GST rate & calculates totals).
class BillLineItemModel {
  /// Creates a [BillLineItemModel].
  const BillLineItemModel({
    required this.description,
    required this.qty,
    required this.unitPricePaise,
    this.discountPaise = 0,
    this.gstPct = 0,
  });

  /// Parses a JSON map into [BillLineItemModel].
  factory BillLineItemModel.fromJson(Map<String, dynamic> json) =>
      BillLineItemModel(
        description: json['description'] as String? ?? '',
        qty: (json['qty'] as num?)?.toInt() ?? 1,
        unitPricePaise: (json['unitPricePaise'] as num?)?.toInt() ?? 0,
        discountPaise: (json['discountPaise'] as num?)?.toInt() ?? 0,
        gstPct: (json['gstPct'] as num?)?.toInt() ?? 0,
      );

  /// Serializes this line item for the `createOrPayBill` mutation.
  Map<String, dynamic> toJson() => {
    'description': description,
    'qty': qty,
    'unitPricePaise': unitPricePaise,
    'discountPaise': discountPaise,
    'gstPct': gstPct,
  };

  final String description;
  final int qty;
  final int unitPricePaise;
  final int discountPaise;
  final int gstPct;
}

/// Recorded Cash or UPI Payment or Refund linked to a [BillModel].
class PaymentRecordModel {
  /// Creates a [PaymentRecordModel].
  const PaymentRecordModel({
    required this.id,
    required this.billId,
    required this.type,
    required this.mode,
    required this.amountPaise,
    required this.recordedAt,
    this.receiptNumber,
    this.referenceNumber,
    this.reason,
  });

  /// Parses a JSON map into [PaymentRecordModel].
  factory PaymentRecordModel.fromJson(Map<String, dynamic> json) =>
      PaymentRecordModel(
        id: json['id'] as String? ?? '',
        billId: json['billId'] as String? ?? '',
        type: json['type'] as String? ?? 'Payment',
        mode: json['mode'] as String? ?? 'Cash',
        amountPaise: (json['amountPaise'] as num?)?.toInt() ?? 0,
        recordedAt: json['recordedAt'] as String? ?? '',
        receiptNumber: json['receiptNumber'] as String?,
        referenceNumber: json['referenceNumber'] as String?,
        reason: json['reason'] as String?,
      );

  final String id;
  final String billId;
  final String type;
  final String mode;
  final int amountPaise;
  final String recordedAt;
  final String? receiptNumber;
  final String? referenceNumber;
  final String? reason;
}

/// Server-computed Bill with integer paise totals, GSTIN/rate snapshot, and payment ledger.
class BillModel {
  /// Creates a [BillModel].
  const BillModel({
    required this.id,
    required this.clinicId,
    required this.patientId,
    required this.billNumber,
    required this.items,
    required this.subtotalPaise,
    required this.gstPaise,
    required this.totalPaise,
    required this.paidPaise,
    required this.refundedPaise,
    required this.duePaise,
    required this.status,
    required this.payments,
    this.clinicGstin,
    this.gstRatePct = 0,
    this.createdAt = '',
  });

  /// Parses a JSON map returned by `listClinicBills` or `createOrPayBill`.
  factory BillModel.fromJson(Map<String, dynamic> json) {
    final rawItems = json['itemsJson'];
    final decoded = rawItems is String
        ? (jsonDecode(rawItems) as List<dynamic>? ?? [])
        : (rawItems as List<dynamic>? ?? []);
    return BillModel(
      id: json['id'] as String? ?? '',
      clinicId: json['clinicId'] as String? ?? '',
      patientId: json['patientId'] as String? ?? '',
      billNumber: json['billNumber'] as String? ?? '',
      clinicGstin: json['clinicGstin'] as String?,
      gstRatePct: (json['gstRatePct'] as num?)?.toInt() ?? 0,
      subtotalPaise:
          (json['subtotalPaise'] as num?)?.toInt() ??
          (json['totalPaise'] as num?)?.toInt() ??
          0,
      gstPaise: (json['gstPaise'] as num?)?.toInt() ?? 0,
      totalPaise: (json['totalPaise'] as num?)?.toInt() ?? 0,
      paidPaise: (json['paidPaise'] as num?)?.toInt() ?? 0,
      refundedPaise: (json['refundedPaise'] as num?)?.toInt() ?? 0,
      duePaise: (json['duePaise'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'Unpaid',
      createdAt: json['createdAt'] as String? ?? '',
      items: decoded
          .map(
            (e) =>
                BillLineItemModel.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      payments: (json['payments'] as List<dynamic>? ?? [])
          .map(
            (e) => PaymentRecordModel.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
    );
  }

  final String id;
  final String clinicId;
  final String patientId;
  final String billNumber;
  final String? clinicGstin;
  final int gstRatePct;
  final int subtotalPaise;
  final int gstPaise;
  final int totalPaise;
  final int paidPaise;
  final int refundedPaise;
  final int duePaise;
  final String status;
  final String createdAt;
  final List<BillLineItemModel> items;
  final List<PaymentRecordModel> payments;

  /// Net collected paise (`paidPaise - refundedPaise`).
  int get netCollectedPaise => paidPaise - refundedPaise;
}
