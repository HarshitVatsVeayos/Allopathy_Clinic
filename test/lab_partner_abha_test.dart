// File: test/lab_partner_abha_test.dart
// Purpose: Unit and widget tests for TEST CSV/JSON lab partner imports, hold review UI, and fake ABHA stub isolation.

import 'dart:convert';
import 'dart:typed_data';

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_connection_bar.dart';
import 'package:allopathy_veayos/features/abha/data/fake_abha_sandbox_adapter.dart';
import 'package:allopathy_veayos/features/abha/domain/abha_models.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/lab/data/lab_repository.dart';
import 'package:allopathy_veayos/features/lab/domain/lab_models.dart';
import 'package:allopathy_veayos/features/lab/domain/lab_partner_models.dart';
import 'package:allopathy_veayos/features/lab/presentation/lab_screen.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:allopathy_veayos/features/patients/presentation/patient_onboarding_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestAuthRepo implements AuthRepository {
  _TestAuthRepo(this.session);
  final AuthSession session;

  @override
  Future<AuthSession?> getCurrentSession() async => session;

  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async => session;

  @override
  Future<void> signOut() async {}
}

class _TestPatientsRepo implements PatientRepository {
  @override
  Future<List<PatientModel>> listPatients() async => const [
    PatientModel(
      id: 'pat-a1',
      clinicId: 'clinic-a',
      uhid: 'FAKE-A1',
      name: 'Fake Patient A',
      ageYears: 36,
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
  }) async {}
  @override
  Future<void> addChronicCondition({
    required String patientId,
    required String conditionName,
    required String status,
  }) async {}
  @override
  Future<void> addFamilyHistory({
    required String patientId,
    required String relation,
    required String condition,
  }) async {}
  @override
  Future<void> addCurrentMedicine({
    required String patientId,
    required String medicineName,
    required String dose,
    required String frequency,
  }) async {}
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

class _TestLabPartnerRepo implements LabRepository {
  final List<LabOrderModel> orders = [
    const LabOrderModel(
      id: 'ord-open-1',
      clinicId: 'clinic-a',
      patientId: 'pat-a1',
      visitId: 'vis-1',
      orderedById: 'doc-a',
      testName: 'CBC',
      status: LabOrderStatus.ordered,
    ),
  ];

  final List<LabImportRowModel> imports = [
    const LabImportRowModel(
      id: 'imp-held-1',
      clinicId: 'clinic-a',
      branchId: 'clinic-a__default',
      partnerCode: 'TEST_LAB_PARTNER',
      importFormat: 'TEST_CSV_V1',
      externalResultId: 'EXT-HELD-1',
      patientUhidHint: 'FAKE-A1',
      testName: 'CBC',
      valueText: '13.4',
      valueNumeric: 13.4,
      unit: 'g/dL',
      abnormalFlag: LabAbnormalFlag.notSpecified,
      matchStatus: LabImportMatchStatus.unmatched,
      matchReason: 'Multiple open CBC orders or manual check required.',
    ),
  ];

  String? lastResolvedOrderId;
  String? lastRejectedId;
  LabPartnerImportFormat? lastImportFormat;

  @override
  Future<List<LabOrderModel>> listOrders({String? patientId}) async => orders;

  @override
  Future<List<LabResultModel>> listResults({String? patientId}) async =>
      const [];

  @override
  Future<List<LabImportRowModel>> listLabImports({String? matchStatus}) async =>
      imports;

  @override
  Future<LabImportBatchSummary> importPartnerResults({
    required LabPartnerImportFormat format,
    required String rawPayload,
    String? partnerCode,
  }) async {
    lastImportFormat = format;
    return LabImportBatchSummary(
      batchId: 'b-1',
      partnerCode: partnerCode ?? 'TEST_LAB_PARTNER',
      importFormat: format.apiValue,
      totalRows: 1,
      matchedCount: 1,
      heldCount: 0,
      imports: const [],
    );
  }

  @override
  Future<LabImportRowModel> resolveLabImport({
    required String importId,
    required String labOrderId,
  }) async {
    lastResolvedOrderId = labOrderId;
    final idx = imports.indexWhere((e) => e.id == importId);
    final updated = LabImportRowModel(
      id: imports[idx].id,
      clinicId: imports[idx].clinicId,
      branchId: imports[idx].branchId,
      partnerCode: imports[idx].partnerCode,
      importFormat: imports[idx].importFormat,
      externalResultId: imports[idx].externalResultId,
      testName: imports[idx].testName,
      valueText: imports[idx].valueText,
      abnormalFlag: imports[idx].abnormalFlag,
      matchStatus: LabImportMatchStatus.resolved,
      matchedOrderId: labOrderId,
    );
    imports[idx] = updated;
    return updated;
  }

  @override
  Future<LabImportRowModel> rejectLabImport({
    required String importId,
    String? reason,
  }) async {
    lastRejectedId = importId;
    final idx = imports.indexWhere((e) => e.id == importId);
    final updated = LabImportRowModel(
      id: imports[idx].id,
      clinicId: imports[idx].clinicId,
      branchId: imports[idx].branchId,
      partnerCode: imports[idx].partnerCode,
      importFormat: imports[idx].importFormat,
      externalResultId: imports[idx].externalResultId,
      testName: imports[idx].testName,
      valueText: imports[idx].valueText,
      abnormalFlag: imports[idx].abnormalFlag,
      matchStatus: LabImportMatchStatus.rejected,
    );
    imports[idx] = updated;
    return updated;
  }

  @override
  Future<LabOrderModel> createOrder({
    required String patientId,
    String? visitId,
    required String testName,
    String category = 'Pathology',
    String priority = 'Routine',
    String? notes,
  }) => throw UnimplementedError();

  @override
  Future<LabOrderModel> updateOrderStatus({
    required String labOrderId,
    required LabOrderStatus status,
  }) => throw UnimplementedError();

  @override
  Future<LabUploadTicket> getReportUploadUrl({
    required String labOrderId,
    required String fileName,
    required String contentType,
    required int byteSize,
  }) => throw UnimplementedError();

  @override
  Future<void> uploadBytesToPresignedUrl({
    required String uploadUrl,
    required String contentType,
    required Uint8List bytes,
  }) => throw UnimplementedError();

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
  }) => throw UnimplementedError();

  @override
  Future<String> getReportViewUrl(String labResultId) =>
      throw UnimplementedError();

  @override
  Future<Uint8List> downloadReportBytes(String viewUrl) =>
      throw UnimplementedError();
}

void main() {
  test(
    'FakeAbhaSandboxAdapter always marks responses synthetic and unverified',
    () async {
      const adapter = FakeAbhaSandboxAdapter();
      expect(adapter.isLiveIntegrated, isFalse);
      expect(adapter.integrationStatus, AbhaIntegrationStatus.notIntegrated);

      final profile = await adapter.lookupFakeSandboxProfile(
        syntheticHandle: 'demo.user',
      );
      expect(profile.isFakeResponse, isTrue);
      expect(profile.isVerifiedWithAbdm, isFalse);
      expect(profile.abhaAddress, 'demo.user@sbx');

      final cc = await adapter.prepareFakeCareContextLink(
        visitId: 'vis-1',
        patientUhid: 'FAKE-1',
      );
      expect(cc.isFakeResponse, isTrue);
      expect(cc.isVerifiedWithAbdm, isFalse);

      final pull = await adapter.previewFakeConsentPull(
        syntheticAbhaAddress: 'demo.user@sbx',
      );
      expect(pull.isFakeResponse, isTrue);
      expect(pull.isVerifiedWithAbdm, isFalse);
    },
  );

  test(
    'TEST CSV and JSON generators produce synthetic valid partner samples without invented ranges',
    () {
      final csv = buildFakeTestPartnerCsvSample(sampleUhid: 'FAKE-99');
      final csvLines = csv.split('\n');
      expect(csvLines.length, 3);
      expect(csvLines[0].split(',').length, 12);
      expect(csvLines[1].split(',').length, 12);
      expect(csvLines[2].split(',').length, 12);

      final jsonRaw = buildFakeTestPartnerJsonSample(sampleUhid: 'FAKE-99');
      final decoded = jsonDecode(jsonRaw) as Map<String, dynamic>;
      expect(decoded['formatVersion'], 'veayos-lab-test-v1');
      final recs = decoded['records'] as List<dynamic>;
      expect(recs.length, 2);

      final parsedMissingRange = LabImportRowModel.fromJson({
        'id': 'imp-x',
        'clinicId': 'clinic-a',
        'branchId': 'clinic-a__default',
        'partnerCode': 'TEST',
        'importFormat': 'TEST_JSON_V1',
        'externalResultId': 'EXT-X',
        'testName': 'Vitamin D',
        'valueText': '18.5',
        'abnormalFlag': 'NotSpecified',
        'matchStatus': 'Unmatched',
      });
      expect(parsedMissingRange.abnormalFlag, LabAbnormalFlag.notSpecified);
      expect(
        parsedMissingRange.enteredRangeDisplay,
        'No reference range entered',
      );
    },
  );

  testWidgets(
    'UI makes zero ABHA support claims in connection bar or patient onboarding',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: VeayosTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const VeayosConnectionBar(
                    state: VeayosConnectionState.offline,
                  ),
                  PatientOnboardingCard(
                    canRecordAllergy: false,
                    isOffline: false,
                    onValidationError: (_) {},
                    onSubmit: (_) async => true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('ABHA sync'), findsNothing);
      expect(find.textContaining('ABHA ID (Local text only)'), findsOneWidget);
      expect(find.textContaining('Not verified with ABDM'), findsOneWidget);
    },
  );

  testWidgets(
    'LabScreen Partner Import tab displays TEST format banner, holds unmatched rows, and resolves orders',
    (tester) async {
      final repo = _TestLabPartnerRepo();
      const doctorSession = AuthSession(
        userId: 'doc-a',
        email: 'doctor@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.doctor,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _TestAuthRepo(doctorSession),
            ),
            patientRepositoryProvider.overrideWithValue(_TestPatientsRepo()),
            labRepositoryProvider.overrideWithValue(repo),
            connectivityProvider.overrideWith((ref) {
              final c = ConnectivityController();
              c.setStateValue(VeayosConnectionState.online);
              return c;
            }),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: LabScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Partner Import tab.
      await tester.tap(find.textContaining('Partner Import (1 held)'));
      await tester.pumpAndSettle();

      expect(find.textContaining('TEST Lab Partner Format'), findsOneWidget);

      // Load Fake JSON Sample and trigger import.
      await tester.ensureVisible(find.text('Load Fake JSON Sample'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Load Fake JSON Sample'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Import & Match Results'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import & Match Results'));
      await tester.pumpAndSettle();
      expect(repo.lastImportFormat, LabPartnerImportFormat.testJsonV1);

      await tester.scrollUntilVisible(
        find.text('HELD FOR REVIEW (1)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('HELD FOR REVIEW (1)'), findsOneWidget);
      expect(find.textContaining('No reference range entered'), findsOneWidget);

      // Select open CBC order in hold queue dropdown & resolve.
      await tester.scrollUntilVisible(
        find.text('Match & Record Result'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('CBC (Ordered)').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Match & Record Result'));
      await tester.pumpAndSettle();
      expect(repo.lastResolvedOrderId, 'ord-open-1');
      await tester.ensureVisible(find.text('HELD FOR REVIEW (0)'));
      await tester.pumpAndSettle();
      expect(find.text('HELD FOR REVIEW (0)'), findsOneWidget);
    },
  );

  testWidgets('Receptionist never sees Partner Import tab', (tester) async {
    final repo = _TestLabPartnerRepo();
    const recepSession = AuthSession(
      userId: 'rec-a',
      email: 'rec@clinic-a.veayos.test',
      clinicId: 'clinic-a',
      role: ClinicRole.receptionist,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(_TestAuthRepo(recepSession)),
          patientRepositoryProvider.overrideWithValue(_TestPatientsRepo()),
          labRepositoryProvider.overrideWithValue(repo),
          connectivityProvider.overrideWith((ref) {
            final c = ConnectivityController();
            c.setStateValue(VeayosConnectionState.online);
            return c;
          }),
        ],
        child: MaterialApp(
          theme: VeayosTheme.light(),
          home: const Scaffold(body: LabScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Partner Import'), findsNothing);
    expect(
      find.textContaining('Order status & slip copy only'),
      findsOneWidget,
    );
  });
}
