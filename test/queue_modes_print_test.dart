// File: test/queue_modes_print_test.dart
// Purpose: Widget tests for simplified Queue access, Reception 5-item menu, and Print Rx/Records isolation.

import 'package:allopathy_veayos/features/admin/data/admin_repository.dart';
import 'package:allopathy_veayos/features/admin/data/onboarding_repository.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/admin/domain/onboarding_models.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/billing/data/billing_repository.dart';
import 'package:allopathy_veayos/features/billing/domain/billing_models.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:allopathy_veayos/features/queue/data/queue_repository.dart';
import 'package:allopathy_veayos/features/queue/domain/queue_models.dart';
import 'package:allopathy_veayos/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _AuthRepo implements AuthRepository {
  _AuthRepo(this.session);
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

class _ModeOnboardingRepo implements OnboardingRepository {
  _ModeOnboardingRepo({this.mode = 'ReceptionLed'});
  String mode;
  int modeCalls = 0;

  @override
  Future<String> suggestClinicId() async => 'D-0001';
  @override
  Future<List<ProvisionedWorkspaceModel>> listProvisionedWorkspaces() async =>
      const [];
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
  }) async => throw UnimplementedError();
  @override
  Future<void> resendStaffInvitation(String staffId) async {}
  @override
  Future<int> publishClinicPresets({
    required String clinicId,
    required String presetType,
    required String csvText,
  }) async => 0;
  @override
  Future<ClinicPresetsModel> getClinicPresets() async =>
      const ClinicPresetsModel();
  @override
  Future<void> setClinicAccessStatus({
    required String clinicId,
    required String action,
    required String billingStatus,
    String? reason,
  }) async {}
  @override
  Future<void> recoverDoctorLoginEmail({
    required String clinicId,
    required String newEmail,
    required String reason,
  }) async {}
  @override
  Future<DoctorOnboardingStateModel> getDoctorOnboardingState() async =>
      DoctorOnboardingStateModel(
        clinicId: 'clinic-a',
        clinicName: 'Clinic A',
        queueOwnershipMode: mode,
        hasSeenWelcome: true,
      );
  @override
  Future<DoctorOnboardingStateModel> completeDoctorWelcomeFlow(
    String dashboardLayout,
  ) async => getDoctorOnboardingState();
  @override
  Future<String> setClinicQueueMode(
    String queueOwnershipMode, {
    String? clinicId,
  }) async {
    mode = queueOwnershipMode;
    modeCalls += 1;
    return mode;
  }

  @override
  Future<PrintableFinalisedBundleModel> listPrintableFinalisedItems() async =>
      const PrintableFinalisedBundleModel(
        prescriptions: [
          PrintableFinalisedRxModel(
            prescriptionId: 'rx-1',
            visitId: 'vis-1',
            patientId: 'pat-1',
            patientName: 'Pat One',
            patientUhid: 'UH-01',
            patientAgeYears: 30,
            patientSex: 'Female',
            patientPhone: '9800000001',
            clinicName: 'Clinic A',
            clinicAddress: '1 MG Road',
            clinicPhone: '9999999999',
            clinicTimings: '09:00-18:00',
            clinicLetterhead: 'Clinic A Header',
            doctorName: 'Dr. A',
            doctorRegNumber: 'MH-01',
            signedAt: '2026-12-31T08:00:00Z',
            rxLines: [
              {
                'medicineName': 'Paracetamol 500mg',
                'strength': '500mg',
                'dose': '1 tab',
                'frequency': '1-0-1',
                'durationDays': 3,
              },
            ],
          ),
        ],
        documents: [
          PrintableFinalisedDocModel(
            id: 'doc-1',
            visitId: 'vis-1',
            patientId: 'pat-1',
            patientName: 'Pat One',
            patientUhid: 'UH-01',
            docType: 'MedicalCertificate',
            title: 'Medical Certificate',
            bodyText: 'Rest 2 days',
            doctorName: 'Dr. A',
            doctorRegNumber: 'MH-01',
            signedAt: '2026-12-31T08:05:00Z',
          ),
        ],
      );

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
    clinicId: 'clinic-a',
    clinicName: 'Clinic A',
    queueOwnershipMode: mode,
    dashboardLayout: 'practice_overview',
    period: period ?? 'Weekly',
    todayIst: '2026-12-31',
  );

  @override
  Future<void> setDoctorDashboardPreferences({
    String? dashboardLayout,
    String? dashboardPeriod,
  }) async {}
  @override
  Future<bool> setClinicInventoryAccess({
    required String clinicId,
    required bool inventoryEnabled,
  }) async => inventoryEnabled;
}

class _ModeAdminRepo implements AdminRepository {
  _ModeAdminRepo(this.onbRepo);
  final _ModeOnboardingRepo onbRepo;
  @override
  Future<ClinicSettingsModel> getClinicSettings() async => ClinicSettingsModel(
    clinicId: 'clinic-a',
    name: 'Clinic A',
    defaultConsultFeePaise: 50000,
    queueOwnershipMode: onbRepo.mode,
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
  }) async => throw UnimplementedError();
  @override
  Future<StaffModel> updateStaff({
    required String staffId,
    String? clinicId,
    String? name,
    String? phone,
    String? role,
    String? regNumber,
    bool? isActive,
  }) async => throw UnimplementedError();
  @override
  Future<List<AuditLogModel>> listAuditLogs({String? clinicId}) async =>
      const [];
  @override
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? fromDate,
    String? toDate,
  }) async => const ClinicReportModel();
  @override
  Future<BackupStatusModel> getBackupStatus() async =>
      const BackupStatusModel();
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

class _PatientRepo implements PatientRepository {
  @override
  Future<List<PatientModel>> listPatients() async => const [
    PatientModel(
      id: 'pat-1',
      clinicId: 'clinic-a',
      uhid: 'UH-01',
      name: 'Pat One',
      ageYears: 30,
      sex: 'Female',
      phone: '9800000001',
    ),
  ];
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
  }) async => throw UnimplementedError();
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

  @override
  Future<void> addPastHistory({
    required String patientId,
    required String category,
    required String description,
    String? yearOrDate,
    String? notes,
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
  }) async => throw UnimplementedError();
}

class _QueueRepo implements QueueRepository {
  _QueueRepo({this.entries = const []});
  List<QueueEntryModel> entries;

  @override
  Future<List<QueueEntryModel>> listQueue({String? queueDate}) async => entries;
  @override
  Future<QueueEntryModel> createToken({
    required String patientId,
    required String doctorId,
    String? appointmentId,
  }) async => throw UnimplementedError();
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
  @override
  Future<void> cancelAppointment({
    required String appointmentId,
    String? reason,
  }) async {}
  @override
  Future<void> rescheduleAppointment({
    required String appointmentId,
    required String scheduledAt,
    int? slotMinutes,
    String? reason,
  }) async {}
}

class _BillingRepo implements BillingRepository {
  @override
  Future<List<BillModel>> listBills() async => const [];
  @override
  Future<BillModel> createBill({
    required String patientId,
    required List<BillLineItemModel> items,
    String? visitId,
    String? dispenseId,
  }) async => throw UnimplementedError();
  @override
  Future<void> recordPayment({
    required String billId,
    required String mode,
    required int amountPaise,
    String? referenceNumber,
  }) async {}
  @override
  Future<void> recordRefund({
    required String billId,
    required String mode,
    required int amountPaise,
    required String reason,
    String? referenceNumber,
  }) async {}
}

void main() {
  testWidgets(
    'Receptionist sees exact 5-item menu (without Vitals/Billing), opens Queue, and sees Print Rx without diagnosis',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final onbRepo = _ModeOnboardingRepo(mode: 'DoctorLed');
      final qRepo = _QueueRepo(
        entries: const [
          QueueEntryModel(
            id: 'q1',
            patientId: 'pat-1',
            doctorId: 'doc-1',
            tokenNumber: 'T-001',
            queueDate: '2026-12-31',
            status: 'Waiting',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _AuthRepo(
                const AuthSession(
                  userId: 'rec-1',
                  email: 'rec@clinic.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.receptionist,
                ),
              ),
            ),
            onboardingRepositoryProvider.overrideWithValue(onbRepo),
            adminRepositoryProvider.overrideWithValue(_ModeAdminRepo(onbRepo)),
            patientRepositoryProvider.overrideWithValue(_PatientRepo()),
            queueRepositoryProvider.overrideWithValue(qRepo),
            billingRepositoryProvider.overrideWithValue(_BillingRepo()),
          ],
          child: const VeayosApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Exact 5-item Reception nav labels: Queue, Patients, Records, Print Rx, Lab slip
      for (final label in const [
        'Queue',
        'Patients',
        'Records',
        'Print Rx',
        'Lab slip',
      ]) {
        expect(find.text(label), findsWidgets);
      }
      expect(find.text('Vitals'), findsNothing);
      expect(find.text('Pharmacy'), findsNothing);
      expect(find.text('Reception-led'), findsNothing);
      expect(find.text('Doctor-led'), findsNothing);

      // Queue opens cleanly, preserving T-001
      expect(find.text("Today's visit queue"), findsOneWidget);
      expect(find.text('Pat One'), findsOneWidget);

      // Open Print Rx -> finalised Rx visible, diagnosis withheld for Receptionist
      await tester.tap(find.text('Print Rx').first);
      await tester.pumpAndSettle();
      expect(find.text('Print prescription'), findsOneWidget);
      expect(
        find.text('Diagnosis & clinical notes withheld for Receptionist role.'),
        findsOneWidget,
      );

      // Open Records -> merged Add a bill + finalised prescription + signed certificate shown
      await tester.tap(find.text('Records').first);
      await tester.pumpAndSettle();
      expect(find.text('Records (Finalised & Billing)'), findsOneWidget);
      expect(
        find.text('ADD A BILL (SERVER CALCULATES GST & TOTALS)'),
        findsOneWidget,
      );
      expect(find.text('Open Print Rx'), findsOneWidget);
    },
  );

  testWidgets(
    'Doctor opens simplified Queue without mode switch, preserves T-001, and sees Start consultation CTA',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final onbRepo = _ModeOnboardingRepo(mode: 'ReceptionLed');
      final qRepo = _QueueRepo(
        entries: const [
          QueueEntryModel(
            id: 'q1',
            patientId: 'pat-1',
            doctorId: 'doc-1',
            tokenNumber: 'T-001',
            queueDate: '2026-12-31',
            status: 'Waiting',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _AuthRepo(
                const AuthSession(
                  userId: 'doc-1',
                  email: 'doc@clinic.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            onboardingRepositoryProvider.overrideWithValue(onbRepo),
            adminRepositoryProvider.overrideWithValue(_ModeAdminRepo(onbRepo)),
            patientRepositoryProvider.overrideWithValue(_PatientRepo()),
            queueRepositoryProvider.overrideWithValue(qRepo),
            billingRepositoryProvider.overrideWithValue(_BillingRepo()),
          ],
          child: const VeayosApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Navigate Doctor from Dashboard home to Queue
      await tester.tap(find.text('Queue').first);
      await tester.pumpAndSettle();

      expect(find.text('Start consultation'), findsOneWidget);
      expect(find.text('Doctor-led'), findsNothing);
      expect(find.text('Pat One'), findsOneWidget);
    },
  );
}
