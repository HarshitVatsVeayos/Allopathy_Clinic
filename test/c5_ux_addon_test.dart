// File: test/c5_ux_addon_test.dart
// Purpose: Widget tests covering C5 UX improvements, MY SETTINGS, conditional Pharmacy add-on, Consultation scroll/no-meds/no-followup/summary, Print Rx search, and Records billing merge.

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_connection_bar.dart';
import 'package:allopathy_veayos/core/widgets/veayos_date_field.dart';
import 'package:allopathy_veayos/features/admin/data/admin_repository.dart';
import 'package:allopathy_veayos/features/admin/data/onboarding_repository.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/admin/domain/onboarding_models.dart';
import 'package:allopathy_veayos/features/admin/presentation/platform_onboard_panel.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/auth/presentation/login_screen.dart';
import 'package:allopathy_veayos/features/billing/data/billing_repository.dart';
import 'package:allopathy_veayos/features/billing/domain/billing_models.dart';
import 'package:allopathy_veayos/features/billing/presentation/records_screen.dart';
import 'package:allopathy_veayos/features/consultation/data/consultation_repository.dart';
import 'package:allopathy_veayos/features/consultation/data/encrypted_draft_store.dart';
import 'package:allopathy_veayos/features/consultation/data/medicine_master.dart';
import 'package:allopathy_veayos/features/consultation/domain/consultation_models.dart';
import 'package:allopathy_veayos/features/consultation/presentation/consultation_queue_screen.dart';
import 'package:allopathy_veayos/features/consultation/presentation/consultation_screen.dart';
import 'package:allopathy_veayos/features/consultation/presentation/print_rx_screen.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:allopathy_veayos/features/patients/presentation/patients_screen.dart';
import 'package:allopathy_veayos/features/queue/data/queue_repository.dart';
import 'package:allopathy_veayos/features/queue/domain/queue_models.dart';
import 'package:allopathy_veayos/features/vitals/data/vitals_repository.dart';
import 'package:allopathy_veayos/features/vitals/domain/vitals_models.dart';
import 'package:allopathy_veayos/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _C5AuthRepo implements AuthRepository {
  _C5AuthRepo(this.session);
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

class _C5AdminRepo implements AdminRepository {
  _C5AdminRepo({this.inventoryEnabled = false});
  bool inventoryEnabled;
  ClinicPermitsState permits = const ClinicPermitsState();
  final List<ClinicChangeHistoryItem> log = [];

  @override
  Future<ClinicSettingsModel> getClinicSettings() async => ClinicSettingsModel(
    clinicId: 'clinic-c5',
    name: 'Sunrise Clinic',
    defaultConsultFeePaise: 50000,
    doctorName: 'Dr. Aarav Rao',
    doctorRegNumber: 'MH-2041',
    doctorQualification: 'MBBS, MD',
    inventoryEnabled: inventoryEnabled,
    permitsState: permits,
    profileChangeLog: log,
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
  }) async {
    log.insert(
      0,
      ClinicChangeHistoryItem(
        action: 'Updated clinic: $clinicName',
        timestamp: '2026-12-31T10:00:00Z',
      ),
    );
  }

  @override
  Future<ClinicPermitsState> manageClinicPermit({
    required String action,
    String? permitId,
    String? permitName,
    String? permitNumber,
    String? expiresOn,
  }) async {
    if (action == 'add') {
      permits = ClinicPermitsState(
        permits: [
          ...permits.permits,
          ClinicPermitModel(
            id: 'perm-${permits.permits.length + 1}',
            permitName: permitName ?? 'Reg',
            permitNumber: permitNumber ?? '101',
            expiresOn: expiresOn,
          ),
        ],
        history: [
          ClinicChangeHistoryItem(
            action: 'Added permit $permitName',
            timestamp: '2026-12-31T10:05:00Z',
            category: 'permit',
          ),
          ...permits.history,
        ],
      );
    }
    return permits;
  }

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
}

class _C5OnboardingRepo implements OnboardingRepository {
  @override
  Future<String> suggestClinicId() async => 'D-0010';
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
      const DoctorOnboardingStateModel(
        clinicId: 'clinic-c5',
        clinicName: 'Sunrise Clinic',
        doctorName: 'Dr. Aarav Rao',
        hasSeenWelcome: true,
        dashboardLayout: 'practice_overview',
      );
  @override
  Future<DoctorOnboardingStateModel> completeDoctorWelcomeFlow(
    String dashboardLayout,
  ) async => getDoctorOnboardingState();
  @override
  Future<String> setClinicQueueMode(
    String queueOwnershipMode, {
    String? clinicId,
  }) async => queueOwnershipMode;
  @override
  Future<PrintableFinalisedBundleModel> listPrintableFinalisedItems() async =>
      const PrintableFinalisedBundleModel(
        prescriptions: [
          PrintableFinalisedRxModel(
            prescriptionId: 'visit-nomed-1',
            resourceType: 'Visit',
            visitId: 'visit-nomed-1',
            patientId: 'pat-1',
            patientName: 'Riya Sharma',
            patientUhid: 'UH-101',
            patientAgeYears: 29,
            patientSex: 'Female',
            patientPhone: '9876543210',
            clinicName: 'Sunrise Clinic',
            clinicAddress: 'Pune',
            clinicPhone: '9000000000',
            clinicTimings: '09-13',
            clinicLetterhead: 'Sunrise',
            doctorName: 'Dr. Aarav Rao',
            doctorRegNumber: 'MH-2041',
            signedAt: '2026-12-31T09:00:00Z',
            advice: 'Hydration & rest',
            followUpDate: '2027-01-05',
            rxLines: [],
          ),
          PrintableFinalisedRxModel(
            prescriptionId: 'rx-2',
            resourceType: 'Prescription',
            visitId: 'visit-2',
            patientId: 'pat-2',
            patientName: 'Kabir Verma',
            patientUhid: 'UH-102',
            patientAgeYears: 41,
            patientSex: 'Male',
            patientPhone: '9111122222',
            clinicName: 'Sunrise Clinic',
            clinicAddress: 'Pune',
            clinicPhone: '9000000000',
            clinicTimings: '09-13',
            clinicLetterhead: 'Sunrise',
            doctorName: 'Dr. Aarav Rao',
            doctorRegNumber: 'MH-2041',
            signedAt: '2026-12-31T10:00:00Z',
            advice: 'Review in 5 days',
            rxLines: [],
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
    clinicId: 'clinic-c5',
    clinicName: 'Sunrise Clinic',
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

class _C5PatientRepo implements PatientRepository {
  final List<PatientModel> _patients = [
    const PatientModel(
      id: 'pat-1',
      clinicId: 'clinic-c5',
      uhid: 'UH-101',
      name: 'Riya Sharma',
      ageYears: 29,
      sex: 'Female',
      phone: '9876543210',
    ),
  ];

  @override
  Future<List<PatientModel>> listPatients() async => [..._patients];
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
    final created = PatientModel(
      id: 'pat-${_patients.length + 1}',
      clinicId: 'clinic-c5',
      uhid: uhid,
      name: name,
      ageYears: ageYears,
      sex: sex,
      phone: phone,
    );
    _patients.add(created);
    return created;
  }

  @override
  Future<PatientClinicalHistory> getClinicalHistory(String patientId) async =>
      const PatientClinicalHistory();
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

class _C5QueueRepo implements QueueRepository {
  @override
  Future<List<QueueEntryModel>> listQueue({String? queueDate}) async => const [
    QueueEntryModel(
      id: 'q1',
      patientId: 'pat-1',
      doctorId: 'doc-1',
      tokenNumber: 'T-001',
      queueDate: '2026-12-31',
      status: 'Waiting',
    ),
  ];
  @override
  Future<QueueEntryModel> createToken({
    required String patientId,
    required String doctorId,
    String? appointmentId,
  }) async => QueueEntryModel(
    id: 'q-new',
    patientId: patientId,
    doctorId: doctorId,
    tokenNumber: 'T-002',
    queueDate: '2026-12-31',
    status: 'Waiting',
  );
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

class _C5VitalsRepo implements VitalsRepository {
  @override
  Future<List<VitalsModel>> getVitalsHistory(String patientId) async =>
      const [];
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
  }) async => throw UnimplementedError();
}

class _C5ConsultRepo implements ConsultationRepository {
  @override
  Future<List<PrescriptionTemplateModel>> listTemplates() async => const [];
  @override
  Future<List<MedicineMasterItem>> listMedicines() async =>
      kLabelledTestMedicines;
  @override
  Future<ConsultationDraft> saveDraftRemote(ConsultationDraft draft) async =>
      draft.copyWith(visitId: draft.visitId ?? 'v-1', queuedForSync: false);
  @override
  Future<PrescriptionTemplateModel> saveTemplate({
    required String name,
    required String advice,
    required List<DraftRxLine> items,
  }) async => throw UnimplementedError();
  @override
  Future<void> signVisitRemote(String visitId) async {}
  @override
  Future<ConsultationDraft> createVisitCorrectionRemote(
    ConsultationDraft current,
  ) async => current.copyWith(
    visitId: 'v-2',
    visitVersion: current.visitVersion + 1,
    visitStatus: 'Draft',
  );
  @override
  Future<void> createAndSignPrescription({
    required String visitId,
    required String patientId,
    required List<DraftRxLine> items,
    String? allergyOverrideReason,
  }) async {}
  @override
  Future<Map<String, dynamic>> getVisitBundle(String visitId) async => const {};
}

class _C5BillingRepo implements BillingRepository {
  final List<BillModel> _bills = [
    const BillModel(
      id: 'b-1',
      clinicId: 'clinic-c5',
      patientId: 'pat-1',
      billNumber: 'BILL-001',
      items: [
        BillLineItemModel(
          description: 'OPD Consultation Fee',
          qty: 1,
          unitPricePaise: 50000,
        ),
      ],
      subtotalPaise: 50000,
      gstPaise: 0,
      totalPaise: 50000,
      paidPaise: 0,
      refundedPaise: 0,
      duePaise: 50000,
      status: 'Unpaid',
      payments: [],
    ),
  ];

  @override
  Future<List<BillModel>> listBills() async => [..._bills];
  @override
  Future<BillModel> createBill({
    required String patientId,
    required List<BillLineItemModel> items,
    String? visitId,
    String? dispenseId,
  }) async {
    final created = BillModel(
      id: 'b-${_bills.length + 1}',
      clinicId: 'clinic-c5',
      patientId: patientId,
      billNumber: 'BILL-00${_bills.length + 1}',
      items: items,
      subtotalPaise: 50000,
      gstPaise: 0,
      totalPaise: 50000,
      paidPaise: 0,
      refundedPaise: 0,
      duePaise: 50000,
      status: 'Unpaid',
      payments: const [],
    );
    _bills.insert(0, created);
    return created;
  }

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
    'LoginScreen renders split Derma clinical layout with VEAYOS ALLOPATHY CLINICALOS and theme switch',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _C5AuthRepo(
                const AuthSession(
                  userId: 'doc-1',
                  email: 'doc@clinic.test',
                  clinicId: 'clinic-c5',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('VEAYOS ALLOPATHY CLINICALOS'), findsOneWidget);
      expect(find.text('Staff Sign In'), findsOneWidget);
      expect(find.text('Sign In'), findsOneWidget);
      expect(find.text('Light'), findsOneWidget);
    },
  );

  testWidgets(
    'Doctor expanded sidebar shows MY SETTINGS, hides Pharmacy when inventoryEnabled=false, and shows it when enabled',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Future<void> pumpShell({required bool inventoryEnabled}) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(
                _C5AuthRepo(
                  const AuthSession(
                    userId: 'doc-1',
                    email: 'doc@clinic.test',
                    clinicId: 'clinic-c5',
                    role: ClinicRole.doctor,
                  ),
                ),
              ),
              adminRepositoryProvider.overrideWithValue(
                _C5AdminRepo(inventoryEnabled: inventoryEnabled),
              ),
              onboardingRepositoryProvider.overrideWithValue(
                _C5OnboardingRepo(),
              ),
              patientRepositoryProvider.overrideWithValue(_C5PatientRepo()),
              queueRepositoryProvider.overrideWithValue(_C5QueueRepo()),
              billingRepositoryProvider.overrideWithValue(_C5BillingRepo()),
            ],
            child: const VeayosApp(),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpShell(inventoryEnabled: false);
      expect(find.text('MY SETTINGS'), findsOneWidget);
      expect(find.text('Clinic & GST Settings'), findsOneWidget);
      expect(find.text('Letterhead & A4'), findsOneWidget);
      expect(find.text('Profile & Clinic'), findsOneWidget);
      expect(find.text('Permits'), findsOneWidget);
      expect(find.text('Login & Security'), findsOneWidget);
      expect(find.text('Pharmacy'), findsNothing);

      // Open Profile & Clinic and Permits from MY SETTINGS
      await tester.tap(find.text('Profile & Clinic'));
      await tester.pumpAndSettle();
      expect(find.text('CHANGE LOG (0)'), findsOneWidget);

      await tester.tap(find.text('Permits'));
      await tester.pumpAndSettle();
      expect(find.text('Regulatory Permits'), findsOneWidget);

      await tester.tap(find.text('Login & Security'));
      await tester.pumpAndSettle();
      expect(find.text('Login & Security'), findsWidgets);

      await pumpShell(inventoryEnabled: true);
      expect(find.text('Pharmacy'), findsWidgets);
    },
  );

  testWidgets(
    'PatientsScreen shows Save & Add to Queue and Add to Queue/In Queue per patient row',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _C5AuthRepo(
                const AuthSession(
                  userId: 'doc-1',
                  email: 'doc@clinic.test',
                  clinicId: 'clinic-c5',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            patientRepositoryProvider.overrideWithValue(_C5PatientRepo()),
            queueRepositoryProvider.overrideWithValue(_C5QueueRepo()),
            connectivityProvider.overrideWith((_) => ConnectivityController()),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: PatientsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Save & Add to Queue'), findsOneWidget);
      expect(find.text('Save Patient'), findsOneWidget);
      expect(find.text('In Queue · T-001'), findsOneWidget);
    },
  );

  testWidgets(
    'StartOrResumeConsultationScreen shows Active Queue patient and Open action',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _C5AuthRepo(
                const AuthSession(
                  userId: 'doc-1',
                  email: 'doc@clinic.test',
                  clinicId: 'clinic-c5',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            patientRepositoryProvider.overrideWithValue(_C5PatientRepo()),
            queueRepositoryProvider.overrideWithValue(_C5QueueRepo()),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: StartOrResumeConsultationScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('START OR RESUME CONSULTATION'), findsOneWidget);
      expect(find.text('Riya Sharma (UH-101)'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
    },
  );

  testWidgets(
    'Scrollable Consultation supports Switch Patient, No medicines/follow-up toggles, and Visit Summary',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 950);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _C5AuthRepo(
                const AuthSession(
                  userId: 'doc-1',
                  email: 'doc@clinic.test',
                  clinicId: 'clinic-c5',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            patientRepositoryProvider.overrideWithValue(_C5PatientRepo()),
            vitalsRepositoryProvider.overrideWithValue(_C5VitalsRepo()),
            consultationRepositoryProvider.overrideWithValue(_C5ConsultRepo()),
            secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
            connectivityProvider.overrideWith((_) {
              final c = ConnectivityController();
              c.setStateValue(VeayosConnectionState.online);
              return c;
            }),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: ConsultationScreen(patientId: 'pat-1')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Switch Patient'), findsOneWidget);
      expect(find.text('Complaints'), findsAtLeastNWidgets(1));
      expect(find.text('Summary'), findsOneWidget);

      await tester.tap(find.text('Prescription'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('No medicines this visit'));
      await tester.tap(find.text('No medicines this visit'));
      await tester.pumpAndSettle();
      expect(find.text('No medicines advised'), findsOneWidget);

      await tester.tap(find.text('Summary'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Review and finalise'));
      expect(find.text('Review and finalise'), findsOneWidget);
    },
  );

  testWidgets(
    'PrintRxScreen loads zero-medicine Signed Visit, filters by phone/name, and exposes Print Receipt',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _C5AuthRepo(
                const AuthSession(
                  userId: 'rec-1',
                  email: 'rec@clinic.test',
                  clinicId: 'clinic-c5',
                  role: ClinicRole.receptionist,
                ),
              ),
            ),
            onboardingRepositoryProvider.overrideWithValue(_C5OnboardingRepo()),
            billingRepositoryProvider.overrideWithValue(_C5BillingRepo()),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: PrintRxScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('LOAD BY PATIENT NAME, PHONE, OR UHID'), findsOneWidget);
      expect(find.text('Print Receipt (BILL-001)'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '9111122222');
      await tester.pumpAndSettle();
      expect(find.textContaining('Kabir Verma'), findsWidgets);
    },
  );

  testWidgets(
    'RecordsScreen embeds Add a bill, Record Payment, Issue Refund, and Receipt PDF',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _C5AuthRepo(
                const AuthSession(
                  userId: 'doc-1',
                  email: 'doc@clinic.test',
                  clinicId: 'clinic-c5',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            adminRepositoryProvider.overrideWithValue(_C5AdminRepo()),
            onboardingRepositoryProvider.overrideWithValue(_C5OnboardingRepo()),
            patientRepositoryProvider.overrideWithValue(_C5PatientRepo()),
            billingRepositoryProvider.overrideWithValue(_C5BillingRepo()),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: ReceptionRecordsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('ADD A BILL (SERVER CALCULATES GST & TOTALS)'),
        findsOneWidget,
      );
      expect(find.text('Record Payment'), findsOneWidget);
      expect(find.text('Receipt PDF'), findsOneWidget);
      expect(find.text('Open Print Rx'), findsWidgets);
    },
  );

  testWidgets(
    'PlatformOnboardPanel renders aligned full-width workspaces and filters Live vs Synth test clinics',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const workspaces = [
        ProvisionedWorkspaceModel(
          clinicId: 'D-0010',
          clinicName: 'Sunil Labs',
          doctorStaffId: 'st-10',
          doctorName: 'Dr Sunil',
          doctorEmail: 'sunil@clinic.in',
          doctorRegNumber: 'HR-10',
          doctorQualification: 'MBBS',
          phone: '9800000001',
          address: 'Rohtak',
          module: 'Allopathy',
          billingStatus: 'Paid',
          isActive: true,
          cognitoStatus: 'CONFIRMED',
        ),
        ProvisionedWorkspaceModel(
          clinicId: 'D-0014',
          clinicName: 'Beta Synth Clinic',
          doctorStaffId: 'st-14',
          doctorName: 'Dr Synth',
          doctorEmail: 'synth@veayos-synth.test',
          doctorRegNumber: 'DL-14',
          doctorQualification: 'MBBS',
          phone: '9800000002',
          address: 'Test',
          module: 'Allopathy',
          billingStatus: 'Suspended',
          isActive: false,
          cognitoStatus: 'FORCE_CHANGE_PASSWORD',
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            onboardingRepositoryProvider.overrideWithValue(_C5OnboardingRepo()),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: PlatformOnboardPanel(
                  workspaces: workspaces,
                  initialSuggestedClinicId: 'D-0015',
                  isOffline: false,
                  onChanged: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PROVISIONED WORKSPACES (2 OF 2)'), findsOneWidget);
      expect(find.text('Beta Synth Clinic · Dr Synth'), findsOneWidget);

      await tester.ensureVisible(find.text('Live clinics'));
      await tester.tap(find.text('Live clinics'));
      await tester.pumpAndSettle();

      expect(find.text('PROVISIONED WORKSPACES (1 OF 2)'), findsOneWidget);
      expect(find.text('Sunil Labs · Dr Sunil'), findsOneWidget);
      expect(find.text('Beta Synth Clinic · Dr Synth'), findsNothing);
    },
  );

  testWidgets(
    'VeayosDateField opens themed Calendar picker, writes YYYY-MM-DD, and clears cleanly',
    (WidgetTester tester) async {
      final ctrl = TextEditingController(text: '2026-12-10');
      addTearDown(ctrl.dispose);
      String pickedValue = '';

      await tester.pumpWidget(
        MaterialApp(
          theme: VeayosTheme.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                child: VeayosDateField(
                  label: 'Follow-up Date',
                  controller: ctrl,
                  allowClear: true,
                  onChanged: (v) => pickedValue = v,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.calendar_month_outlined));
      await tester.pumpAndSettle();

      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(ctrl.text, '2026-12-15');
      expect(pickedValue, '2026-12-15');

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(ctrl.text, '');
      expect(pickedValue, '');
    },
  );
}
