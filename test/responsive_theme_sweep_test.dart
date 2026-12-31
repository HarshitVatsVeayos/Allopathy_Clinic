// File: test/responsive_theme_sweep_test.dart
// Purpose: Automated layout & theme matrix verifying Light + Dark themes at 1440px, 1366px, and 390px phone width with zero overflows across primary screens.

import 'dart:typed_data';

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/router/app_shell.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_connection_bar.dart';
import 'package:allopathy_veayos/features/admin/data/admin_repository.dart';
import 'package:allopathy_veayos/features/admin/data/letterhead_repository.dart';
import 'package:allopathy_veayos/features/admin/data/onboarding_repository.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/admin/domain/letterhead_models.dart';
import 'package:allopathy_veayos/features/admin/domain/onboarding_models.dart';
import 'package:allopathy_veayos/features/admin/presentation/clinic_settings_screens.dart';
import 'package:allopathy_veayos/features/admin/presentation/letterhead_screen.dart';
import 'package:allopathy_veayos/features/admin/presentation/platform_admin_screen.dart';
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
import 'package:allopathy_veayos/features/consultation/presentation/consultation_ai_rail.dart';
import 'package:allopathy_veayos/features/consultation/presentation/consultation_screen.dart';
import 'package:allopathy_veayos/features/consultation/presentation/print_rx_screen.dart';
import 'package:allopathy_veayos/features/dashboard/presentation/doctor_dashboard_screen.dart';
import 'package:allopathy_veayos/features/lab/data/lab_repository.dart';
import 'package:allopathy_veayos/features/lab/domain/lab_models.dart';
import 'package:allopathy_veayos/features/lab/domain/lab_partner_models.dart';
import 'package:allopathy_veayos/features/lab/presentation/lab_screen.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:allopathy_veayos/features/patients/presentation/patients_screen.dart';
import 'package:allopathy_veayos/features/pharmacy/data/pharmacy_repository.dart';
import 'package:allopathy_veayos/features/pharmacy/data/purchase_repository.dart';
import 'package:allopathy_veayos/features/pharmacy/domain/pharmacy_models.dart';
import 'package:allopathy_veayos/features/pharmacy/domain/purchase_models.dart';
import 'package:allopathy_veayos/features/pharmacy/presentation/pharmacy_screen.dart';
import 'package:allopathy_veayos/features/queue/data/queue_repository.dart';
import 'package:allopathy_veayos/features/queue/domain/queue_models.dart';
import 'package:allopathy_veayos/features/queue/presentation/queue_screen.dart';
import 'package:allopathy_veayos/features/vitals/data/vitals_repository.dart';
import 'package:allopathy_veayos/features/vitals/domain/vitals_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _SweepAuthRepo implements AuthRepository {
  _SweepAuthRepo(this.session);
  final AuthSession? session;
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

class _SweepAdminRepo implements AdminRepository {
  @override
  Future<ClinicSettingsModel> getClinicSettings() async =>
      const ClinicSettingsModel(
        clinicId: 'clinic-a',
        name: 'Test Clinic A',
        defaultConsultFeePaise: 50000,
        gstRatePct: 5,
        gstin: '27TEST0001A1Z5',
        doctorName: 'Dr. Aarav Rao',
        doctorRegNumber: 'MH-2041',
        inventoryEnabled: true,
      );
  @override
  Future<List<ClinicSettingsModel>> listAllClinics() async => [
    await getClinicSettings(),
  ];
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
  Future<List<AuditLogModel>> listAuditLogs({String? clinicId}) async => const [
    AuditLogModel(
      id: 'a-1',
      clinicId: 'clinic-a',
      actorRole: 'Doctor',
      action: 'signVisit',
      resourceType: 'Visit',
      outcome: 'Allowed',
      summary: 'Signed visit v1',
      timestamp: '2026-12-31T10:00:00Z',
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
    pitrEnabledCount: 25,
    pitrTotalChecked: 25,
    allPitrEnabled: true,
  );
}

class _SweepOnboardingRepo implements OnboardingRepository {
  @override
  Future<String> suggestClinicId() async => 'D-0015';
  @override
  Future<List<ProvisionedWorkspaceModel>> listProvisionedWorkspaces() async =>
      const [
        ProvisionedWorkspaceModel(
          clinicId: 'D-0010',
          clinicName: 'Sunrise Care',
          doctorStaffId: 'st-1',
          doctorName: 'Dr. Aarav Rao',
          doctorEmail: 'doctor@clinic-a.veayos.test',
          doctorRegNumber: 'MH-2041',
          doctorQualification: 'MBBS',
          phone: '9000000001',
          address: 'Pune',
          module: 'Allopathy',
          billingStatus: 'Paid',
          isActive: true,
          cognitoStatus: 'CONFIRMED',
        ),
      ];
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
  }) async => 1;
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
        clinicId: 'clinic-a',
        clinicName: 'Test Clinic A',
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
    clinicId: 'clinic-a',
    clinicName: 'Test Clinic A',
    period: period ?? 'Weekly',
    todayIst: '2026-12-31',
    todayDistinctPatients: 3,
    totalPatients: 24,
    netRevenuePaise: 150000,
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

class _SweepPatientRepo implements PatientRepository {
  @override
  Future<List<PatientModel>> listPatients() async => const [
    PatientModel(
      id: 'pat-1',
      clinicId: 'clinic-a',
      uhid: 'UH-1',
      name: 'Riya Sharma',
      ageYears: 30,
      sex: 'Female',
      phone: '9000000001',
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
      const PatientClinicalHistory(
        allergies: [
          AllergyModel(
            id: 'al-1',
            allergen: 'Penicillin',
            type: 'Drug',
            severity: 'Severe',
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

class _SweepQueueRepo implements QueueRepository {
  @override
  Future<List<QueueEntryModel>> listQueue({String? queueDate}) async => const [
    QueueEntryModel(
      id: 'q-1',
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

class _SweepVitalsRepo implements VitalsRepository {
  @override
  Future<List<VitalsModel>> getVitalsHistory(String patientId) async => const [
    VitalsModel(
      id: 'v-1',
      patientId: 'pat-1',
      recordedAt: '2026-12-31T08:00:00Z',
      bpSystolic: 120,
      bpDiastolic: 80,
      pulseBpm: 76,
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
  }) async => throw UnimplementedError();
}

class _SweepConsultRepo implements ConsultationRepository {
  @override
  Future<List<PrescriptionTemplateModel>> listTemplates() async => const [];
  @override
  Future<List<MedicineMasterItem>> listMedicines() async =>
      kLabelledTestMedicines;
  @override
  Future<ConsultationDraft> saveDraftRemote(ConsultationDraft draft) async =>
      draft;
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
  ) async => current;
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

class _SweepBillingRepo implements BillingRepository {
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

class _SweepLabRepo implements LabRepository {
  @override
  Future<List<LabOrderModel>> listOrders({String? patientId}) async => const [];
  @override
  Future<LabOrderModel> createOrder({
    required String patientId,
    String? visitId,
    required String testName,
    String category = 'Pathology',
    String priority = 'Routine',
    String? notes,
  }) async => throw UnimplementedError();
  @override
  Future<LabOrderModel> updateOrderStatus({
    required String labOrderId,
    required LabOrderStatus status,
  }) async => throw UnimplementedError();
  @override
  Future<LabUploadTicket> getReportUploadUrl({
    required String labOrderId,
    required String fileName,
    required String contentType,
    required int byteSize,
  }) async => throw UnimplementedError();
  @override
  Future<void> uploadBytesToPresignedUrl({
    required String uploadUrl,
    required String contentType,
    required Uint8List bytes,
  }) async {}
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
  }) async => throw UnimplementedError();
  @override
  Future<List<LabResultModel>> listResults({String? patientId}) async =>
      const [];
  @override
  Future<String> getReportViewUrl(String labResultId) async => '';
  @override
  Future<Uint8List> downloadReportBytes(String viewUrl) async => Uint8List(0);
  @override
  Future<LabImportBatchSummary> importPartnerResults({
    required LabPartnerImportFormat format,
    required String rawPayload,
    String? partnerCode,
  }) async => throw UnimplementedError();
  @override
  Future<List<LabImportRowModel>> listLabImports({String? matchStatus}) async =>
      const [];
  @override
  Future<LabImportRowModel> resolveLabImport({
    required String importId,
    required String labOrderId,
  }) async => throw UnimplementedError();
  @override
  Future<LabImportRowModel> rejectLabImport({
    required String importId,
    String? reason,
  }) async => throw UnimplementedError();
}

class _SweepPharmacyRepo implements PharmacyRepository {
  @override
  Future<List<StockBatchModel>> listStockBatches({String? medicineId}) async =>
      const [];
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
  }) async => throw UnimplementedError();
  @override
  Future<StockBatchModel> adjustStockBatch({
    required String stockBatchId,
    required int delta,
    required String reason,
  }) async => throw UnimplementedError();
  @override
  Future<MedicineMasterItem> createClinicMedicine({
    required String genericName,
    required String brandName,
    required String drugClass,
    required String form,
    required String strength,
    required String unit,
  }) async => throw UnimplementedError();
  @override
  Future<List<MedicineMasterItem>> listClinicMedicines() async =>
      kLabelledTestMedicines;
  @override
  Future<List<DispenseQueueRxModel>> listDispenseQueue() async => const [];
  @override
  Future<DispenseRecordModel> dispensePrescription({
    required String prescriptionId,
    required List<DispenseLineRequestModel> items,
  }) async => throw UnimplementedError();
  @override
  Future<List<DispenseRecordModel>> listDispenses({
    String? prescriptionId,
  }) async => const [];
}

class _SweepPurchaseRepo implements PurchaseRepository {
  @override
  Future<List<SupplierModel>> listSuppliers() async => const [];
  @override
  Future<SupplierModel> saveSupplier({
    String? supplierId,
    required String name,
    String? contactPerson,
    String? phone,
    String? email,
    String? gstin,
    String? drugLicenseNo,
    String? address,
    bool isActive = true,
  }) async => throw UnimplementedError();
  @override
  Future<List<PurchaseEntryModel>> listPurchases({String? supplierId}) async =>
      const [];
  @override
  Future<PurchaseEntryModel> recordPurchaseEntry({
    required String supplierId,
    required String invoiceNumber,
    required String invoiceDate,
    String? notes,
    required List<PurchaseLineInputModel> items,
  }) async => throw UnimplementedError();
  @override
  Future<List<PurchaseReturnModel>> listPurchaseReturns({
    String? supplierId,
  }) async => const [];
  @override
  Future<PurchaseReturnModel> recordPurchaseReturn({
    required String supplierId,
    String? purchaseEntryId,
    required String returnDate,
    required String reason,
    required List<PurchaseReturnLineInputModel> items,
  }) async => throw UnimplementedError();
}

class _SweepLetterheadRepo implements LetterheadRepository {
  @override
  Future<LetterheadUploadTicket> createUploadUrl({
    required String fileName,
    required String contentType,
    required int fileSizeBytes,
  }) async => throw UnimplementedError();
  @override
  Future<void> uploadBytesToPresignedUrl({
    required String uploadUrl,
    required String contentType,
    required Uint8List bytes,
  }) async {}
  @override
  Future<ClinicLetterheadModel> saveUploadedVersion({
    required String s3Key,
    required String fileName,
    required String contentType,
    required int fileSizeBytes,
    double headerMm = 80,
    double footerMm = 28,
    double leftMm = 24,
    double rightMm = 24,
  }) async => throw UnimplementedError();
  @override
  Future<ClinicLetterheadModel> updateMargins({
    required String letterheadId,
    required double headerMm,
    required double footerMm,
    required double leftMm,
    required double rightMm,
  }) async => throw UnimplementedError();
  @override
  Future<ClinicLetterheadModel> approveVersion(String letterheadId) async =>
      throw UnimplementedError();
  @override
  Future<LetterheadListResult> listClinicLetterheads() async =>
      const LetterheadListResult(versions: []);
  @override
  Future<Uint8List?> fetchImageBytes(String? url) async => null;
}

void main() {
  const sizes = <(String name, Size size)>[
    ('1440', Size(1440, 900)),
    ('1366', Size(1366, 768)),
    ('phone_390', Size(390, 844)),
  ];

  const routes = <(String label, Widget Function() build, ClinicRole role)>[
    ('Dashboard', DoctorDashboardScreen.new, ClinicRole.doctor),
    ('Queue', QueueScreen.new, ClinicRole.doctor),
    ('Patients', PatientsScreen.new, ClinicRole.doctor),
    ('Consultation', _buildConsultPat1, ClinicRole.doctor),
    ('PrintRx', PrintRxScreen.new, ClinicRole.receptionist),
    ('Records', ReceptionRecordsScreen.new, ClinicRole.doctor),
    ('Lab', LabScreen.new, ClinicRole.doctor),
    ('Pharmacy', PharmacyScreen.new, ClinicRole.pharmacist),
    ('Letterhead', LetterheadScreen.new, ClinicRole.doctor),
    ('ProfileClinic', DoctorProfileClinicScreen.new, ClinicRole.doctor),
    ('Permits', RegulatoryPermitsScreen.new, ClinicRole.doctor),
    ('Security', LoginSecurityScreen.new, ClinicRole.doctor),
    ('PlatformOnboard', PlatformAdminScreen.new, ClinicRole.platformAdmin),
  ];

  testWidgets(
    'LoginScreen renders cleanly in Light and Dark at 1440, 1366, and 390px phone with zero overflow',
    (WidgetTester tester) async {
      addTearDown(tester.view.reset);
      for (final dark in [false, true]) {
        for (final s in sizes) {
          tester.view.physicalSize = s.$2;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authRepositoryProvider.overrideWithValue(_SweepAuthRepo(null)),
                isDarkModeProvider.overrideWith((_) => dark),
                connectivityProvider.overrideWith(
                  (_) => ConnectivityController(),
                ),
              ],
              child: MaterialApp(
                theme: dark ? VeayosTheme.dark() : VeayosTheme.light(),
                home: const LoginScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'LoginScreen dark=$dark at ${s.$1}',
          );
        }
      }
    },
  );

  testWidgets(
    'All primary AppShell routes render cleanly in Light & Dark at 1440, 1366 (collapsed AI rail), and 390px phone',
    (WidgetTester tester) async {
      addTearDown(tester.view.reset);
      final kv = InMemorySecureKvStore();

      final failures = <String>[];
      for (final r in routes) {
        final session = AuthSession(
          userId: 'u-1',
          email: 'staff@clinic-a.veayos.test',
          clinicId: r.$3 == ClinicRole.platformAdmin ? 'VEAYOS' : 'clinic-a',
          role: r.$3,
        );

        for (final dark in [false, true]) {
          for (final s in sizes) {
            tester.view.physicalSize = s.$2;
            tester.view.devicePixelRatio = 1.0;

            final router = GoRouter(
              initialLocation: '/sweep',
              routes: [
                ShellRoute(
                  builder: (_, __, child) => AppShell(child: child),
                  routes: [GoRoute(path: '/sweep', builder: (_, __) => r.$2())],
                ),
              ],
            );

            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  authRepositoryProvider.overrideWithValue(
                    _SweepAuthRepo(session),
                  ),
                  adminRepositoryProvider.overrideWithValue(_SweepAdminRepo()),
                  onboardingRepositoryProvider.overrideWithValue(
                    _SweepOnboardingRepo(),
                  ),
                  patientRepositoryProvider.overrideWithValue(
                    _SweepPatientRepo(),
                  ),
                  queueRepositoryProvider.overrideWithValue(_SweepQueueRepo()),
                  vitalsRepositoryProvider.overrideWithValue(
                    _SweepVitalsRepo(),
                  ),
                  consultationRepositoryProvider.overrideWithValue(
                    _SweepConsultRepo(),
                  ),
                  billingRepositoryProvider.overrideWithValue(
                    _SweepBillingRepo(),
                  ),
                  labRepositoryProvider.overrideWithValue(_SweepLabRepo()),
                  pharmacyRepositoryProvider.overrideWithValue(
                    _SweepPharmacyRepo(),
                  ),
                  purchaseRepositoryProvider.overrideWithValue(
                    _SweepPurchaseRepo(),
                  ),
                  letterheadRepositoryProvider.overrideWithValue(
                    _SweepLetterheadRepo(),
                  ),
                  secureKvStoreProvider.overrideWithValue(kv),
                  isDarkModeProvider.overrideWith((_) => dark),
                  connectivityProvider.overrideWith((_) {
                    final c = ConnectivityController();
                    c.setStateValue(VeayosConnectionState.online);
                    return c;
                  }),
                ],
                child: MaterialApp.router(
                  theme: dark ? VeayosTheme.dark() : VeayosTheme.light(),
                  routerConfig: router,
                ),
              ),
            );
            await tester.pumpAndSettle();

            final err = tester.takeException();
            if (err != null) {
              failures.add('${r.$1} dark=$dark size=${s.$1}: $err');
            }

            if (r.$1 == 'Consultation' && s.$1 == '1366') {
              expect(
                find.byType(CollapsedAiTab),
                findsOneWidget,
                reason:
                    '1366px inside AppShell must collapse AI rail to 48px tab',
              );
            }
          }
        }
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
    },
  );
}

Widget _buildConsultPat1() => const ConsultationScreen(patientId: 'pat-1');
