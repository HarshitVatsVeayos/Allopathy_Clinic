// File: test/onboarding_platform_admin_test.dart
// Purpose: Widget & flow tests for PlatformAdmin (Onboard, Presets CSV, Access), forced password reset, and Doctor first-login Welcome + Layout Picker.

import 'package:allopathy_veayos/core/network/amplify_service.dart';
import 'package:allopathy_veayos/features/admin/data/admin_repository.dart';
import 'package:allopathy_veayos/features/admin/data/onboarding_repository.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/admin/domain/onboarding_models.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:allopathy_veayos/features/queue/data/queue_repository.dart';
import 'package:allopathy_veayos/features/queue/domain/queue_models.dart';
import 'package:allopathy_veayos/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _ChallengeFakeAuthRepo
    implements AuthRepository, NewPasswordAuthRepository {
  _ChallengeFakeAuthRepo({
    this.session,
    this.requireNewPasswordOnFirstLogin = false,
  });

  AuthSession? session;
  final bool requireNewPasswordOnFirstLogin;
  String? updatedPassword;

  @override
  Future<AuthSession?> getCurrentSession() async => session;

  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async {
    if (requireNewPasswordOnFirstLogin && updatedPassword == null) {
      throw const NewPasswordRequiredException();
    }
    session = AuthSession(
      userId: 'u-live',
      email: email,
      clinicId: 'D-0001',
      role: ClinicRole.doctor,
    );
    return session!;
  }

  @override
  Future<AuthSession> completeNewPassword({required String newPassword}) async {
    updatedPassword = newPassword;
    session = const AuthSession(
      userId: 'u-live',
      email: 'doc1@clinic.test',
      clinicId: 'D-0001',
      role: ClinicRole.doctor,
    );
    return session!;
  }

  @override
  Future<void> signOut() async {
    session = null;
  }
}

class _FakeOnboardingRepo implements OnboardingRepository {
  int suggestCalls = 0;
  int onboardCalls = 0;
  int resendCalls = 0;
  int publishCalls = 0;
  int accessCalls = 0;
  int recoverCalls = 0;
  String? lastPublishedCsv;
  String? lastRecoverReason;
  bool doctorHasSeenWelcome = false;
  String doctorLayout = 'practice_overview';
  String doctorQueueMode = 'ReceptionLed';

  final List<ProvisionedWorkspaceModel> workspaces = [
    const ProvisionedWorkspaceModel(
      clinicId: 'D-0001',
      clinicName: 'Rao Care Clinic',
      doctorStaffId: 'st-doc-1',
      doctorName: 'Dr. Ananya Rao',
      doctorEmail: 'ananya@raocare.test',
      doctorRegNumber: 'MH-1001',
      doctorQualification: 'MBBS, MD',
      module: 'Allopathy',
      queueOwnershipMode: 'ReceptionLed',
      billingStatus: 'Paid',
      isActive: true,
      cognitoStatus: 'FORCE_CHANGE_PASSWORD',
    ),
  ];

  @override
  Future<String> suggestClinicId() async {
    suggestCalls += 1;
    return 'D-${(workspaces.length + 1).toString().padLeft(4, '0')}';
  }

  @override
  Future<List<ProvisionedWorkspaceModel>> listProvisionedWorkspaces() async =>
      workspaces;

  @override
  Future<OnboardClinicResult> onboardClinicDoctor({
    required String clinicId,
    required String doctorName,
    required String clinicName,
    required String email,
    required String phone,
    required String regNumber,
    required String qualification,
    required String address,
    required String queueOwnershipMode,
    required String onboardingKey,
    bool inventoryEnabled = false,
  }) async {
    onboardCalls += 1;
    final ws = ProvisionedWorkspaceModel(
      clinicId: clinicId,
      clinicName: clinicName,
      doctorStaffId: 'st-${workspaces.length + 1}',
      doctorName: doctorName,
      doctorEmail: email,
      doctorRegNumber: regNumber,
      doctorQualification: qualification,
      phone: phone,
      address: address,
      module: 'Allopathy',
      queueOwnershipMode: queueOwnershipMode,
      billingStatus: 'Paid',
      isActive: true,
      cognitoStatus: 'FORCE_CHANGE_PASSWORD',
    );
    workspaces.add(ws);
    return OnboardClinicResult(workspace: ws);
  }

  @override
  Future<void> resendStaffInvitation(String staffId) async {
    resendCalls += 1;
  }

  @override
  Future<int> publishClinicPresets({
    required String clinicId,
    required String presetType,
    required String csvText,
  }) async {
    publishCalls += 1;
    lastPublishedCsv = csvText;
    return 2;
  }

  @override
  Future<ClinicPresetsModel> getClinicPresets() async =>
      const ClinicPresetsModel(
        diagnosisPresets: [
          PresetCodeNameItem(code: 'J00', name: 'Acute nasopharyngitis'),
        ],
      );

  @override
  Future<void> setClinicAccessStatus({
    required String clinicId,
    required String action,
    required String billingStatus,
    String? reason,
  }) async {
    accessCalls += 1;
  }

  @override
  Future<void> recoverDoctorLoginEmail({
    required String clinicId,
    required String newEmail,
    required String reason,
  }) async {
    recoverCalls += 1;
    lastRecoverReason = reason;
  }

  @override
  Future<DoctorOnboardingStateModel> getDoctorOnboardingState() async =>
      DoctorOnboardingStateModel(
        clinicId: 'D-0001',
        clinicName: 'Rao Care Clinic',
        module: 'Allopathy',
        queueOwnershipMode: doctorQueueMode,
        doctorName: 'Dr. Ananya Rao',
        hasSeenWelcome: doctorHasSeenWelcome,
        dashboardLayout: doctorLayout,
      );

  @override
  Future<DoctorOnboardingStateModel> completeDoctorWelcomeFlow(
    String dashboardLayout,
  ) async {
    doctorHasSeenWelcome = true;
    doctorLayout = dashboardLayout;
    return getDoctorOnboardingState();
  }

  @override
  Future<String> setClinicQueueMode(
    String queueOwnershipMode, {
    String? clinicId,
  }) async {
    doctorQueueMode = queueOwnershipMode;
    return queueOwnershipMode;
  }

  @override
  Future<PrintableFinalisedBundleModel> listPrintableFinalisedItems() async =>
      const PrintableFinalisedBundleModel();

  @override
  Future<void> recordPrintAuditEvent({
    required String resourceType,
    required String resourceId,
    String? actionDetail,
  }) async {}

  @override
  Future<DoctorDashboardMetricsModel> getDoctorDashboardMetrics({
    String? period,
  }) async => DoctorDashboardMetricsModel(
    clinicId: 'D-0001',
    clinicName: 'Rao Care Clinic',
    dashboardLayout: doctorLayout,
    dashboardPeriod: period ?? 'Weekly',
    period: period ?? 'Weekly',
    todayIst: '2026-12-31',
    todayDistinctPatients: 1,
    totalPatients: 12,
    netRevenuePaise: 50000,
    buckets: const [
      DashboardBucketModel(
        label: 'Mon',
        fromDate: '2026-12-28',
        toDate: '2026-12-28',
        visitsCount: 4,
        netPaise: 50000,
      ),
      DashboardBucketModel(
        label: 'Thu',
        fromDate: '2026-12-31',
        toDate: '2026-12-31',
        visitsCount: 1,
        isPartial: true,
      ),
    ],
  );

  @override
  Future<void> setDoctorDashboardPreferences({
    String? dashboardLayout,
    String? dashboardPeriod,
  }) async {
    if (dashboardLayout != null) doctorLayout = dashboardLayout;
  }

  @override
  Future<bool> setClinicInventoryAccess({
    required String clinicId,
    required bool inventoryEnabled,
  }) async => inventoryEnabled;
}

class _FakeAdminRepo implements AdminRepository {
  @override
  Future<ClinicSettingsModel> getClinicSettings() async =>
      const ClinicSettingsModel(
        clinicId: 'VEAYOS',
        name: 'VEAYOS Platform',
        defaultConsultFeePaise: 50000,
      );

  @override
  Future<List<ClinicSettingsModel>> listAllClinics() async => const [];

  @override
  Future<ClinicSettingsModel> saveClinic({
    required String clinicId,
    required String name,
    required int defaultConsultFeePaise,
    int gstRatePct = 0,
    String? address,
    String? phone,
    String? letterheadText,
    String? opdTimings,
    String? gstin,
  }) async => getClinicSettings();

  @override
  Future<List<StaffModel>> listStaff({String? clinicId}) async => const [];

  @override
  Future<StaffModel> createStaff({
    required String clinicId,
    required String name,
    required String email,
    required String role,
    String? phone,
    String? regNumber,
    String? tempPassword,
  }) async => const StaffModel(
    id: 'st-new',
    clinicId: 'D-0001',
    name: 'Staff',
    email: 'staff@test.com',
    role: 'Receptionist',
    isActive: true,
  );

  @override
  Future<StaffModel> updateStaff({
    required String staffId,
    String? clinicId,
    String? name,
    String? phone,
    String? role,
    String? regNumber,
    bool? isActive,
  }) async => const StaffModel(
    id: 'st-new',
    clinicId: 'D-0001',
    name: 'Staff',
    email: 'staff@test.com',
    role: 'Receptionist',
    isActive: true,
  );

  @override
  Future<List<AuditLogModel>> listAuditLogs({String? clinicId}) async => const [
    AuditLogModel(
      id: 'aud-1',
      clinicId: 'D-0001',
      actorRole: 'PlatformAdmin',
      action: 'OnboardingCreated',
      resourceType: 'ClinicOnboarding',
      outcome: 'Allowed',
      summary: 'Onboarded D-0001 (Allopathy) for an***@raocare.test',
      timestamp: '2026-12-31T06:00:00Z',
    ),
  ];

  @override
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? fromDate,
    String? toDate,
  }) async => const ClinicReportModel();

  @override
  Future<BackupStatusModel> getBackupStatus() async => const BackupStatusModel(
    region: 'ap-south-1',
    pitrEnabledCount: 33,
    pitrTotalChecked: 33,
    allPitrEnabled: true,
  );

  @override
  Future<ClinicPermitsState> manageClinicPermit({
    required String action,
    String? permitId,
    String? permitName,
    String? permitNumber,
    String? expiresOn,
  }) async => const ClinicPermitsState();

  @override
  Future<void> saveDoctorProfileAndClinic({
    required String doctorName,
    required String clinicName,
    String? qualification,
    String? regNumber,
    String? address,
    String? city,
    String? state,
    String? pincode,
    String? phone,
    String? whatsapp,
  }) async {}
}

class _EmptyPatientsRepo implements PatientRepository {
  @override
  Future<List<PatientModel>> listPatients() async => const [];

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
  }) async => PatientModel(
    id: 'p1',
    clinicId: 'D-0001',
    uhid: uhid,
    name: name,
    ageYears: ageYears,
    sex: sex,
    phone: phone,
  );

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
  }) async => throw UnimplementedError();

  @override
  Future<void> addPastHistory({
    required String patientId,
    required String category,
    required String description,
    String? yearOrDate,
    String? notes,
  }) async {}

  @override
  Future<PatientClinicalHistory> getClinicalHistory(String patientId) async =>
      throw UnimplementedError();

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
}

class _EmptyQueueRepo implements QueueRepository {
  @override
  Future<List<QueueEntryModel>> listQueue({String? queueDate}) async =>
      const [];

  @override
  Future<QueueEntryModel> createToken({
    required String patientId,
    required String doctorId,
    String? appointmentId,
  }) async => throw UnimplementedError();

  @override
  Future<void> rescheduleAppointment({
    required String appointmentId,
    required String scheduledAt,
    int? slotMinutes,
    String? reason,
  }) async {}

  @override
  Future<void> cancelAppointment({
    required String appointmentId,
    String? reason,
  }) async {}

  @override
  Future<void> updateStatus({
    required String queueEntryId,
    required String status,
  }) async {}

  @override
  Future<List<AppointmentModel>> listAppointments() async => const [];

  @override
  Future<void> createAppointment({
    required String patientId,
    required String doctorId,
    required String scheduledAt,
    String? reason,
  }) async {}
}

void main() {
  testWidgets(
    'PlatformAdmin 3-tab workspace shows Onboard, Presets (no Atlas), and Access + Resend invitation',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final onbRepo = _FakeOnboardingRepo();
      final authRepo = _ChallengeFakeAuthRepo(
        session: const AuthSession(
          userId: 'pa-1',
          email: 'platform@veayos.test',
          clinicId: 'VEAYOS',
          role: ClinicRole.platformAdmin,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
            onboardingRepositoryProvider.overrideWithValue(onbRepo),
            adminRepositoryProvider.overrideWithValue(_FakeAdminRepo()),
          ],
          child: const VeayosApp(),
        ),
      );
      await tester.pumpAndSettle();

      // PlatformAdmin lands on /admin/onboard with all 3 nav items and real workspace names
      expect(find.text('Onboard doctor'), findsWidgets);
      expect(find.text('Presets'), findsWidgets);
      expect(find.text('Access'), findsWidgets);
      expect(find.text('Patients'), findsNothing);
      expect(find.text('Module: Allopathy'), findsOneWidget);
      expect(find.text('Rao Care Clinic · Dr. Ananya Rao'), findsOneWidget);
      expect(find.text('Resend invitation'), findsOneWidget);

      await tester.ensureVisible(find.text('Resend invitation'));
      await tester.tap(find.text('Resend invitation'));
      await tester.pumpAndSettle();
      expect(onbRepo.resendCalls, 1);

      // Navigate to Presets tab — confirm Diagnosis, Procedures, Medicines, ZERO Atlas
      await tester.tap(find.text('Presets').first);
      await tester.pumpAndSettle();
      expect(
        find.text('CLINIC CSV PRESETS (DIAGNOSIS · PROCEDURES · MEDICINES)'),
        findsOneWidget,
      );
      expect(find.text('Allopathy CSV Import'), findsOneWidget);
      expect(find.textContaining('Atlas'), findsNothing);
      expect(find.textContaining('ATLAS'), findsNothing);

      await tester.tap(find.text('Load TEST CSV Sample'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish Presets'));
      await tester.pumpAndSettle();
      expect(onbRepo.publishCalls, 1);

      // Navigate to Access tab — Suspend, Reactivate, Email recovery & Masked Audit
      await tester.tap(find.text('Access').first);
      await tester.pumpAndSettle();
      expect(find.text('Suspend & Sign Out All Sessions'), findsOneWidget);
      expect(
        find.text('EMERGENCY RECOVERY · CHANGE DOCTOR LOGIN EMAIL'),
        findsOneWidget,
      );
      expect(find.text('PITR 33/33'), findsOneWidget);

      await tester.tap(find.text('Suspend & Sign Out All Sessions'));
      await tester.pumpAndSettle();
      expect(onbRepo.accessCalls, 1);
    },
  );

  testWidgets(
    'Login handles NEW_PASSWORD_REQUIRED challenge and transitions into Set Permanent Password',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final onbRepo = _FakeOnboardingRepo()..doctorHasSeenWelcome = true;
      final authRepo = _ChallengeFakeAuthRepo(
        requireNewPasswordOnFirstLogin: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
            onboardingRepositoryProvider.overrideWithValue(onbRepo),
            patientRepositoryProvider.overrideWithValue(_EmptyPatientsRepo()),
            queueRepositoryProvider.overrideWithValue(_EmptyQueueRepo()),
          ],
          child: const VeayosApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), 'doc1@clinic.test');
      await tester.enterText(find.byType(TextField).at(1), 'TempPass123!');
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      expect(find.text('Set Permanent Password'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), 'NewStrongPass1!');
      await tester.enterText(find.byType(TextField).at(1), 'NewStrongPass1!');
      await tester.tap(find.text('Set Password & Continue'));
      await tester.pumpAndSettle();

      expect(authRepo.updatedPassword, 'NewStrongPass1!');
      expect(find.text('Set Permanent Password'), findsNothing);
    },
  );

  testWidgets(
    'Doctor first login shows Welcome to the VEAYOS Group once, then 6-layout picker, then Clinic workspace',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final onbRepo = _FakeOnboardingRepo()..doctorHasSeenWelcome = false;
      final authRepo = _ChallengeFakeAuthRepo(
        session: const AuthSession(
          userId: 'doc-1',
          email: 'ananya@raocare.test',
          clinicId: 'D-0001',
          role: ClinicRole.doctor,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
            onboardingRepositoryProvider.overrideWithValue(onbRepo),
            patientRepositoryProvider.overrideWithValue(_EmptyPatientsRepo()),
            queueRepositoryProvider.overrideWithValue(_EmptyQueueRepo()),
          ],
          child: const VeayosApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Welcome to the VEAYOS Group'), findsOneWidget);
      expect(find.text('Module: Allopathy'), findsOneWidget);

      await tester.tap(find.text('Choose Workspace Layout'));
      await tester.pumpAndSettle();

      for (final opt in kDashboardLayoutOptions) {
        expect(find.text(opt.title), findsOneWidget);
      }

      await tester.tap(find.text('Consult Focus'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter Clinic Workspace'));
      await tester.pumpAndSettle();

      expect(onbRepo.doctorHasSeenWelcome, true);
      expect(onbRepo.doctorLayout, 'consult_focus');
      expect(find.text('Welcome to the VEAYOS Group'), findsNothing);
      expect(find.text('Doctor Dashboard'), findsOneWidget);
      expect(find.text('Consult Focus · Rao Care Clinic'), findsOneWidget);
    },
  );
}
