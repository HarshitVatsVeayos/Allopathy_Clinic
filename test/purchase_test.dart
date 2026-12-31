// File: test/purchase_test.dart
// Purpose: Widget & unit tests for Pharmacy Suppliers, Purchase Entries (batch create/add), Purchase Returns & RBAC.

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_widgets.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/consultation/data/medicine_master.dart';
import 'package:allopathy_veayos/features/pharmacy/data/pharmacy_repository.dart';
import 'package:allopathy_veayos/features/pharmacy/data/purchase_repository.dart';
import 'package:allopathy_veayos/features/pharmacy/domain/pharmacy_models.dart';
import 'package:allopathy_veayos/features/pharmacy/domain/purchase_models.dart';
import 'package:allopathy_veayos/features/pharmacy/presentation/pharmacy_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this._session);
  final AuthSession _session;

  @override
  Future<AuthSession?> getCurrentSession() async => _session;
  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async => _session;
  @override
  Future<void> signOut() async {}
}

class _FakePharmacyRepo implements PharmacyRepository {
  final List<StockBatchModel> batches = [];

  @override
  Future<List<StockBatchModel>> listStockBatches({String? medicineId}) async =>
      [...batches];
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
  }) => throw UnimplementedError();
  @override
  Future<StockBatchModel> adjustStockBatch({
    required String stockBatchId,
    required int delta,
    required String reason,
  }) => throw UnimplementedError();
  @override
  Future<MedicineMasterItem> createClinicMedicine({
    required String genericName,
    required String brandName,
    required String drugClass,
    required String form,
    required String strength,
    required String unit,
  }) => throw UnimplementedError();
  @override
  Future<List<MedicineMasterItem>> listClinicMedicines() async =>
      kLabelledTestMedicines;
  @override
  Future<List<DispenseQueueRxModel>> listDispenseQueue() async => const [];
  @override
  Future<DispenseRecordModel> dispensePrescription({
    required String prescriptionId,
    required List<DispenseLineRequestModel> items,
  }) => throw UnimplementedError();
  @override
  Future<List<DispenseRecordModel>> listDispenses({
    String? prescriptionId,
  }) async => const [];
}

class _FakePurchaseRepo implements PurchaseRepository {
  _FakePurchaseRepo(this._pharmacy);
  final _FakePharmacyRepo _pharmacy;

  final List<SupplierModel> suppliers = [];
  final List<PurchaseEntryModel> purchases = [];
  final List<PurchaseReturnModel> returns = [];

  @override
  Future<List<SupplierModel>> listSuppliers() async => [...suppliers];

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
    final s = SupplierModel(
      id: supplierId ?? 'sup-${suppliers.length + 1}',
      clinicId: 'clinic-a',
      name: name,
      gstin: gstin,
      drugLicenseNo: drugLicenseNo,
      phone: phone,
      isActive: isActive,
    );
    suppliers.removeWhere((e) => e.id == s.id);
    suppliers.add(s);
    return s;
  }

  @override
  Future<List<PurchaseEntryModel>> listPurchases({String? supplierId}) async =>
      [...purchases];

  @override
  Future<PurchaseEntryModel> recordPurchaseEntry({
    required String supplierId,
    required String invoiceNumber,
    required String invoiceDate,
    String? notes,
    required List<PurchaseLineInputModel> items,
  }) async {
    final sup = suppliers.firstWhere((s) => s.id == supplierId);
    final resLines = <PurchaseLineResultModel>[];
    var sub = 0;
    var gst = 0;
    for (final it in items) {
      final idx = _pharmacy.batches.indexWhere(
        (b) => b.medicineId == it.medicineId && b.batchNumber == it.batchNumber,
      );
      String batchId;
      String action;
      if (idx >= 0) {
        final old = _pharmacy.batches[idx];
        batchId = old.id;
        action = 'Added';
        _pharmacy.batches[idx] = StockBatchModel(
          id: old.id,
          clinicId: old.clinicId,
          medicineId: old.medicineId,
          batchNumber: old.batchNumber,
          expiryDate: old.expiryDate,
          quantityOnHand:
              old.quantityOnHand + it.quantityPurchased + it.freeQuantity,
          lowStockThreshold: it.lowStockThreshold,
          mrpPaise: it.mrpPaise,
          purchasePricePaise: it.purchasePricePaise,
          supplierId: supplierId,
          supplierName: sup.name,
        );
      } else {
        batchId = 'sb-${_pharmacy.batches.length + 1}';
        action = 'Created';
        _pharmacy.batches.add(
          StockBatchModel(
            id: batchId,
            clinicId: 'clinic-a',
            medicineId: it.medicineId,
            batchNumber: it.batchNumber,
            expiryDate: it.expiryDate,
            quantityOnHand: it.quantityPurchased + it.freeQuantity,
            lowStockThreshold: it.lowStockThreshold,
            mrpPaise: it.mrpPaise,
            purchasePricePaise: it.purchasePricePaise,
            supplierId: supplierId,
            supplierName: sup.name,
          ),
        );
      }
      final lineSub = it.quantityPurchased * it.purchasePricePaise;
      final lineGst = ((lineSub * it.gstPct) / 100).round();
      sub += lineSub;
      gst += lineGst;
      resLines.add(
        PurchaseLineResultModel(
          medicineId: it.medicineId,
          medicineName: it.medicineName,
          batchNumber: it.batchNumber,
          expiryDate: it.expiryDate,
          quantityPurchased: it.quantityPurchased,
          freeQuantity: it.freeQuantity,
          purchasePricePaise: it.purchasePricePaise,
          mrpPaise: it.mrpPaise,
          gstPct: it.gstPct,
          lineTotalPaise: lineSub + lineGst,
          stockBatchId: batchId,
          batchAction: action,
        ),
      );
    }
    final entry = PurchaseEntryModel(
      id: 'pe-${purchases.length + 1}',
      clinicId: 'clinic-a',
      supplierId: supplierId,
      supplierName: sup.name,
      invoiceNumber: invoiceNumber,
      invoiceDate: invoiceDate,
      subtotalPaise: sub,
      gstPaise: gst,
      totalPaise: sub + gst,
      recordedAtIso: '2026-12-30T10:00:00Z',
      items: resLines,
    );
    purchases.add(entry);
    return entry;
  }

  @override
  Future<List<PurchaseReturnModel>> listPurchaseReturns({
    String? supplierId,
  }) async => [...returns];

  @override
  Future<PurchaseReturnModel> recordPurchaseReturn({
    required String supplierId,
    String? purchaseEntryId,
    required String returnDate,
    required String reason,
    required List<PurchaseReturnLineInputModel> items,
  }) async {
    final sup = suppliers.firstWhere((s) => s.id == supplierId);
    final resLines = <PurchaseReturnLineResultModel>[];
    var totalCredit = 0;
    for (final it in items) {
      final idx = _pharmacy.batches.indexWhere((b) => b.id == it.stockBatchId);
      final old = _pharmacy.batches[idx];
      _pharmacy.batches[idx] = StockBatchModel(
        id: old.id,
        clinicId: old.clinicId,
        medicineId: old.medicineId,
        batchNumber: old.batchNumber,
        expiryDate: old.expiryDate,
        quantityOnHand: old.quantityOnHand - it.quantityReturned,
        lowStockThreshold: old.lowStockThreshold,
        mrpPaise: old.mrpPaise,
        purchasePricePaise: old.purchasePricePaise,
        supplierId: old.supplierId,
        supplierName: old.supplierName,
      );
      final unitCost = it.unitCostPaise ?? old.purchasePricePaise;
      final sub = it.quantityReturned * unitCost;
      final credit = sub + ((sub * it.gstPct) / 100).round();
      totalCredit += credit;
      resLines.add(
        PurchaseReturnLineResultModel(
          stockBatchId: old.id,
          medicineId: old.medicineId,
          batchNumber: old.batchNumber,
          quantityReturned: it.quantityReturned,
          unitCostPaise: unitCost,
          gstPct: it.gstPct,
          lineTotalPaise: credit,
        ),
      );
    }
    final ret = PurchaseReturnModel(
      id: 'pr-${returns.length + 1}',
      clinicId: 'clinic-a',
      supplierId: supplierId,
      supplierName: sup.name,
      purchaseEntryId: purchaseEntryId,
      returnNumber: 'PRET-001',
      returnDate: returnDate,
      reason: reason,
      totalCreditPaise: totalCredit,
      recordedAtIso: '2026-12-30T11:00:00Z',
      items: resLines,
    );
    returns.add(ret);
    return ret;
  }
}

Finder _fieldInput(String label) => find.descendant(
  of: find.widgetWithText(VeayosField, label),
  matching: find.byType(TextFormField),
);

ConnectivityController _onlineConn() {
  final c = ConnectivityController();
  c.setStateValue(VeayosConnectionState.online);
  return c;
}

void main() {
  testWidgets(
    'Pharmacist adds supplier, posts purchase (creating batch), posts second purchase (adding to batch), and records purchase return',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final pharmRepo = _FakePharmacyRepo();
      final purRepo = _FakePurchaseRepo(pharmRepo);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(
                const AuthSession(
                  userId: 'pharm-1',
                  email: 'pharmacist@clinic-a.veayos.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.pharmacist,
                ),
              ),
            ),
            connectivityProvider.overrideWith((_) => _onlineConn()),
            pharmacyRepositoryProvider.overrideWithValue(pharmRepo),
            purchaseRepositoryProvider.overrideWithValue(purRepo),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: PharmacyScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Suppliers & Purchases'));
      await tester.pumpAndSettle();

      // 1. Add Supplier
      await tester.tap(find.text('Add Supplier'));
      await tester.pumpAndSettle();
      await tester.enterText(
        _fieldInput('Supplier Name'),
        'Veayos Distributors TEST',
      );
      await tester.enterText(
        _fieldInput('GSTIN (Optional 15-char)'),
        '27AABCV1234F1Z5',
      );
      await tester.tap(find.text('Save Supplier'));
      await tester.pumpAndSettle();
      expect(purRepo.suppliers.length, 1);
      expect(find.text('Veayos Distributors TEST'), findsOneWidget);

      // 2. First Purchase Entry creates batch (10 qty + 0 free)
      await tester.tap(find.text('Record Purchase'));
      await tester.pumpAndSettle();
      await tester.enterText(_fieldInput('Invoice Number'), 'INV-TEST-1');
      await tester.enterText(_fieldInput('Batch No.'), 'BATCH-P1');
      await tester.tap(find.text('Post Purchase'));
      await tester.pumpAndSettle();
      expect(purRepo.purchases.length, 1);
      expect(pharmRepo.batches.single.quantityOnHand, 10);
      expect(find.textContaining('(Created)'), findsOneWidget);

      // 3. Second Purchase Entry for same batch ADDS 5 units -> 15 on hand
      await tester.tap(find.text('Record Purchase'));
      await tester.pumpAndSettle();
      await tester.enterText(_fieldInput('Invoice Number'), 'INV-TEST-2');
      await tester.enterText(_fieldInput('Batch No.'), 'BATCH-P1');
      await tester.enterText(_fieldInput('Qty'), '5');
      await tester.tap(find.text('Post Purchase'));
      await tester.pumpAndSettle();
      expect(pharmRepo.batches.length, 1);
      expect(pharmRepo.batches.single.quantityOnHand, 15);
      expect(find.textContaining('(Added)'), findsOneWidget);

      // 4. Purchase Return reduces stock 15 -> 11
      await tester.tap(find.text('Record Return'));
      await tester.pumpAndSettle();
      await tester.enterText(_fieldInput('Return Qty'), '4');
      await tester.enterText(_fieldInput('Return Reason'), 'Damaged strip');
      await tester.tap(find.text('Confirm Return'));
      await tester.pumpAndSettle();
      expect(purRepo.returns.length, 1);
      expect(pharmRepo.batches.single.quantityOnHand, 11);
      expect(find.text('PRET-001'), findsOneWidget);
    },
  );

  testWidgets(
    'Doctor sees read-only Suppliers & Purchases view; Receptionist is blocked',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final pharmRepo = _FakePharmacyRepo();
      final purRepo = _FakePurchaseRepo(pharmRepo);
      await purRepo.saveSupplier(name: 'ReadOnly Meds TEST');

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('doc-pur'),
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(
                const AuthSession(
                  userId: 'doc-1',
                  email: 'doctor@clinic-a.veayos.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            connectivityProvider.overrideWith((_) => _onlineConn()),
            pharmacyRepositoryProvider.overrideWithValue(pharmRepo),
            purchaseRepositoryProvider.overrideWithValue(purRepo),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: PharmacyScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Suppliers & Purchases'));
      await tester.pumpAndSettle();
      expect(find.text('ReadOnly Meds TEST'), findsOneWidget);
      expect(find.text('Add Supplier'), findsNothing);
      expect(find.text('Record Purchase'), findsNothing);
      expect(find.text('Record Return'), findsNothing);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('rec-pur'),
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(
                const AuthSession(
                  userId: 'rec-1',
                  email: 'receptionist@clinic-a.veayos.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.receptionist,
                ),
              ),
            ),
            connectivityProvider.overrideWith((_) => _onlineConn()),
            pharmacyRepositoryProvider.overrideWithValue(pharmRepo),
            purchaseRepositoryProvider.overrideWithValue(purRepo),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: PharmacyScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pharmacy access restricted'), findsOneWidget);
    },
  );
}
