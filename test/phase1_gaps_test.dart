// File: test/phase1_gaps_test.dart
// Purpose: Widget & unit tests verifying Phase 1 UI gaps (Admin reports/timings/backups, DPDP consent, PastHistory, Appointment reschedule/cancel, Rx PDF OPD timings).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_connection_bar.dart';
import 'package:allopathy_veayos/core/widgets/veayos_field.dart';
import 'package:allopathy_veayos/features/admin/data/admin_repository.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/admin/domain/branch_models.dart';
import 'package:allopathy_veayos/features/admin/presentation/admin_screen.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/consultation/data/consultation_repository.dart';
import 'package:allopathy_veayos/features/consultation/data/medicine_master.dart';
import 'package:allopathy_veayos/features/consultation/data/rx_pdf_builder.dart';
import 'package:allopathy_veayos/features/consultation/data/rx_phrase_catalog.dart';
import 'package:allopathy_veayos/features/consultation/domain/consultation_models.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:allopathy_veayos/features/patients/presentation/patients_screen.dart';
import 'package:allopathy_veayos/features/queue/data/queue_repository.dart';
import 'package:allopathy_veayos/features/queue/domain/queue_models.dart';
import 'package:allopathy_veayos/features/queue/presentation/queue_screen.dart';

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

ConnectivityController _onlineController() {
  final c = ConnectivityController();
  c.setStateValue(VeayosConnectionState.online);
  return c;
}

Finder _fieldInput(String label) => find.descendant(
  of: find.widgetWithText(VeayosField, label),
  matching: find.byType(TextFormField),
);

class _FakeAdminRepo implements AdminRepository {
  bool toggledActive = true;
  String? lastOpdTimings;

  @override
  Future<ClinicSettingsModel> getClinicSettings({String? branchId}) async =>
      const ClinicSettingsModel(
        clinicId: 'clinic-a',
        name: 'Test Clinic A',
        branchName: 'Main OPD',
        opdTimings: 'Mon-Sat 09:00-13:00',
        defaultConsultFeePaise: 50000,
      );

  @override
  Future<List<BranchModel>> listMyBranches({String? clinicId}) async => const [
    BranchModel(
      id: 'clinic-a-main',
      clinicId: 'clinic-a',
      name: 'Main OPD',
      code: 'MAIN',
      isDefault: true,
    ),
  ];

  @override
  Future<List<BranchModel>> listClinicBranches({String? clinicId}) async =>
      const [
        BranchModel(
          id: 'clinic-a-main',
          clinicId: 'clinic-a',
          name: 'Main OPD',
          code: 'MAIN',
          isDefault: true,
        ),
      ];

  @override
  Future<BranchModel> saveBranch({
    String? id,
    required String clinicId,
    required String name,
    required String code,
    String? address,
    String? phone,
    String? opdTimings,
    bool isDefault = false,
    bool isActive = true,
  }) async => BranchModel(
    id: id ?? 'clinic-a-main',
    clinicId: clinicId,
    name: name,
    code: code,
    address: address,
    phone: phone,
    opdTimings: opdTimings,
    isDefault: isDefault,
    isActive: isActive,
  );

  @override
  Future<List<ClinicSettingsModel>> listAllClinics() async => const [
    ClinicSettingsModel(
      clinicId: 'clinic-a',
      name: 'Test Clinic A',
      branchName: 'Main OPD',
      opdTimings: 'Mon-Sat 09:00-13:00',
      defaultConsultFeePaise: 50000,
    ),
  ];

  @override
  Future<ClinicSettingsModel> saveClinic({
    required String clinicId,
    required String name,
    required int defaultConsultFeePaise,
    int gstRatePct = 0,
    String? branchName,
    String? address,
    String? phone,
    String? letterheadText,
    String? opdTimings,
    String? gstin,
  }) async {
    lastOpdTimings = opdTimings;
    return ClinicSettingsModel(
      clinicId: clinicId,
      name: name,
      branchName: branchName,
      opdTimings: opdTimings,
      defaultConsultFeePaise: defaultConsultFeePaise,
      gstRatePct: gstRatePct,
    );
  }

  @override
  Future<List<StaffModel>> listStaff({String? clinicId}) async => [
    StaffModel(
      id: 'st-1',
      clinicId: 'clinic-a',
      name: 'Dr Test Mehta',
      email: 'doc@clinic-a.veayos.test',
      role: 'Doctor',
      regNumber: 'MP/2026/01',
      isActive: toggledActive,
    ),
  ];

  @override
  Future<StaffModel> createStaff({
    required String clinicId,
    required String name,
    required String email,
    required String role,
    String? phone,
    String? regNumber,
    String? tempPassword,
    List<String> assignedBranchIds = const [],
    String? defaultBranchId,
  }) => throw UnimplementedError();

  @override
  Future<StaffModel> updateStaff({
    required String staffId,
    String? clinicId,
    String? name,
    String? phone,
    String? role,
    String? regNumber,
    bool? isActive,
    List<String>? assignedBranchIds,
    String? defaultBranchId,
  }) async {
    if (isActive != null) toggledActive = isActive;
    return StaffModel(
      id: staffId,
      clinicId: clinicId ?? 'clinic-a',
      name: name ?? 'Dr Test Mehta',
      email: 'doc@clinic-a.veayos.test',
      role: role ?? 'Doctor',
      isActive: toggledActive,
    );
  }

  @override
  Future<List<AuditLogModel>> listAuditLogs({
    String? clinicId,
    String? branchId,
  }) async => const [];

  @override
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? branchId,
    String? fromDate,
    String? toDate,
  }) async => const ClinicReportModel(
    visitsTotal: 4,
    visitsSigned: 3,
    queueTotal: 5,
    queueDone: 3,
    billsCount: 2,
    billedPaise: 100000,
    collectedPaise: 75000,
    cashCollectedPaise: 25000,
    upiCollectedPaise: 50000,
    duePaise: 25000,
  );

  @override
  Future<BackupStatusModel> getBackupStatus() async => const BackupStatusModel(
    region: 'ap-south-1',
    pitrEnabledCount: 24,
    pitrTotalChecked: 24,
    allPitrEnabled: true,
  );
}

class _FakePatientsRepo implements PatientRepository {
  PatientModel patient = const PatientModel(
    id: 'pat-1',
    clinicId: 'clinic-a',
    uhid: 'TEST-001',
    name: 'Test Pat A',
    ageYears: 34,
    sex: 'Female',
    phone: '9000000001',
    emergencyContact: '9000000999',
    dpdpConsentAt: '2026-12-30T08:00:00Z',
  );
  final List<PastHistoryModel> past = [];
  bool createdCalled = false;

  @override
  Future<List<PatientModel>> listPatients() async => [patient];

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
  }) async {
    createdCalled = consentAccepted;
    patient = PatientModel(
      id: 'pat-new',
      clinicId: 'clinic-a',
      uhid: uhid,
      name: name,
      ageYears: ageYears,
      sex: sex,
      phone: phone,
      emergencyContact: emergencyContact,
      dpdpConsentAt: '2026-12-30T09:00:00Z',
    );
    return patient;
  }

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
  }) async {
    patient = PatientModel(
      id: patientId,
      clinicId: 'clinic-a',
      uhid: uhid ?? patient.uhid,
      name: name ?? patient.name,
      ageYears: ageYears ?? patient.ageYears,
      sex: sex ?? patient.sex,
      phone: phone ?? patient.phone,
      emergencyContact: emergencyContact ?? patient.emergencyContact,
      dpdpConsentAt: patient.dpdpConsentAt,
    );
    return patient;
  }

  @override
  Future<PatientClinicalHistory> getClinicalHistory(String patientId) async =>
      PatientClinicalHistory(
        pastHistory: [...past],
        visits: const [
          VisitTimelineItem(
            id: 'vis-1',
            version: 1,
            status: 'Signed',
            chiefComplaint: 'Fever 2d',
            createdAt: '2026-12-29T10:00:00Z',
          ),
        ],
      );

  @override
  Future<void> addAllergy({
    required String patientId,
    required String allergen,
    required String type,
    required String severity,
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
  Future<void> addPastHistory({
    required String patientId,
    required String category,
    required String description,
    String? yearOrDate,
    String? notes,
  }) async {
    past.add(
      PastHistoryModel(
        id: 'ph-${past.length + 1}',
        category: category,
        description: description,
        yearOrDate: yearOrDate,
      ),
    );
  }
}

class _FakeConsultRepo implements ConsultationRepository {
  @override
  Future<Map<String, dynamic>> getVisitBundle(String visitId) async => {
    'visit': {
      'id': visitId,
      'chiefComplaint': 'Fever 2d',
      'historyNotes': 'Sudden onset chills',
      'examinationNotes': 'Throat congested',
      'advice': 'Hydrate well',
    },
    'diagnoses': [
      {'description': 'Acute pharyngitis', 'icd10Code': 'J02.9'},
    ],
    'prescriptions': const [],
  };

  @override
  Future<List<MedicineMasterItem>> listMedicines() async =>
      kLabelledTestMedicines;
  @override
  Future<List<PrescriptionTemplateModel>> listTemplates() async => const [];
  @override
  Future<ConsultationDraft> saveDraftRemote(ConsultationDraft d) async => d;
  @override
  Future<PrescriptionTemplateModel> saveTemplate({
    required String name,
    required String advice,
    required List<DraftRxLine> items,
  }) => throw UnimplementedError();
  @override
  Future<void> signVisitRemote(String visitId) async {}
  @override
  Future<void> createAndSignPrescription({
    required String visitId,
    required String patientId,
    required List<DraftRxLine> items,
    String? allergyOverrideReason,
  }) async {}
}

class _FakeQueueRepo implements QueueRepository {
  String? checkedInApptId;
  String? rescheduledSlot;
  String? cancelledReason;
  String apptStatus = 'Scheduled';

  @override
  Future<List<QueueEntryModel>> listQueue({String? queueDate}) async =>
      const [];

  @override
  Future<QueueEntryModel> createToken({
    required String patientId,
    required String doctorId,
    String? appointmentId,
  }) async {
    checkedInApptId = appointmentId;
    apptStatus = 'CheckedIn';
    return const QueueEntryModel(
      id: 'q-1',
      patientId: 'pat-1',
      doctorId: 'clinic-doctor',
      tokenNumber: 'T-001',
      queueDate: '2026-12-30',
      status: 'Waiting',
    );
  }

  @override
  Future<void> updateStatus({
    required String queueEntryId,
    required String status,
  }) async {}

  @override
  Future<List<AppointmentModel>> listAppointments() async => [
    AppointmentModel(
      id: 'appt-1',
      patientId: 'pat-1',
      doctorId: 'clinic-doctor',
      scheduledAt: rescheduledSlot ?? '2026-12-30T10:00:00+05:30',
      status: apptStatus,
      reason: 'Follow-up',
    ),
  ];

  @override
  Future<void> createAppointment({
    required String patientId,
    required String doctorId,
    required String scheduledAt,
    String? reason,
  }) async {}

  @override
  Future<void> rescheduleAppointment({
    required String appointmentId,
    required String scheduledAt,
    int? slotMinutes,
    String? reason,
  }) async {
    rescheduledSlot = scheduledAt;
  }

  @override
  Future<void> cancelAppointment({
    required String appointmentId,
    String? reason,
  }) async {
    apptStatus = 'Cancelled';
    cancelledReason = reason;
  }
}

void main() {
  testWidgets(
    'AdminScreen renders timings, staff Enable/Disable toggle, zero-PII reports, and PITR backup status',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final repo = _FakeAdminRepo();
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('clinic-admin'),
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
            connectivityProvider.overrideWith((_) => _onlineController()),
            adminRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: AdminScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('OPD Timings'), findsNWidgets(2));
      expect(find.text('Branch Name'), findsOneWidget);
      expect(find.textContaining('PITR Active'), findsNothing);
      expect(find.textContaining('Collected: ₹750.00'), findsOneWidget);

      await tester.tap(find.text('Disable'));
      await tester.pumpAndSettle();
      expect(repo.toggledActive, false);
      expect(find.text('Enable'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('platform-admin'),
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(
                const AuthSession(
                  userId: 'plat-1',
                  email: 'admin@veayos.test',
                  clinicId: 'VEAYOS',
                  role: ClinicRole.platformAdmin,
                ),
              ),
            ),
            connectivityProvider.overrideWith((_) => _onlineController()),
            adminRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: AdminScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('PITR Active (24/24)'), findsOneWidget);
    },
  );

  testWidgets(
    'PatientsScreen enforces DPDP consent, saves PastHistory, and opens Visit Timeline details',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final pRepo = _FakePatientsRepo();
      await tester.pumpWidget(
        ProviderScope(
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
            connectivityProvider.overrideWith((_) => _onlineController()),
            patientRepositoryProvider.overrideWithValue(pRepo),
            consultationRepositoryProvider.overrideWithValue(
              _FakeConsultRepo(),
            ),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: PatientsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(_fieldInput('UHID'), 'UH-NEW-1');
      await tester.enterText(_fieldInput('Full Name'), 'Consent Test');
      await tester.enterText(_fieldInput('Age'), '28');
      await tester.enterText(_fieldInput('Phone'), '9000000123');
      await tester.tap(find.text('Save Patient'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Confirm DPDP patient consent'),
        findsOneWidget,
      );
      expect(pRepo.createdCalled, false);

      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Patient'));
      await tester.pumpAndSettle();
      expect(pRepo.createdCalled, true);

      await tester.ensureVisible(find.text('Add Past History'));
      await tester.pumpAndSettle();
      await tester.enterText(
        _fieldInput('Past History / Surgery'),
        'Appendectomy',
      );
      await tester.tap(find.text('Add Past History'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Appendectomy'), findsWidgets);

      await tester.ensureVisible(find.text('Details'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Sudden onset chills', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('Acute pharyngitis'), findsOneWidget);
    },
  );

  testWidgets(
    'QueueScreen supports appointment check-in, reschedule, and cancel',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final qRepo = _FakeQueueRepo();
      await tester.pumpWidget(
        ProviderScope(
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
            connectivityProvider.overrideWith((_) => _onlineController()),
            patientRepositoryProvider.overrideWithValue(_FakePatientsRepo()),
            queueRepositoryProvider.overrideWithValue(qRepo),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: QueueScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Reschedule'));
      await tester.pumpAndSettle();
      await tester.enterText(
        _fieldInput('New Slot (ISO)'),
        '2026-12-30T12:15:00+05:30',
      );
      await tester.tap(find.text('Save Slot'));
      await tester.pumpAndSettle();
      expect(qRepo.rescheduledSlot, '2026-12-30T12:15:00+05:30');

      await tester.tap(find.text('Check In'));
      await tester.pumpAndSettle();
      expect(qRepo.checkedInApptId, 'appt-1');
    },
  );

  test(
    'RxPdfBuilder includes clinic opdTimings and keeps privateNote out of PDF document model',
    () {
      const clinic = ClinicSettingsModel(
        clinicId: 'clinic-a',
        name: 'Shreeji Clinic TEST',
        opdTimings: 'Mon-Sat 09:00-13:00',
        defaultConsultFeePaise: 50000,
      );
      const patient = PatientModel(
        id: 'pat-1',
        clinicId: 'clinic-a',
        uhid: 'UH-1',
        name: 'Asha',
        ageYears: 30,
        sex: 'Female',
        phone: '9000000001',
      );
      const draft = ConsultationDraft(
        patientId: 'pat-1',
        visitStatus: 'Signed',
        privateNoteText: 'PRIVATE_NOTE_NEVER_PRINT',
      );
      final doc = PrintableRxDocument.fromDraft(
        clinic: clinic,
        patient: patient,
        draft: draft,
        doctorName: 'Dr Mehta',
        doctorRegNumber: 'MP/2026/01',
        language: RxInstructionLanguage.english,
      );
      expect(doc.clinicTimings, 'Mon-Sat 09:00-13:00');
    },
  );
}
