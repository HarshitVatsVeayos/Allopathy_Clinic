// File: lib/features/pharmacy/domain/pharmacy_models.dart
// Purpose: Immutable domain models and formatting helpers for Pharmacy StockBatches and Dispensing.

import '../../patients/domain/patient_models.dart';

/// Formats integer paise into ₹ rupees string (e.g. `1250` -> `₹12.50`).
String formatPharmacyPaise(int paise) {
  final rupees = (paise / 100).toStringAsFixed(2);
  return '₹$rupees';
}

/// Server-tracked medicine stock batch with expiry and low-stock alert flags.
class StockBatchModel {
  /// Creates a [StockBatchModel].
  const StockBatchModel({
    required this.id,
    required this.clinicId,
    required this.medicineId,
    required this.batchNumber,
    required this.expiryDate,
    required this.quantityOnHand,
    required this.lowStockThreshold,
    required this.mrpPaise,
    this.purchasePricePaise = 0,
    this.supplierId,
    this.supplierName,
    this.isExpired = false,
    this.isExpiringSoon = false,
    this.isLowStock = false,
  });

  /// Parses AppSync JSON into a [StockBatchModel].
  factory StockBatchModel.fromJson(Map<String, dynamic> j) => StockBatchModel(
    id: (j['id'] ?? '').toString(),
    clinicId: (j['clinicId'] ?? '').toString(),
    medicineId: (j['medicineId'] ?? '').toString(),
    batchNumber: (j['batchNumber'] ?? '').toString(),
    expiryDate: (j['expiryDate'] ?? '').toString(),
    quantityOnHand: (j['quantityOnHand'] as num?)?.toInt() ?? 0,
    lowStockThreshold: (j['lowStockThreshold'] as num?)?.toInt() ?? 10,
    mrpPaise: (j['mrpPaise'] as num?)?.toInt() ?? 0,
    purchasePricePaise: (j['purchasePricePaise'] as num?)?.toInt() ?? 0,
    supplierId: j['supplierId'] as String?,
    supplierName: j['supplierName'] as String?,
    isExpired: j['isExpired'] == true,
    isExpiringSoon: j['isExpiringSoon'] == true,
    isLowStock: j['isLowStock'] == true,
  );

  final String id;
  final String clinicId;
  final String medicineId;
  final String batchNumber;
  final String expiryDate;
  final int quantityOnHand;
  final int lowStockThreshold;
  final int mrpPaise;
  final int purchasePricePaise;
  final String? supplierId;
  final String? supplierName;
  final bool isExpired;
  final bool isExpiringSoon;
  final bool isLowStock;
}

/// Prescribed medicine line item displayed in the Pharmacy Dispense Queue.
class PharmacyRxItemModel {
  /// Creates a [PharmacyRxItemModel].
  const PharmacyRxItemModel({
    required this.medicineId,
    required this.medicineName,
    this.genericName = '',
    this.drugClass = '',
    this.dose = '',
    this.frequency = '',
    this.durationDays = 0,
    required this.quantity,
    this.dispensedQuantity = 0,
  });

  /// Parses JSON into a [PharmacyRxItemModel].
  factory PharmacyRxItemModel.fromJson(Map<String, dynamic> j) =>
      PharmacyRxItemModel(
        medicineId: (j['medicineId'] ?? '').toString(),
        medicineName: (j['medicineName'] ?? '').toString(),
        genericName: (j['genericName'] ?? '').toString(),
        drugClass: (j['drugClass'] ?? '').toString(),
        dose: (j['dose'] ?? '').toString(),
        frequency: (j['frequency'] ?? '').toString(),
        durationDays: (j['durationDays'] as num?)?.toInt() ?? 0,
        quantity: (j['quantity'] as num?)?.toInt() ?? 0,
        dispensedQuantity: (j['dispensedQuantity'] as num?)?.toInt() ?? 0,
      );

  final String medicineId;
  final String medicineName;
  final String genericName;
  final String drugClass;
  final String dose;
  final String frequency;
  final int durationDays;
  final int quantity;
  final int dispensedQuantity;

  /// Remaining units eligible for dispensing.
  int get remaining => (quantity - dispensedQuantity).clamp(0, quantity);
}

/// Signed (finalised, non-Superseded) Prescription ready for dispensing.
class DispenseQueueRxModel {
  /// Creates a [DispenseQueueRxModel].
  const DispenseQueueRxModel({
    required this.id,
    required this.clinicId,
    required this.visitId,
    required this.patientId,
    required this.doctorId,
    required this.status,
    required this.dispenseStatus,
    this.signedAtIso,
    this.allergyOverrideReason,
    this.items = const [],
    this.patient,
    this.allergies = const [],
  });

  /// Parses JSON from `listDispenseQueuePrescriptions`.
  factory DispenseQueueRxModel.fromJson(Map<String, dynamic> j) {
    final rawItems = j['items'] as List<dynamic>? ?? const [];
    final rawPatient = j['patient'];
    final rawAllergies = j['allergies'] as List<dynamic>? ?? const [];
    return DispenseQueueRxModel(
      id: (j['id'] ?? '').toString(),
      clinicId: (j['clinicId'] ?? '').toString(),
      visitId: (j['visitId'] ?? '').toString(),
      patientId: (j['patientId'] ?? '').toString(),
      doctorId: (j['doctorId'] ?? '').toString(),
      status: (j['status'] ?? 'Signed').toString(),
      dispenseStatus: (j['dispenseStatus'] ?? 'Pending').toString(),
      signedAtIso: j['signedAt'] as String?,
      allergyOverrideReason: j['allergyOverrideReason'] as String?,
      items: rawItems
          .map(
            (e) => PharmacyRxItemModel.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
      patient: rawPatient is Map
          ? PatientModel.fromJson(Map<String, dynamic>.from(rawPatient))
          : null,
      allergies: rawAllergies.map((a) => a.toString()).toList(),
    );
  }

  final String id;
  final String clinicId;
  final String visitId;
  final String patientId;
  final String doctorId;
  final String status;
  final String dispenseStatus;
  final String? signedAtIso;
  final String? allergyOverrideReason;
  final List<PharmacyRxItemModel> items;
  final PatientModel? patient;
  final List<String> allergies;
}

/// Request item submitted to `dispensePrescription`.
class DispenseLineRequestModel {
  /// Creates a [DispenseLineRequestModel].
  const DispenseLineRequestModel({
    required this.medicineId,
    required this.stockBatchId,
    required this.quantityDispensed,
  });

  /// Serializes to GraphQL JSON shape.
  Map<String, dynamic> toJson() => {
    'medicineId': medicineId,
    'stockBatchId': stockBatchId,
    'quantityDispensed': quantityDispensed,
  };

  final String medicineId;
  final String stockBatchId;
  final int quantityDispensed;
}

/// Recorded medicine line inside a persisted [DispenseRecordModel].
class DispenseLineSummaryModel {
  /// Creates a [DispenseLineSummaryModel].
  const DispenseLineSummaryModel({
    required this.medicineId,
    required this.stockBatchId,
    this.batchNumber = '',
    required this.quantityDispensed,
    this.unitPricePaise = 0,
  });

  /// Parses JSON into a [DispenseLineSummaryModel].
  factory DispenseLineSummaryModel.fromJson(Map<String, dynamic> j) =>
      DispenseLineSummaryModel(
        medicineId: (j['medicineId'] ?? '').toString(),
        stockBatchId: (j['stockBatchId'] ?? '').toString(),
        batchNumber: (j['batchNumber'] ?? '').toString(),
        quantityDispensed: (j['quantityDispensed'] as num?)?.toInt() ?? 0,
        unitPricePaise: (j['unitPricePaise'] as num?)?.toInt() ?? 0,
      );

  final String medicineId;
  final String stockBatchId;
  final String batchNumber;
  final int quantityDispensed;
  final int unitPricePaise;
}

/// Persisted pharmacy dispense transaction record.
class DispenseRecordModel {
  /// Creates a [DispenseRecordModel].
  const DispenseRecordModel({
    required this.id,
    required this.clinicId,
    required this.prescriptionId,
    required this.patientId,
    required this.pharmacistId,
    required this.dispensedAtIso,
    required this.isPartial,
    this.items = const [],
  });

  /// Parses JSON into a [DispenseRecordModel].
  factory DispenseRecordModel.fromJson(Map<String, dynamic> j) =>
      DispenseRecordModel(
        id: (j['id'] ?? '').toString(),
        clinicId: (j['clinicId'] ?? '').toString(),
        prescriptionId: (j['prescriptionId'] ?? '').toString(),
        patientId: (j['patientId'] ?? '').toString(),
        pharmacistId: (j['pharmacistId'] ?? '').toString(),
        dispensedAtIso: (j['dispensedAt'] ?? '').toString(),
        isPartial: j['isPartial'] == true,
        items: (j['items'] as List<dynamic>? ?? const [])
            .map(
              (e) => DispenseLineSummaryModel.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList(),
      );

  final String id;
  final String clinicId;
  final String prescriptionId;
  final String patientId;
  final String pharmacistId;
  final String dispensedAtIso;
  final bool isPartial;
  final List<DispenseLineSummaryModel> items;

  /// Sum of unit price * quantity across dispensed lines in integer paise.
  int get estimatedTotalPaise => items.fold(
    0,
    (sum, item) => sum + item.quantityDispensed * item.unitPricePaise,
  );
}
