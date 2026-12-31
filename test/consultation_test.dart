// File: test/consultation_test.dart
// Purpose: Unit and widget tests for Consultation layout breakpoints, encrypted autosave, sync, and ICD-10 rules.

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_widgets.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/consultation/data/allergy_checker.dart';
import 'package:allopathy_veayos/features/consultation/data/consultation_repository.dart';
import 'package:allopathy_veayos/features/consultation/data/encrypted_draft_store.dart';
import 'package:allopathy_veayos/features/consultation/data/icd10_catalog.dart';
import 'package:allopathy_veayos/features/consultation/data/medicine_master.dart';
import 'package:allopathy_veayos/features/consultation/domain/consultation_models.dart';
import 'package:allopathy_veayos/features/consultation/presentation/consultation_ai_rail.dart';
import 'package:allopathy_veayos/features/consultation/presentation/consultation_controller.dart';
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
    String? emergencyContact,
    String? abhaNumber,
    bool consentAccepted = true,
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
  int signedVisits = 0;
  int signedPrescriptions = 0;
  String? lastOverrideReason;

  @override
  Future<List<PrescriptionTemplateModel>> listTemplates() async => const [];
  @override
  Future<List<MedicineMasterItem>> listMedicines() async =>
      kLabelledTestMedicines;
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
  Future<void> signVisitRemote(String visitId) async {
    signedVisits += 1;
  }

  @override
  Future<ConsultationDraft> createVisitCorrectionRemote(
    ConsultationDraft current,
  ) async => current.copyWith(visitStatus: 'Draft');

  @override
  Future<void> createAndSignPrescription({
    required String visitId,
    required String patientId,
    required List<DraftRxLine> items,
    String? allergyOverrideReason,
  }) async {
    signedPrescriptions += 1;
    lastOverrideReason = allergyOverrideReason;
  }

  @override
  Future<Map<String, dynamic>> getVisitBundle(String visitId) async => const {};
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
      expect(find.text('Review & sign'), findsOneWidget);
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

  test(
    'Medicine Master searches generic/brand TEST data and filters doctor favourites',
    () {
      final byGeneric = searchMedicineMaster(
        items: kLabelledTestMedicines,
        query: 'amoxicillin',
      );
      expect(byGeneric.single.brandName, 'TEST-Mox 500');

      final byBrand = searchMedicineMaster(
        items: kLabelledTestMedicines,
        query: 'crocin',
      );
      expect(byBrand.single.genericName, 'Paracetamol');

      final favOnly = searchMedicineMaster(
        items: kLabelledTestMedicines,
        query: '',
        favouriteIds: const {'test-med-para'},
        favouritesOnly: true,
      );
      expect(favOnly.single.id, 'test-med-para');
    },
  );

  test(
    'AllergyChecker flags Penicillin allergy against Amoxicillin using labelled TEST list',
    () {
      const allergies = [
        AllergyModel(
          id: 'a1',
          allergen: 'Penicillin',
          type: 'Drug',
          severity: 'Severe',
        ),
      ];
      const amox = DraftRxLine(
        medicineId: 'test-med-amox',
        medicineName: 'TEST-Mox 500',
        genericName: 'Amoxicillin',
        drugClass: 'Penicillin',
        strength: '500 mg',
        form: 'Capsule',
        dose: '500 mg',
        route: 'Oral',
        frequency: '1-0-1',
        durationDays: 5,
        quantity: 10,
      );
      const para = DraftRxLine(
        medicineId: 'test-med-para',
        medicineName: 'TEST-Crocin 650',
        genericName: 'Paracetamol',
        drugClass: 'Analgesic',
        dose: '650 mg',
        frequency: '1-0-1',
        durationDays: 3,
        quantity: 6,
      );

      final hits = AllergyChecker.findMatches(
        allergies: allergies,
        lines: const [amox],
      );
      expect(hits, isNotEmpty);
      expect(hits.single, contains('TEST-Mox 500'));
      expect(hits.single, contains('[TEST list]'));

      final nonHits = AllergyChecker.findMatches(
        allergies: allergies,
        lines: const [para],
      );
      expect(nonHits, isEmpty);
    },
  );

  test(
    'signAndPrint requires allergyOverrideReason when allergy matches and succeeds when confirmed',
    () async {
      final repo = _FakeConsultRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
          patientRepositoryProvider.overrideWithValue(_FakePatientRepo()),
          vitalsRepositoryProvider.overrideWithValue(_FakeVitalsRepo()),
          consultationRepositoryProvider.overrideWithValue(repo),
          secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
          connectivityProvider.overrideWith((ref) {
            final c = ConnectivityController();
            c.setStateValue(VeayosConnectionState.online);
            return c;
          }),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(
        consultationControllerProvider('pat-1'),
        (_, __) {},
      );
      addTearDown(sub.close);

      final ctrl = container.read(
        consultationControllerProvider('pat-1').notifier,
      );
      await ctrl.reload();
      await ctrl.updateDraft(
        const ConsultationDraft(
          patientId: 'pat-1',
          rxLines: [
            DraftRxLine(
              medicineId: 'test-med-amox',
              medicineName: 'TEST-Mox 500',
              genericName: 'Amoxicillin',
              drugClass: 'Penicillin',
              dose: '500 mg',
              frequency: '1-0-1',
              durationDays: 5,
              quantity: 10,
            ),
          ],
        ),
      );

      await ctrl.signAndPrint();
      var state = container.read(consultationControllerProvider('pat-1'));
      expect(repo.signedVisits, 0);
      expect(repo.signedPrescriptions, 0);
      expect(state.errorMessage, contains('override reason'));

      await ctrl.updateDraft(
        state.draft.copyWith(
          allergyOverrideReason: 'Patient previously tolerated; monitor',
        ),
      );
      await ctrl.signAndPrint();
      state = container.read(consultationControllerProvider('pat-1'));
      expect(repo.signedVisits, 1);
      expect(repo.signedPrescriptions, 1);
      expect(repo.lastOverrideReason, 'Patient previously tolerated; monitor');
      expect(state.draft.visitStatus, 'Signed');
    },
  );

  testWidgets(
    'ConsultationAiRail shows disabled state with reason and on/off control without AI advice cards',
    (WidgetTester tester) async {
      bool enabled = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: VeayosTheme.light(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ConsultationAiRail(
                isEnabled: enabled,
                isOffline: false,
                onToggleEnabled: (v) => setState(() => enabled = v),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(Switch), findsOneWidget);
      expect(find.byType(VeayosAiReferenceCard), findsNothing);
      expect(find.text('MEDICINE AI TURNED OFF'), findsOneWidget);
      expect(
        find.textContaining('No AI service is connected'),
        findsAtLeastNWidgets(1),
      );

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.byType(VeayosAiReferenceCard), findsNothing);
      expect(find.text('MEDICINE AI UNAVAILABLE'), findsOneWidget);
    },
  );

  testWidgets(
    'Prescription tab selects TEST-Mox 500, adds 9-field line, and shows Penicillin allergy warning',
    (WidgetTester tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        _wrapConsultation(tester, size: const Size(1400, 950)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Prescription'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.textContaining('TEST-Mox 500').first);
      await tester.tap(find.textContaining('TEST-Mox 500').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Add Line'));
      await tester.tap(find.text('Add Line'));
      await tester.pumpAndSettle();

      expect(
        find.text('Allergy warning — doctor confirmation required'),
        findsOneWidget,
      );
      expect(
        find.text('Allergy override confirmation (Required to sign)'),
        findsOneWidget,
      );
      expect(find.text('TEST-Mox 500 500 mg'), findsOneWidget);
      expect(find.textContaining('TEST-Mox 500 500 mg'), findsNWidgets(2));
    },
  );
}
