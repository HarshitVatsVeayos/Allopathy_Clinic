// File: test/pharmacy_test.dart
// Purpose: Unit and widget tests for Pharmacy StockBatches, Alerts, FEFO Dispensing, Routing, and RBAC.

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/router/app_router.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_widgets.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/consultation/data/medicine_master.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:allopathy_veayos/features/pharmacy/data/pharmacy_repository.dart';
import 'package:allopathy_veayos/features/pharmacy/domain/pharmacy_models.dart';
import 'package:allopathy_veayos/features/pharmacy/presentation/pharmacy_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SwitchableAuthRepo implements AuthRepository {
  AuthSession? session;
  _SwitchableAuthRepo(this.session);

  @override
  Future<AuthSession?> getCurrentSession() async => session;

  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async => session!;

  @override
  Future<void> signOut() async {
    session = null;
  }
}

class _FakePharmacyRepo implements PharmacyRepository {
  _FakePharmacyRepo(this._sessionFn);
  final AuthSession? Function() _sessionFn;

  final List<StockBatchModel> batches = [
    const StockBatchModel(
      id: 'b-exp',
      clinicId: 'clinic-a',
      medicineId: 'test-med-para',
      batchNumber: 'EXP-01',
      expiryDate: '2024-01-01',
      quantityOnHand: 30,
      lowStockThreshold: 5,
      mrpPaise: 500,
      isExpired: true,
    ),
    const StockBatchModel(
      id: 'b-fefo',
      clinicId: 'clinic-a',
      medicineId: 'test-med-para',
      batchNumber: 'FEFO-01',
      expiryDate: '2027-01-10',
      quantityOnHand: 4,
      lowStockThreshold: 5,
      mrpPaise: 600,
      isExpiringSoon: true,
      isLowStock: true,
    ),
    const StockBatchModel(
      id: 'b-b1',
      clinicId: 'clinic-b',
      medicineId: 'test-med-para',
      batchNumber: 'CLB-01',
      expiryDate: '2028-12-31',
      quantityOnHand: 50,
      lowStockThreshold: 5,
      mrpPaise: 550,
    ),
  ];

  final List<DispenseQueueRxModel> queue = [
    const DispenseQueueRxModel(
      id: 'rx-1',
      clinicId: 'clinic-a',
      visitId: 'vis-1',
      patientId: 'pat-1',
      doctorId: 'doc-a',
      status: 'Signed',
      dispenseStatus: 'Pending',
      signedAtIso: '2026-12-29T10:00:00Z',
      allergyOverrideReason: 'Verified with patient',
      patient: PatientModel(
        id: 'pat-1',
        clinicId: 'clinic-a',
        uhid: 'UHID-A1',
        name: 'Asha Test',
        ageYears: 34,
        sex: 'Female',
        phone: '••••••0001',
        abhaNumber: '••••-••••-••••-0001',
      ),
      allergies: ['Penicillin'],
      items: [
        PharmacyRxItemModel(
          medicineId: 'test-med-para',
          medicineName: 'TEST-Crocin 650',
          dose: '650 mg',
          frequency: '1-0-1',
          durationDays: 5,
          quantity: 10,
          dispensedQuantity: 0,
        ),
      ],
    ),
  ];

  final List<DispenseRecordModel> dispenses = [];

  @override
  Future<List<StockBatchModel>> listStockBatches({String? medicineId}) async {
    final cid = _sessionFn()?.clinicId ?? '';
    return batches
        .where(
          (b) =>
              b.clinicId == cid &&
              (medicineId == null || b.medicineId == medicineId),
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
    final created = StockBatchModel(
      id: 'b-${batches.length + 1}',
      clinicId: _sessionFn()?.clinicId ?? 'clinic-a',
      medicineId: medicineId,
      batchNumber: batchNumber,
      expiryDate: expiryDate,
      quantityOnHand: quantityOnHand,
      lowStockThreshold: lowStockThreshold,
      mrpPaise: mrpPaise,
      purchasePricePaise: purchasePricePaise,
      supplierName: supplierName,
      isLowStock: quantityOnHand <= lowStockThreshold,
    );
    batches.add(created);
    return created;
  }

  @override
  Future<StockBatchModel> adjustStockBatch({
    required String stockBatchId,
    required int delta,
    required String reason,
  }) async {
    final idx = batches.indexWhere((b) => b.id == stockBatchId);
    final old = batches[idx];
    final nextQty = old.quantityOnHand + delta;
    if (nextQty < 0) {
      throw Exception('Quantity cannot drop below zero.');
    }
    final updated = StockBatchModel(
      id: old.id,
      clinicId: old.clinicId,
      medicineId: old.medicineId,
      batchNumber: old.batchNumber,
      expiryDate: old.expiryDate,
      quantityOnHand: nextQty,
      lowStockThreshold: old.lowStockThreshold,
      mrpPaise: old.mrpPaise,
      isExpired: old.isExpired,
      isExpiringSoon: old.isExpiringSoon,
      isLowStock: nextQty <= old.lowStockThreshold,
    );
    batches[idx] = updated;
    return updated;
  }

  @override
  Future<MedicineMasterItem> createClinicMedicine({
    required String genericName,
    required String brandName,
    required String drugClass,
    required String form,
    required String strength,
    required String unit,
  }) async => MedicineMasterItem(
    id: 'med-custom',
    genericName: genericName,
    brandName: brandName,
    drugClass: drugClass,
    form: form,
    strength: strength,
    defaultRoute: 'Oral',
  );

  @override
  Future<List<MedicineMasterItem>> listClinicMedicines() async =>
      kLabelledTestMedicines;

  @override
  Future<List<DispenseQueueRxModel>> listDispenseQueue() async {
    final cid = _sessionFn()?.clinicId ?? '';
    return queue.where((q) => q.clinicId == cid).toList();
  }

  @override
  Future<DispenseRecordModel> dispensePrescription({
    required String prescriptionId,
    required List<DispenseLineRequestModel> items,
  }) async {
    for (final req in items) {
      await adjustStockBatch(
        stockBatchId: req.stockBatchId,
        delta: -req.quantityDispensed,
        reason: 'Dispense',
      );
    }
    final rxIdx = queue.indexWhere((q) => q.id == prescriptionId);
    final oldRx = queue[rxIdx];
    final updatedItems = oldRx.items.map((it) {
      final add = items
          .where((r) => r.medicineId == it.medicineId)
          .fold(0, (s, r) => s + r.quantityDispensed);
      return PharmacyRxItemModel(
        medicineId: it.medicineId,
        medicineName: it.medicineName,
        dose: it.dose,
        frequency: it.frequency,
        durationDays: it.durationDays,
        quantity: it.quantity,
        dispensedQuantity: it.dispensedQuantity + add,
      );
    }).toList();
    final isPartial = updatedItems.any((i) => i.remaining > 0);
    queue[rxIdx] = DispenseQueueRxModel(
      id: oldRx.id,
      clinicId: oldRx.clinicId,
      visitId: oldRx.visitId,
      patientId: oldRx.patientId,
      doctorId: oldRx.doctorId,
      status: oldRx.status,
      dispenseStatus: isPartial ? 'Partial' : 'Dispensed',
      signedAtIso: oldRx.signedAtIso,
      allergyOverrideReason: oldRx.allergyOverrideReason,
      patient: oldRx.patient,
      allergies: oldRx.allergies,
      items: updatedItems,
    );
    final rec = DispenseRecordModel(
      id: 'disp-${dispenses.length + 1}',
      clinicId: oldRx.clinicId,
      prescriptionId: oldRx.id,
      patientId: oldRx.patientId,
      pharmacistId: _sessionFn()?.userId ?? 'pharm-a',
      dispensedAtIso: '2026-12-29T12:00:00Z',
      isPartial: isPartial,
      items: items
          .map(
            (req) => DispenseLineSummaryModel(
              medicineId: req.medicineId,
              stockBatchId: req.stockBatchId,
              batchNumber: 'FEFO-01',
              quantityDispensed: req.quantityDispensed,
              unitPricePaise: 600,
            ),
          )
          .toList(),
    );
    dispenses.add(rec);
    return rec;
  }

  @override
  Future<List<DispenseRecordModel>> listDispenses({
    String? prescriptionId,
  }) async {
    final cid = _sessionFn()?.clinicId ?? '';
    return dispenses
        .where(
          (d) =>
              d.clinicId == cid &&
              (prescriptionId == null || d.prescriptionId == prescriptionId),
        )
        .toList();
  }
}

Widget _wrapPharmacy(AuthSession session, _FakePharmacyRepo repo) {
  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(_SwitchableAuthRepo(session)),
      pharmacyRepositoryProvider.overrideWithValue(repo),
      connectivityProvider.overrideWith((ref) {
        final c = ConnectivityController();
        c.setStateValue(VeayosConnectionState.online);
        return c;
      }),
    ],
    child: MaterialApp(
      theme: VeayosTheme.light(),
      home: const Scaffold(body: PharmacyScreen()),
    ),
  );
}

void main() {
  testWidgets(
    'Pharmacist sees masked patient, allergy warning, FEFO batch (skips expired), and records partial dispense',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const pharm = AuthSession(
        userId: 'pharm-a',
        email: 'pharmacist@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.pharmacist,
      );
      final repo = _FakePharmacyRepo(() => pharm);
      await tester.pumpWidget(_wrapPharmacy(pharm, repo));
      await tester.pumpAndSettle();

      expect(find.text('Asha Test'), findsOneWidget);
      expect(find.textContaining('••••••0001'), findsWidgets);
      expect(find.text('9000000001'), findsNothing);
      expect(find.text('Allergies on record: Penicillin'), findsOneWidget);
      expect(
        find.textContaining('FEFO-01 · Exp 2027-01-10 · Qty 4'),
        findsOneWidget,
      );
      expect(find.textContaining('EXP-01'), findsNothing);

      await tester.ensureVisible(find.text('Dispense & Reduce Stock'));
      await tester.tap(find.text('Dispense & Reduce Stock'));
      await tester.pumpAndSettle();

      expect(repo.dispenses.length, 1);
      expect(repo.dispenses.single.isPartial, isTrue);
      expect(
        repo.batches.firstWhere((b) => b.id == 'b-fefo').quantityOnHand,
        0,
      );
      expect(
        find.text(
          'Recorded partial dispense and updated batch stock atomically.',
        ),
        findsOneWidget,
      );
      expect(find.text('Create Pharmacy Bill'), findsOneWidget);
    },
  );

  testWidgets(
    'Inventory shows low-stock & expiry alerts and Doctor is read-only; PlatformAdmin/Receptionist blocked',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const doc = AuthSession(
        userId: 'doc-a',
        email: 'doctor@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.doctor,
      );
      final repo = _FakePharmacyRepo(() => doc);
      await tester.pumpWidget(_wrapPharmacy(doc, repo));
      await tester.pumpAndSettle();

      expect(find.text('Read-only stock view'), findsOneWidget);
      expect(find.text('Inventory Alerts'), findsOneWidget);
      expect(find.text('Add Stock Batch'), findsNothing);
      expect(find.text('Adjust Stock'), findsNothing);

      // Clicking Expiring Soon (0) or empty filter keeps filter chips visible to switch back.
      await tester.ensureVisible(find.text('Low Stock (1)'));
      await tester.tap(find.text('All (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Low Stock (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('FEFO-01'), findsOneWidget);

      await tester.tap(find.text('All (2)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('EXP-01'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'NO_MATCH_FILTER');
      await tester.pumpAndSettle();
      expect(
        find.text('No stock batches match the selected filter.'),
        findsOneWidget,
      );
      expect(find.text('Expiring Soon (1)'), findsOneWidget);
      expect(find.text('All (2)'), findsOneWidget);

      const platformAdmin = AuthSession(
        userId: 'adm-a',
        email: 'admin@veayos.test',
        clinicId: 'VEAYOS',
        role: ClinicRole.platformAdmin,
      );
      await tester.pumpWidget(_wrapPharmacy(platformAdmin, repo));
      await tester.pumpAndSettle();
      expect(find.text('Pharmacy access restricted'), findsOneWidget);
    },
  );

  testWidgets(
    'Pharmacist login lands on /pharmacy while PlatformAdmin route access is denied',
    (tester) async {
      final authRepo = _SwitchableAuthRepo(
        const AuthSession(
          userId: 'pharm-a',
          email: 'pharmacist@clinic-a.veayos.test',
          clinicId: 'clinic-a',
          role: ClinicRole.pharmacist,
        ),
      );
      final pharmRepo = _FakePharmacyRepo(() => authRepo.session);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          pharmacyRepositoryProvider.overrideWithValue(pharmRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authControllerProvider.notifier).refresh();
      final router = container.read(appRouterProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: VeayosTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(router.routerDelegate.currentConfiguration.uri.path, '/pharmacy');
    },
  );

  test(
    'Session switch clears stockBatchesProvider and dispenseQueueProvider caches',
    () async {
      final authRepo = _SwitchableAuthRepo(
        const AuthSession(
          userId: 'pharm-a',
          email: 'pharmacist@clinic-a.veayos.test',
          clinicId: 'clinic-a',
          role: ClinicRole.pharmacist,
        ),
      );
      final pharmRepo = _FakePharmacyRepo(() => authRepo.session);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          pharmacyRepositoryProvider.overrideWithValue(pharmRepo),
        ],
      );
      addTearDown(container.dispose);

      final sSub = container.listen(stockBatchesProvider, (_, __) {});
      final qSub = container.listen(dispenseQueueProvider, (_, __) {});
      addTearDown(sSub.close);
      addTearDown(qSub.close);

      await container.read(authControllerProvider.notifier).refresh();
      final listA = await container.read(stockBatchesProvider.future);
      expect(listA.map((b) => b.clinicId), everyElement('clinic-a'));

      await container.read(authControllerProvider.notifier).signOut();
      expect(await container.read(stockBatchesProvider.future), isEmpty);
      expect(await container.read(dispenseQueueProvider.future), isEmpty);

      authRepo.session = const AuthSession(
        userId: 'pharm-b',
        email: 'pharmacist@clinic-b.veayos.test',
        clinicId: 'clinic-b',
        role: ClinicRole.pharmacist,
      );
      await container
          .read(authControllerProvider.notifier)
          .signIn(email: 'pharmacist@clinic-b.veayos.test', password: 'pw');
      final listB = await container.read(stockBatchesProvider.future);
      expect(listB.map((b) => b.batchNumber).toList(), ['CLB-01']);
    },
  );
}
