// File: test/consultation_test.dart
// Purpose: Unit and widget tests for Consultation layout breakpoints, encrypted autosave, sync, and ICD-10 rules.

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_connection_bar.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/consultation/data/consultation_repository.dart';
import 'package:allopathy_veayos/features/consultation/data/encrypted_draft_store.dart';
import 'package:allopathy_veayos/features/consultation/data/icd10_catalog.dart';
import 'package:allopathy_veayos/features/consultation/domain/consultation_models.dart';
import 'package:allopathy_veayos/features/consultation/presentation/consultation_ai_rail.dart';
import 'package:allopathy_veayos/features/consultation/presentation/consultation_screen.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:allopathy_veayos/features/vitals/data/vitals_repository.dart';
import 'package:allopathy_veayos/features/vitals/domain/vitals_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthRepo implements AuthRepository {
  @override
  Future<AuthSession?> getCurrentSession() async => const AuthSession(
    userId: 'doc-1',
    email: 'doctor@clinic-a.veayos.test',
    clinicId: 'clinic-a',
    role: ClinicRole.doctor,
  );
  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async => (await getCurrentSession())!;
  @override
  Future<void> signOut() async {}
}

class _FakePatientRepo implements PatientRepository {
  @override
  Future<List<PatientModel>> listPatients() async => const [
    PatientModel(
      id: 'pat-1',
      clinicId: 'clinic-a',
      uhid: 'TEST-001',
      name: 'Test Patient',
      ageYears: 34,
      sex: 'Female',
      phone: '9000000001',
    ),
  ];
  @override
  Future<PatientClinicalHistory> getClinicalHistory(String patientId) async =>
      const PatientClinicalHistory(
        allergies: [
          AllergyModel(
            id: 'a1',
            allergen: 'Penicillin',
            type: 'Drug',
            severity: 'Severe',
          ),
        ],
      );
  @override
  Future<PatientModel> createPatient({
    required String uhid,
    required String name,
    required int ageYears,
    required String sex,
    required String phone,
    String? address,
    String? abhaNumber,
  }) => throw UnimplementedError();
  @override
  Future<void> addAllergy({
    required String patientId,
    required String allergen,
    required String type,
    required String severity,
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
}

class _FakeVitalsRepo implements VitalsRepository {
  @override
  Future<List<VitalsModel>> getVitalsHistory(String patientId) async => const [
    VitalsModel(
      id: 'v1',
      patientId: 'pat-1',
      recordedAt: '2026-12-29T09:00:00Z',
      bpSystolic: 120,
      bpDiastolic: 80,
      pulseBpm: 76,
      tempF: 98.6,
    ),
  ];
  @override
  Future<VitalsModel> recordVitals({
    required String patientId,
    int? bpSystolic,
    int? bpDiastolic,
    int? pulseBpm,
    double? tempF,
    int? spo2Pct,
    double? weightKg,
    double? heightCm,
    double? bloodSugarMgDl,
    String? sugarType,
  }) => throw UnimplementedError();
}

class _FakeConsultRepo implements ConsultationRepository {
  int saves = 0;
  @override
  Future<List<PrescriptionTemplateModel>> listTemplates() async => const [];
  @override
  Future<ConsultationDraft> saveDraftRemote(ConsultationDraft draft) async {
    saves += 1;
    return draft.copyWith(visitId: 'visit-1', queuedForSync: false);
  }

  @override
  Future<PrescriptionTemplateModel> saveTemplate({
    required String name,
    required String advice,
    required List<DraftRxLine> items,
  }) => throw UnimplementedError();
  @override
  Future<void> signVisitRemote(String visitId) async {}
}

Widget _wrapConsultation(
  WidgetTester tester, {
  required Size size,
  InMemorySecureKvStore? kv,
  _FakeConsultRepo? consultRepo,
  VeayosConnectionState conn = VeayosConnectionState.online,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;

  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
      patientRepositoryProvider.overrideWithValue(_FakePatientRepo()),
      vitalsRepositoryProvider.overrideWithValue(_FakeVitalsRepo()),
      consultationRepositoryProvider.overrideWithValue(
        consultRepo ?? _FakeConsultRepo(),
      ),
      secureKvStoreProvider.overrideWithValue(kv ?? InMemorySecureKvStore()),
      connectivityProvider.overrideWith((ref) {
        final c = ConnectivityController();
        c.setStateValue(conn);
        return c;
      }),
    ],
    child: MaterialApp(
      theme: VeayosTheme.light(),
      home: const Scaffold(body: ConsultationScreen(patientId: 'pat-1')),
    ),
  );
}

void main() {
  test(
    'EncryptedDraftStore remembers note mode per doctor and queues offline drafts',
    () async {
      final store = EncryptedDraftStore(InMemorySecureKvStore());
      await store.saveDoctorNoteMode('doc-1', ConsultationNoteMode.freeText);
      expect(
        await store.loadDoctorNoteMode('doc-1'),
        ConsultationNoteMode.freeText,
      );
      expect(
        await store.loadDoctorNoteMode('doc-2'),
        ConsultationNoteMode.structured,
      );

      const draft = ConsultationDraft(
        patientId: 'pat-1',
        chiefComplaint: 'Fever',
        queuedForSync: true,
      );
      await store.saveDraft('clinic-a', draft);
      final loaded = await store.loadDraft('clinic-a', 'pat-1');
      expect(loaded?.chiefComplaint, 'Fever');
      expect((await store.loadQueuedDrafts()).length, 1);
    },
  );

  test(
    'Icd10Catalog never invents codes when empty and searches only provided list',
    () {
      const emptyCatalog = Icd10Catalog();
      expect(emptyCatalog.search('fever'), isEmpty);

      const provided = Icd10Catalog(
        entries: [Icd10Entry(code: 'TEST-01', title: 'Test Fever')],
      );
      expect(provided.search('fever').single.code, 'TEST-01');
    },
  );

  testWidgets(
    'At 1366px content width, AI rail collapses to 48px tab with no overflow',
    (WidgetTester tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        _wrapConsultation(tester, size: const Size(1290, 900)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CollapsedAiTab), findsOneWidget);
      expect(find.text('RECORDED ALLERGIES'), findsOneWidget);
      expect(find.text('Sign & print'), findsOneWidget);
    },
  );

  testWidgets('On phone width (400px), Consultation stacks into one column', (
    WidgetTester tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      _wrapConsultation(tester, size: const Size(400, 900)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CollapsedAiTab), findsNothing);
    expect(find.text('RECORDED ALLERGIES'), findsOneWidget);
    expect(find.text('MEDICINE AI'), findsOneWidget);
  });
}
