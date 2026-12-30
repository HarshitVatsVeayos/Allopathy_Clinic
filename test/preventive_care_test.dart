// File: test/preventive_care_test.dart
// Purpose: Widget & flow tests for Diabetes/BP follow-up trends, overdue list, Doctor-approved vaccine schedule & RBAC.

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_widgets.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:allopathy_veayos/features/preventive_care/data/preventive_repository.dart';
import 'package:allopathy_veayos/features/preventive_care/domain/preventive_models.dart';
import 'package:allopathy_veayos/features/preventive_care/domain/vaccine_models.dart';
import 'package:allopathy_veayos/features/preventive_care/presentation/preventive_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SwitchAuthRepo implements AuthRepository {
  AuthSession? session;
  _SwitchAuthRepo(this.session);

  @override
  Future<AuthSession?> getCurrentSession() async => session;
  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async => session!;
  @override
  Future<void> signOut() async {}
}

class _FakePreventiveRepo implements PreventiveRepository {
  final List<ChronicFollowUpPlanModel> plans = [];
  final List<ClinicVaccineScheduleItemModel> schedule = [];
  final List<PatientVaccinationModel> vaccinations = [];

  final PatientModel patient = const PatientModel(
    id: 'pat-1',
    clinicId: 'clinic-a',
    uhid: 'UHID-DM-1',
    name: 'Meera Test',
    ageYears: 54,
    sex: 'Female',
    phone: '••••••4321',
  );

  @override
  Future<ChronicCarePatientSummaryModel> getPatientSummary(
    String patientId,
  ) async => ChronicCarePatientSummaryModel(
    patient: patient,
    todayIst: '2026-12-30',
    plans: [...plans],
    vitals: const [
      ChronicVitalsPointModel(
        id: 'v-1',
        recordedAt: '2026-12-01T09:00:00Z',
        bpSystolic: 146,
        bpDiastolic: 90,
        bloodSugarMgDl: 182,
        sugarType: 'Fasting',
      ),
      ChronicVitalsPointModel(
        id: 'v-2',
        recordedAt: '2026-12-28T09:00:00Z',
        bpSystolic: 134,
        bpDiastolic: 82,
        bloodSugarMgDl: 150,
        sugarType: 'Fasting',
      ),
    ],
    labResults: const [
      ChronicLabSnapshotModel(
        id: 'l-1',
        testName: 'HbA1c',
        valueText: '7.4',
        valueNumeric: 7.4,
        unit: '%',
        referenceRange: '4.0 - 5.6',
        abnormalFlag: 'High',
        resultDate: '2026-12-10T10:00:00Z',
      ),
    ],
  );

  @override
  Future<ChronicFollowUpPlanModel> saveFollowUpPlan({
    String? planId,
    required String patientId,
    required String program,
    required String nextReviewDate,
    String status = 'Active',
    String? lastReviewedAt,
    String? targetNote,
    String? notes,
  }) async {
    final overdue = nextReviewDate.compareTo('2026-12-30') < 0;
    final p = ChronicFollowUpPlanModel(
      id: planId ?? 'plan-1',
      clinicId: 'clinic-a',
      patientId: patientId,
      program: program,
      nextReviewDate: nextReviewDate,
      status: status,
      isOverdue: overdue,
      daysOverdue: overdue ? 10 : 0,
      dueBucket: overdue ? 'Overdue' : 'Scheduled',
      targetNote: targetNote,
      notes: notes,
    );
    plans.removeWhere((e) => e.id == p.id);
    plans.add(p);
    return p;
  }

  @override
  Future<List<ChronicOverdueItemModel>> listOverdueFollowUps({
    String program = 'All',
    String filter = 'Overdue',
  }) async => plans
      .where(
        (p) => p.status == 'Active' && (filter != 'Overdue' || p.isOverdue),
      )
      .map(
        (p) => ChronicOverdueItemModel(
          id: p.id,
          patientId: p.patientId,
          patientName: patient.name,
          patientUhid: patient.uhid,
          patientPhoneMasked: patient.phone,
          program: p.program,
          nextReviewDate: p.nextReviewDate,
          isOverdue: p.isOverdue,
          daysOverdue: p.daysOverdue,
          dueBucket: p.dueBucket,
          latestBp: '134/82 mmHg',
          latestSugar: '150 mg/dL (Fasting)',
          targetNote: p.targetNote,
        ),
      )
      .toList();

  @override
  Future<List<ClinicVaccineScheduleItemModel>>
  listClinicVaccineSchedule() async => [...schedule];

  @override
  Future<ClinicVaccineScheduleItemModel> saveClinicVaccineScheduleItem({
    String? scheduleId,
    required String vaccineName,
    required String doseLabel,
    String? scheduleNote,
    int sortOrder = 100,
  }) async {
    final idx = schedule.indexWhere((e) => e.id == scheduleId);
    final prevVer = idx >= 0 ? schedule[idx].version : 0;
    final item = ClinicVaccineScheduleItemModel(
      id: scheduleId ?? 'vs-${schedule.length + 1}',
      clinicId: 'clinic-a',
      vaccineName: vaccineName,
      doseLabel: doseLabel,
      status: 'Draft',
      version: prevVer + 1,
      sortOrder: sortOrder,
      scheduleNote: scheduleNote,
    );
    if (idx >= 0) {
      schedule[idx] = item;
    } else {
      schedule.add(item);
    }
    return item;
  }

  @override
  Future<ClinicVaccineScheduleItemModel> approveClinicVaccineScheduleItem({
    required String scheduleId,
    String decision = 'Approved',
  }) async {
    final idx = schedule.indexWhere((e) => e.id == scheduleId);
    final old = schedule[idx];
    final next = ClinicVaccineScheduleItemModel(
      id: old.id,
      clinicId: old.clinicId,
      vaccineName: old.vaccineName,
      doseLabel: old.doseLabel,
      status: decision,
      version: old.version,
      sortOrder: old.sortOrder,
      scheduleNote: old.scheduleNote,
      approvedByName: 'Dr. Kavita Test',
    );
    schedule[idx] = next;
    return next;
  }

  @override
  Future<List<PatientVaccinationModel>> listPatientVaccinations({
    String? patientId,
  }) async => [...vaccinations];

  @override
  Future<PatientVaccinationModel> recordPatientVaccination({
    String? vaccinationId,
    required String patientId,
    String? scheduleItemId,
    required String dueDate,
    String? givenDate,
    String? lotOrBatch,
    String? notes,
  }) async {
    final idx = vaccinations.indexWhere((e) => e.id == vaccinationId);
    final sched = idx >= 0
        ? null
        : schedule.firstWhere((s) => s.id == scheduleItemId);
    final isGiven = givenDate != null && givenDate.isNotEmpty;
    final status = isGiven
        ? 'Given'
        : (dueDate.compareTo('2026-12-30') < 0 ? 'Overdue' : 'Due');
    final rec = PatientVaccinationModel(
      id: vaccinationId ?? 'pv-${vaccinations.length + 1}',
      clinicId: 'clinic-a',
      patientId: patientId,
      scheduleItemId: idx >= 0 ? vaccinations[idx].scheduleItemId : sched!.id,
      vaccineName: idx >= 0
          ? vaccinations[idx].vaccineName
          : sched!.vaccineName,
      doseLabel: idx >= 0 ? vaccinations[idx].doseLabel : sched!.doseLabel,
      dueDate: dueDate,
      givenDate: isGiven ? givenDate : null,
      computedStatus: status,
      daysOverdue: status == 'Overdue' ? 5 : 0,
      lotOrBatch: lotOrBatch,
      notes: notes,
      patientName: patient.name,
      patientUhid: patient.uhid,
    );
    if (idx >= 0) {
      vaccinations[idx] = rec;
    } else {
      vaccinations.add(rec);
    }
    return rec;
  }
}

Finder _fieldInput(String label) => find.descendant(
  of: find.widgetWithText(VeayosField, label),
  matching: find.byType(TextFormField),
);

Widget _wrapCare(_SwitchAuthRepo authRepo, _FakePreventiveRepo careRepo) {
  return ProviderScope(
    key: ValueKey(authRepo.session?.userId),
    overrides: [
      authRepositoryProvider.overrideWithValue(authRepo),
      preventiveRepositoryProvider.overrideWithValue(careRepo),
      patientListProvider.overrideWith((_) async => [careRepo.patient]),
      connectivityProvider.overrideWith((_) {
        final c = ConnectivityController();
        c.setStateValue(VeayosConnectionState.online);
        return c;
      }),
    ],
    child: MaterialApp(
      theme: VeayosTheme.light(),
      home: const Scaffold(body: PreventiveScreen()),
    ),
  );
}

void main() {
  testWidgets(
    'Doctor logs Diabetes/BP review date, checks overdue list & readings; Nurse creates Draft vaccine; Doctor approves & Nurse records given date',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final auth = _SwitchAuthRepo(
        const AuthSession(
          userId: 'doc-1',
          email: 'doctor@clinic-a.veayos.test',
          clinicId: 'clinic-a',
          role: ClinicRole.doctor,
        ),
      );
      final careRepo = _FakePreventiveRepo();

      await tester.pumpWidget(_wrapCare(auth, careRepo));
      await tester.pumpAndSettle();

      // Readings over time visible (vitals + lab without invented targets)
      expect(find.text('Systolic BP'), findsOneWidget);
      expect(find.text('Blood Sugar'), findsOneWidget);
      expect(find.text('HbA1c'), findsOneWidget);

      // Doctor creates overdue follow-up plan with optional Doctor note
      await tester.enterText(_fieldInput('Next Review Date'), '2026-12-20');
      await tester.enterText(
        _fieldInput('Doctor Note / Target (Optional)'),
        'Clinic follow-up after labs',
      );
      await tester.tap(find.text('Save Follow-Up Plan'));
      await tester.pumpAndSettle();
      expect(careRepo.plans.length, 1);

      // Overdue List shows patient & overdue badge
      await tester.tap(find.textContaining('Overdue List'));
      await tester.pumpAndSettle();
      expect(find.text('Meera Test (UHID-DM-1)'), findsOneWidget);
      expect(find.text('Overdue 10d'), findsOneWidget);

      // Switch to Nurse: Vaccination Schedule starts empty (no invented schedules)
      auth.session = const AuthSession(
        userId: 'nurse-1',
        email: 'nurse@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.nurse,
      );
      await tester.pumpWidget(_wrapCare(auth, careRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Vaccination Schedule'));
      await tester.pumpAndSettle();
      expect(find.text('No Doctor-Approved Schedule Yet'), findsOneWidget);

      // Nurse adds Draft clinic vaccine schedule row & cannot see Approve button
      await tester.tap(find.text('Add Schedule Row'));
      await tester.pumpAndSettle();
      await tester.enterText(_fieldInput('Vaccine Name'), 'Tdap TEST');
      await tester.enterText(_fieldInput('Dose Label'), 'Booster');
      await tester.tap(find.text('Save as Draft'));
      await tester.pumpAndSettle();
      expect(careRepo.schedule.single.status, 'Draft');
      expect(find.text('Approve'), findsNothing);

      // Switch to Doctor -> Approve row -> Assign patient vaccine -> Mark Given
      auth.session = const AuthSession(
        userId: 'doc-1',
        email: 'doctor@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.doctor,
      );
      await tester.pumpWidget(_wrapCare(auth, careRepo));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Vaccination Schedule'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Approve'));
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(careRepo.schedule.single.status, 'Approved');

      await tester.ensureVisible(find.text('Assign Vaccine'));
      await tester.tap(find.text('Assign Vaccine'));
      await tester.pumpAndSettle();
      await tester.enterText(
        _fieldInput('Due Date (YYYY-MM-DD)'),
        '2026-12-25',
      );
      await tester.tap(find.text('Save Vaccination'));
      await tester.pumpAndSettle();
      expect(careRepo.vaccinations.single.computedStatus, 'Overdue');
      expect(find.text('Overdue 5d'), findsOneWidget);

      await tester.ensureVisible(find.text('Mark Given'));
      await tester.tap(find.text('Mark Given'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Vaccination'));
      await tester.pumpAndSettle();
      expect(careRepo.vaccinations.single.computedStatus, 'Given');
      expect(find.widgetWithText(VeayosChip, 'Given'), findsOneWidget);
    },
  );

  testWidgets('Admin & Pharmacist are blocked from Preventive Care UI', (
    tester,
  ) async {
    final careRepo = _FakePreventiveRepo();
    for (final denied in [
      const AuthSession(
        userId: 'adm-1',
        email: 'admin@veayos.test',
        clinicId: 'VEAYOS',
        role: ClinicRole.admin,
      ),
      const AuthSession(
        userId: 'pharm-1',
        email: 'pharmacist@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.pharmacist,
      ),
    ]) {
      await tester.pumpWidget(_wrapCare(_SwitchAuthRepo(denied), careRepo));
      await tester.pumpAndSettle();
      expect(find.text('Preventive care restricted'), findsOneWidget);
    }
  });
}
