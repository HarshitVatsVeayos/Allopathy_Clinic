// File: lib/features/pharmacy/domain/purchase_models.dart
// Purpose: Immutable domain models for Suppliers, Purchase Entries, and Purchase Returns.

/// Pharmacy medicine supplier master record.
class SupplierModel {
  /// Creates a [SupplierModel].
  const SupplierModel({
    required this.id,
    required this.clinicId,
    required this.name,
    this.contactPerson,
    this.phone,
    this.email,
    this.gstin,
    this.drugLicenseNo,
    this.address,
    this.isActive = true,
  });

  /// Parses AppSync JSON into [SupplierModel].
  factory SupplierModel.fromJson(Map<String, dynamic> j) => SupplierModel(
    id: (j['id'] ?? '').toString(),
    clinicId: (j['clinicId'] ?? '').toString(),
    name: (j['name'] ?? '').toString(),
    contactPerson: j['contactPerson'] as String?,
    phone: j['phone'] as String?,
    email: j['email'] as String?,
    gstin: j['gstin'] as String?,
    drugLicenseNo: j['drugLicenseNo'] as String?,
    address: j['address'] as String?,
    isActive: j['isActive'] != false,
  );

  final String id;
  final String clinicId;
  final String name;
  final String? contactPerson;
  final String? phone;
  final String? email;
  final String? gstin;
  final String? drugLicenseNo;
  final String? address;
  final bool isActive;
}

/// Line item submitted when recording a [PurchaseEntryModel].
class PurchaseLineInputModel {
  /// Creates a [PurchaseLineInputModel].
  const PurchaseLineInputModel({
    required this.medicineId,
    required this.medicineName,
    required this.batchNumber,
    required this.expiryDate,
    required this.quantityPurchased,
    this.freeQuantity = 0,
    required this.purchasePricePaise,
    required this.mrpPaise,
    this.lowStockThreshold = 10,
    this.gstPct = 0,
  });

  /// Serializes this line to GraphQL JSON payload format.
  Map<String, dynamic> toJson() => {
    'medicineId': medicineId,
    'medicineName': medicineName,
    'batchNumber': batchNumber,
    'expiryDate': expiryDate,
    'quantityPurchased': quantityPurchased,
    'freeQuantity': freeQuantity,
    'purchasePricePaise': purchasePricePaise,
    'mrpPaise': mrpPaise,
    'lowStockThreshold': lowStockThreshold,
    'gstPct': gstPct,
  };

  final String medicineId;
  final String medicineName;
  final String batchNumber;
  final String expiryDate;
  final int quantityPurchased;
  final int freeQuantity;
  final int purchasePricePaise;
  final int mrpPaise;
  final int lowStockThreshold;
  final int gstPct;
}

/// Server-recorded line inside a persisted [PurchaseEntryModel].
class PurchaseLineResultModel {
  /// Creates a [PurchaseLineResultModel].
  const PurchaseLineResultModel({
    required this.medicineId,
    required this.medicineName,
    required this.batchNumber,
    required this.expiryDate,
    required this.quantityPurchased,
    this.freeQuantity = 0,
    required this.purchasePricePaise,
    required this.mrpPaise,
    this.gstPct = 0,
    this.lineTotalPaise = 0,
    this.stockBatchId = '',
    this.batchAction = 'Created',
  });

  /// Parses JSON into [PurchaseLineResultModel].
  factory PurchaseLineResultModel.fromJson(Map<String, dynamic> j) =>
      PurchaseLineResultModel(
        medicineId: (j['medicineId'] ?? '').toString(),
        medicineName: (j['medicineName'] ?? '').toString(),
        batchNumber: (j['batchNumber'] ?? '').toString(),
        expiryDate: (j['expiryDate'] ?? '').toString(),
        quantityPurchased: (j['quantityPurchased'] as num?)?.toInt() ?? 0,
        freeQuantity: (j['freeQuantity'] as num?)?.toInt() ?? 0,
        purchasePricePaise: (j['purchasePricePaise'] as num?)?.toInt() ?? 0,
        mrpPaise: (j['mrpPaise'] as num?)?.toInt() ?? 0,
        gstPct: (j['gstPct'] as num?)?.toInt() ?? 0,
        lineTotalPaise: (j['lineTotalPaise'] as num?)?.toInt() ?? 0,
        stockBatchId: (j['stockBatchId'] ?? '').toString(),
        batchAction: (j['batchAction'] ?? 'Created').toString(),
      );

  final String medicineId;
  final String medicineName;
  final String batchNumber;
  final String expiryDate;
  final int quantityPurchased;
  final int freeQuantity;
  final int purchasePricePaise;
  final int mrpPaise;
  final int gstPct;
  final int lineTotalPaise;
  final String stockBatchId;
  final String batchAction;
}

/// Persisted supplier purchase invoice creating or incrementing stock batches.
class PurchaseEntryModel {
  /// Creates a [PurchaseEntryModel].
  const PurchaseEntryModel({
    required this.id,
    required this.clinicId,
    required this.supplierId,
    required this.supplierName,
    required this.invoiceNumber,
    required this.invoiceDate,
    required this.subtotalPaise,
    required this.gstPaise,
    required this.totalPaise,
    this.notes,
    required this.recordedAtIso,
    this.items = const [],
  });

  /// Parses JSON into [PurchaseEntryModel].
  factory PurchaseEntryModel.fromJson(Map<String, dynamic> j) =>
      PurchaseEntryModel(
        id: (j['id'] ?? '').toString(),
        clinicId: (j['clinicId'] ?? '').toString(),
        supplierId: (j['supplierId'] ?? '').toString(),
        supplierName: (j['supplierName'] ?? '').toString(),
        invoiceNumber: (j['invoiceNumber'] ?? '').toString(),
        invoiceDate: (j['invoiceDate'] ?? '').toString(),
        subtotalPaise: (j['subtotalPaise'] as num?)?.toInt() ?? 0,
        gstPaise: (j['gstPaise'] as num?)?.toInt() ?? 0,
        totalPaise: (j['totalPaise'] as num?)?.toInt() ?? 0,
        notes: j['notes'] as String?,
        recordedAtIso: (j['recordedAt'] ?? '').toString(),
        items: (j['items'] as List<dynamic>? ?? const [])
            .map(
              (e) => PurchaseLineResultModel.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList(),
      );

  final String id;
  final String clinicId;
  final String supplierId;
  final String supplierName;
  final String invoiceNumber;
  final String invoiceDate;
  final int subtotalPaise;
  final int gstPaise;
  final int totalPaise;
  final String? notes;
  final String recordedAtIso;
  final List<PurchaseLineResultModel> items;
}

/// Line item submitted to record a supplier purchase return.
class PurchaseReturnLineInputModel {
  /// Creates a [PurchaseReturnLineInputModel].
  const PurchaseReturnLineInputModel({
    required this.stockBatchId,
    required this.quantityReturned,
    this.unitCostPaise,
    this.gstPct = 0,
  });

  /// Serializes this line to GraphQL JSON payload format.
  Map<String, dynamic> toJson() => {
    'stockBatchId': stockBatchId,
    'quantityReturned': quantityReturned,
    if (unitCostPaise != null) 'unitCostPaise': unitCostPaise,
    'gstPct': gstPct,
  };

  final String stockBatchId;
  final int quantityReturned;
  final int? unitCostPaise;
  final int gstPct;
}

/// Server-recorded line inside a persisted [PurchaseReturnModel].
class PurchaseReturnLineResultModel {
  /// Creates a [PurchaseReturnLineResultModel].
  const PurchaseReturnLineResultModel({
    required this.stockBatchId,
    required this.medicineId,
    required this.batchNumber,
    required this.quantityReturned,
    required this.unitCostPaise,
    this.gstPct = 0,
    required this.lineTotalPaise,
  });

  /// Parses JSON into [PurchaseReturnLineResultModel].
  factory PurchaseReturnLineResultModel.fromJson(Map<String, dynamic> j) =>
      PurchaseReturnLineResultModel(
        stockBatchId: (j['stockBatchId'] ?? '').toString(),
        medicineId: (j['medicineId'] ?? '').toString(),
        batchNumber: (j['batchNumber'] ?? '').toString(),
        quantityReturned: (j['quantityReturned'] as num?)?.toInt() ?? 0,
        unitCostPaise: (j['unitCostPaise'] as num?)?.toInt() ?? 0,
        gstPct: (j['gstPct'] as num?)?.toInt() ?? 0,
        lineTotalPaise: (j['lineTotalPaise'] as num?)?.toInt() ?? 0,
      );

  final String stockBatchId;
  final String medicineId;
  final String batchNumber;
  final int quantityReturned;
  final int unitCostPaise;
  final int gstPct;
  final int lineTotalPaise;
}

/// Persisted supplier purchase return record atomically decrementing stock.
class PurchaseReturnModel {
  /// Creates a [PurchaseReturnModel].
  const PurchaseReturnModel({
    required this.id,
    required this.clinicId,
    required this.supplierId,
    required this.supplierName,
    this.purchaseEntryId,
    required this.returnNumber,
    required this.returnDate,
    required this.reason,
    required this.totalCreditPaise,
    required this.recordedAtIso,
    this.items = const [],
  });

  /// Parses JSON into [PurchaseReturnModel].
  factory PurchaseReturnModel.fromJson(Map<String, dynamic> j) =>
      PurchaseReturnModel(
        id: (j['id'] ?? '').toString(),
        clinicId: (j['clinicId'] ?? '').toString(),
        supplierId: (j['supplierId'] ?? '').toString(),
        supplierName: (j['supplierName'] ?? '').toString(),
        purchaseEntryId: j['purchaseEntryId'] as String?,
        returnNumber: (j['returnNumber'] ?? '').toString(),
        returnDate: (j['returnDate'] ?? '').toString(),
        reason: (j['reason'] ?? '').toString(),
        totalCreditPaise: (j['totalCreditPaise'] as num?)?.toInt() ?? 0,
        recordedAtIso: (j['recordedAt'] ?? '').toString(),
        items: (j['items'] as List<dynamic>? ?? const [])
            .map(
              (e) => PurchaseReturnLineResultModel.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList(),
      );

  final String id;
  final String clinicId;
  final String supplierId;
  final String supplierName;
  final String? purchaseEntryId;
  final String returnNumber;
  final String returnDate;
  final String reason;
  final int totalCreditPaise;
  final String recordedAtIso;
  final List<PurchaseReturnLineResultModel> items;
}
