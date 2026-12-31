// File: test/lab_test.dart
// Purpose: Unit and widget tests for Lab ordering, private PDF/JPEG/PNG uploads, reference flagging, trends, and RBAC.

import 'dart:typed_data';

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_trend_chart.dart';
import 'package:allopathy_veayos/core/widgets/veayos_widgets.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/lab/data/lab_repository.dart';
import 'package:allopathy_veayos/features/lab/domain/lab_models.dart';
import 'package:allopathy_veayos/features/lab/domain/lab_partner_models.dart';
import 'package:allopathy_veayos/features/lab/presentation/consultation_lab_panel.dart';
import 'package:allopathy_veayos/features/lab/presentation/lab_order_and_upload_panel.dart';
import 'package:allopathy_veayos/features/lab/presentation/lab_result_entry_card.dart';
import 'package:allopathy_veayos/features/lab/presentation/lab_results_and_trends_panel.dart';
import 'package:allopathy_veayos/features/lab/presentation/lab_screen.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// 1x1 transparent PNG bytes for in-memory image viewer widget testing.
final Uint8List _kSamplePngBytes = Uint8List.fromList(const [
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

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

class _FakePatientsRepo implements PatientRepository {
  @override
  Future<List<PatientModel>> listPatients() async => const [
    PatientModel(
      id: 'pat-1',
      clinicId: 'clinic-a',
      uhid: 'UHID-1',
      name: 'Asha Test',
      ageYears: 34,
      sex: 'Female',
      phone: '9000000001',
    ),
  ];

  @override
  Future<PatientClinicalHistory> getClinicalHistory(String patientId) async =>
      const PatientClinicalHistory();
  @override
  Future<PatientModel> createPatient({
    required String uhid,
    required String name,
    required int ageYears,
    required String sex,
    required String phone,
    String? address,
    String? emergencyContact,
    String? abhaNumber,
    bool consentAccepted = true,
  }) => throw UnimplementedError();
  @override
  Future<void> addAllergy({
    required String patientId,
    required String allergen,
    required String type,
    String severity = 'Moderate',
  }) => throw UnimplementedError();
  @override
  Future<void> addChronicCondition({
    required String patientId,
    required String conditionName,
    required String status,
  }) => throw UnimplementedError();
  @override
  Future<void> addFamilyHistory({
    required String patientId,
    required String relation,
    required String condition,
  }) => throw UnimplementedError();
  @override
  Future<void> addCurrentMedicine({
    required String patientId,
    required String medicineName,
    required String dose,
    required String frequency,
  }) => throw UnimplementedError();
  @override
  Future<PatientModel> updatePatient({
    required String patientId,
    String? uhid,
    String? name,
    int? ageYears,
    String? sex,
    String? phone,
    String? address,
    String? emergencyContact,
    String? abhaNumber,
  }) => throw UnimplementedError();
  @override
  Future<void> addPastHistory({
    required String patientId,
    required String category,
    required String description,
    String? yearOrDate,
    String? notes,
  }) async {}
}

class _FakeLabRepo implements LabRepository {
  _FakeLabRepo(this._sessionFn);
  final AuthSession? Function() _sessionFn;

  final List<LabOrderModel> orders = [
    const LabOrderModel(
      id: 'ord-1',
      clinicId: 'clinic-a',
      patientId: 'pat-1',
      visitId: 'vis-1',
      orderedById: 'doc-a',
      testName: 'Haemoglobin',
      notes: 'Clinical note hidden from reception',
      status: LabOrderStatus.ordered,
    ),
    const LabOrderModel(
      id: 'ord-b1',
      clinicId: 'clinic-b',
      patientId: 'pat-b',
      visitId: 'vis-b',
      orderedById: 'doc-b',
      testName: 'Clinic B TSH',
      status: LabOrderStatus.ordered,
    ),
  ];

  final List<LabResultModel> results = [
    const LabResultModel(
      id: 'res-1',
      clinicId: 'clinic-a',
      labOrderId: 'ord-0',
      patientId: 'pat-1',
      testName: 'Haemoglobin',
      valueText: '10.2',
      valueNumeric: 10.2,
      unit: 'g/dL',
      referenceRange: '12.0 - 15.5 g/dL',
      referenceLow: 12.0,
      referenceHigh: 15.5,
      abnormalFlag: LabAbnormalFlag.low,
      reportS3Key: 'lab-reports/clinic-a/pat-1/ord-0/hb.png',
      resultDateIso: '2026-12-28T10:00:00Z',
    ),
  ];

  int uploadCalls = 0;

  @override
  Future<List<LabOrderModel>> listOrders({String? patientId}) async {
    final cid = _sessionFn()?.clinicId ?? '';
    return orders
        .where(
          (o) =>
              o.clinicId == cid &&
              (patientId == null || o.patientId == patientId),
        )
        .toList();
  }

  @override
  Future<LabOrderModel> createOrder({
    required String patientId,
    String? visitId,
    required String testName,
    String category = 'Pathology',
    String priority = 'Routine',
    String? notes,
  }) async {
    final order = LabOrderModel(
      id: 'ord-${orders.length + 1}',
      clinicId: _sessionFn()?.clinicId ?? 'clinic-a',
      patientId: patientId,
      visitId: visitId ?? 'standalone',
      orderedById: _sessionFn()?.userId ?? 'doc-a',
      testName: testName,
      category: category,
      priority: priority,
      notes: notes,
    );
    orders.add(order);
    return order;
  }

  @override
  Future<LabOrderModel> updateOrderStatus({
    required String labOrderId,
    required LabOrderStatus status,
  }) async {
    final idx = orders.indexWhere((o) => o.id == labOrderId);
    final old = orders[idx];
    final updated = LabOrderModel(
      id: old.id,
      clinicId: old.clinicId,
      patientId: old.patientId,
      visitId: old.visitId,
      orderedById: old.orderedById,
      testName: old.testName,
      status: status,
    );
    orders[idx] = updated;
    return updated;
  }

  @override
  Future<LabUploadTicket> getReportUploadUrl({
    required String labOrderId,
    required String fileName,
    required String contentType,
    required int byteSize,
  }) async {
    return LabUploadTicket(
      uploadUrl: 'https://private.invalid/upload',
      s3Key: 'lab-reports/clinic-a/pat-1/$labOrderId/$fileName',
      contentType: contentType,
      expiresInSeconds: 300,
    );
  }

  @override
  Future<void> uploadBytesToPresignedUrl({
    required String uploadUrl,
    required String contentType,
    required Uint8List bytes,
  }) async {
    uploadCalls += 1;
  }

  @override
  Future<LabResultModel> recordResult({
    required String labOrderId,
    required String valueText,
    double? valueNumeric,
    String? unit,
    String? referenceRange,
    double? referenceLow,
    double? referenceHigh,
    bool markCritical = false,
    String? reportS3Key,
    String? resultDateIso,
  }) async {
    final ord = orders.firstWhere((o) => o.id == labOrderId);
    final flag = computePreviewLabFlag(
      valueNumeric: valueNumeric,
      referenceLow: referenceLow,
      referenceHigh: referenceHigh,
      markCritical: markCritical,
    );
    final saved = LabResultModel(
      id: 'res-${results.length + 1}',
      clinicId: ord.clinicId,
      labOrderId: ord.id,
      patientId: ord.patientId,
      testName: ord.testName,
      valueText: valueText,
      valueNumeric: valueNumeric,
      unit: unit,
      referenceRange: referenceRange,
      referenceLow: referenceLow,
      referenceHigh: referenceHigh,
      abnormalFlag: flag,
      reportS3Key: reportS3Key,
      resultDateIso: '2026-12-29T12:00:00Z',
    );
    results.add(saved);
    return saved;
  }

  @override
  Future<List<LabResultModel>> listResults({String? patientId}) async {
    final cid = _sessionFn()?.clinicId ?? '';
    return results
        .where(
          (r) =>
              r.clinicId == cid &&
              (patientId == null || r.patientId == patientId),
        )
        .toList();
  }

  @override
  Future<String> getReportViewUrl(String labResultId) async =>
      'https://private.invalid/$labResultId';

  @override
  Future<Uint8List> downloadReportBytes(String viewUrl) async =>
      _kSamplePngBytes;

  @override
  Future<LabImportBatchSummary> importPartnerResults({
    required LabPartnerImportFormat format,
    required String rawPayload,
    String? partnerCode,
  }) async => const LabImportBatchSummary(
    batchId: 'fake-batch',
    partnerCode: 'TEST_PARTNER',
    importFormat: 'TEST_CSV_V1',
    totalRows: 0,
    matchedCount: 0,
    heldCount: 0,
    imports: [],
  );

  @override
  Future<List<LabImportRowModel>> listLabImports({String? matchStatus}) async =>
      const [];

  @override
  Future<LabImportRowModel> resolveLabImport({
    required String importId,
    required String labOrderId,
  }) => throw UnimplementedError();

  @override
  Future<LabImportRowModel> rejectLabImport({
    required String importId,
    String? reason,
  }) => throw UnimplementedError();
}

Widget _wrapScreen({
  required AuthSession session,
  required _FakeLabRepo labRepo,
  required Widget child,
  SelectedLabFile? pickedFile,
}) {
  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(_SwitchableAuthRepo(session)),
      patientRepositoryProvider.overrideWithValue(_FakePatientsRepo()),
      labRepositoryProvider.overrideWithValue(labRepo),
      labFilePickerProvider.overrideWithValue(() async => pickedFile),
      connectivityProvider.overrideWith((ref) {
        final c = ConnectivityController();
        c.setStateValue(VeayosConnectionState.online);
        return c;
      }),
    ],
    child: MaterialApp(
      theme: VeayosTheme.light(),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  test(
    'File MIME validator and reference-range flag logic never invent ranges',
    () {
      expect(allowedLabMimeForFileName('cbc.pdf'), 'application/pdf');
      expect(allowedLabMimeForFileName('xray.JPG'), 'image/jpeg');
      expect(allowedLabMimeForFileName('scan.png'), 'image/png');
      expect(allowedLabMimeForFileName('payload.html'), isNull);
      expect(allowedLabMimeForFileName('notes.txt'), isNull);

      // Without entered bounds, flag stays NotSpecified.
      expect(
        computePreviewLabFlag(valueNumeric: 11.4),
        LabAbnormalFlag.notSpecified,
      );
      expect(
        computePreviewLabFlag(
          valueNumeric: 11.4,
          referenceLow: 12.0,
          referenceHigh: 15.5,
        ),
        LabAbnormalFlag.low,
      );
      expect(
        computePreviewLabFlag(
          valueNumeric: 14.0,
          referenceLow: 12.0,
          referenceHigh: 15.5,
        ),
        LabAbnormalFlag.normal,
      );
      expect(
        computePreviewLabFlag(
          valueNumeric: 16.9,
          referenceLow: 12.0,
          referenceHigh: 15.5,
        ),
        LabAbnormalFlag.high,
      );
      expect(
        computePreviewLabFlag(valueNumeric: 14.0, markCritical: true),
        LabAbnormalFlag.critical,
      );
    },
  );

  testWidgets(
    'Doctor orders lab tests inside Consultation and sees linked results',
    (tester) async {
      const doc = AuthSession(
        userId: 'doc-a',
        email: 'doctor@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.doctor,
      );
      final repo = _FakeLabRepo(() => doc);
      await tester.pumpWidget(
        _wrapScreen(
          session: doc,
          labRepo: repo,
          child: const ConsultationLabPanel(
            patientId: 'pat-1',
            visitId: 'vis-1',
            isOffline: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Haemoglobin · Ordered'), findsOneWidget);
      expect(
        find.textContaining('Haemoglobin: 10.2g/dL (Low)'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField).first, 'HbA1c');
      await tester.tap(find.text('Order Lab Test'));
      await tester.pumpAndSettle();

      expect(repo.orders.any((o) => o.testName == 'HbA1c'), isTrue);
    },
  );

  testWidgets(
    'LabScreen Doctor uploads PNG report, enters value without range -> NotSpecified, views trends & image',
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
      final repo = _FakeLabRepo(() => doc);
      await tester.pumpWidget(
        _wrapScreen(
          session: doc,
          labRepo: repo,
          pickedFile: SelectedLabFile(
            fileName: 'hb-new.png',
            contentType: 'image/png',
            bytes: _kSamplePngBytes,
          ),
          child: const LabScreen(initialPatientId: 'pat-1'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(VeayosTrendChart), findsOneWidget);

      await tester.ensureVisible(find.text('Upload / Enter Result'));
      await tester.tap(find.text('Upload / Enter Result'));
      await tester.pumpAndSettle();

      expect(find.text('Reference ranges are never invented'), findsOneWidget);
      await tester.ensureVisible(find.text('Attach PDF / JPEG / PNG'));
      await tester.tap(find.text('Attach PDF / JPEG / PNG'));
      await tester.pumpAndSettle();
      expect(find.textContaining('hb-new.png'), findsOneWidget);

      final entryFields = find.descendant(
        of: find.byType(LabResultEntryCard),
        matching: find.byType(TextField),
      );
      await tester.enterText(entryFields.at(0), '11.0');
      await tester.enterText(entryFields.at(1), '11.0');
      await tester.enterText(entryFields.at(2), 'g/dL');
      await tester.ensureVisible(find.text('Save Lab Result'));
      await tester.tap(find.text('Save Lab Result'));
      await tester.pumpAndSettle();

      expect(repo.uploadCalls, 1);
      final saved = repo.results.last;
      expect(saved.abnormalFlag, LabAbnormalFlag.notSpecified);
      expect(saved.reportS3Key, contains('hb-new.png'));

      await tester.ensureVisible(find.text('View Report').first);
      await tester.tap(find.text('View Report').first);
      await tester.pumpAndSettle();
      expect(find.byType(LabReportPreviewDialog), findsOneWidget);
    },
  );

  testWidgets(
    'Receptionist sees order status & slip copy only; Pharmacist is restricted',
    (tester) async {
      const recep = AuthSession(
        userId: 'rec-a',
        email: 'receptionist@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.receptionist,
      );
      final repo = _FakeLabRepo(() => recep);
      await tester.pumpWidget(
        _wrapScreen(session: recep, labRepo: repo, child: const LabScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Order status & slip copy only'), findsOneWidget);
      expect(find.text('Print Order Slip Copy'), findsOneWidget);
      expect(find.text('Haemoglobin'), findsOneWidget);
      expect(find.text('Clinical note hidden from reception'), findsNothing);
      expect(find.text('Upload / Enter Result'), findsNothing);
      expect(find.byType(LabResultsListSection), findsNothing);

      const pharm = AuthSession(
        userId: 'pharm-a',
        email: 'pharmacist@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.pharmacist,
      );
      await tester.pumpWidget(
        _wrapScreen(session: pharm, labRepo: repo, child: const LabScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lab access restricted'), findsOneWidget);
    },
  );

  testWidgets('LabScreen rejects unsupported picked file and blocks upload', (
    tester,
  ) async {
    const doc = AuthSession(
      userId: 'doc-a',
      email: 'doctor@clinic-a.veayos.test',
      clinicId: 'clinic-a',
      role: ClinicRole.doctor,
    );
    final repo = _FakeLabRepo(() => doc);
    await tester.pumpWidget(
      _wrapScreen(
        session: doc,
        labRepo: repo,
        pickedFile: SelectedLabFile(
          fileName: 'notes.txt',
          contentType: 'text/plain',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
        child: const LabScreen(initialPatientId: 'pat-1'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Upload / Enter Result'));
    await tester.tap(find.text('Upload / Enter Result'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Attach PDF / JPEG / PNG'));
    await tester.tap(find.text('Attach PDF / JPEG / PNG'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Unsupported file "notes.txt"'), findsOneWidget);
    expect(repo.uploadCalls, 0);
  });

  testWidgets(
    'LabReportPreviewDialog handles invalid PDF structure cleanly without crashing',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: VeayosTheme.light(),
          home: Scaffold(
            body: LabReportPreviewDialog(
              title: 'Stub PDF',
              s3Key: 'lab-reports/clinic-a/pat-1/ord-1/stub.pdf',
              bytes: Uint8List.fromList(
                '%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n'.codeUnits,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cannot preview PDF report'), findsOneWidget);
    },
  );

  test(
    'Clinic switch clears labOrdersProvider and labResultsProvider cache',
    () async {
      final authRepo = _SwitchableAuthRepo(
        const AuthSession(
          userId: 'doc-a',
          email: 'doctor@clinic-a.veayos.test',
          clinicId: 'clinic-a',
          role: ClinicRole.doctor,
        ),
      );
      final labRepo = _FakeLabRepo(() => authRepo.session);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          labRepositoryProvider.overrideWithValue(labRepo),
        ],
      );
      addTearDown(container.dispose);

      final ordersSub = container.listen(labOrdersProvider(null), (_, __) {});
      final resultsSub = container.listen(labResultsProvider(null), (_, __) {});
      addTearDown(ordersSub.close);
      addTearDown(resultsSub.close);

      await container.read(authControllerProvider.notifier).refresh();
      final clinicAOrders = await container.read(
        labOrdersProvider(null).future,
      );
      final clinicAResults = await container.read(
        labResultsProvider(null).future,
      );
      expect(clinicAOrders.map((o) => o.clinicId), everyElement('clinic-a'));
      expect(clinicAResults.map((r) => r.clinicId), everyElement('clinic-a'));

      await container.read(authControllerProvider.notifier).signOut();
      expect(await container.read(labOrdersProvider(null).future), isEmpty);
      expect(await container.read(labResultsProvider(null).future), isEmpty);

      authRepo.session = const AuthSession(
        userId: 'doc-b',
        email: 'doctor@clinic-b.veayos.test',
        clinicId: 'clinic-b',
        role: ClinicRole.doctor,
      );
      await container
          .read(authControllerProvider.notifier)
          .signIn(email: 'doctor@clinic-b.veayos.test', password: 'pw');
      final clinicBOrders = await container.read(
        labOrdersProvider(null).future,
      );
      expect(clinicBOrders.map((o) => o.testName).toList(), ['Clinic B TSH']);
      expect(await container.read(labResultsProvider(null).future), isEmpty);
    },
  );
}
