// File: test/doctor_dashboard_test.dart
// Purpose: Widget tests for Doctor-only 6-layout Dashboard (dash-00..06), friendly radio picker, negative net bar chart, Quarterly default, and responsive phone/desktop layout.

import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/features/admin/data/admin_repository.dart';
import 'package:allopathy_veayos/features/admin/data/onboarding_repository.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/admin/domain/onboarding_models.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/dashboard/presentation/doctor_dashboard_screen.dart';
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

class _DashOnboardingRepo implements OnboardingRepository {
  String savedLayout = 'practice_overview';
  String savedPeriod = 'Weekly';
  bool throwError = false;
  final List<String?> requestedPeriods = [];

  @override
  Future<DoctorDashboardMetricsModel> getDoctorDashboardMetrics({
    String? period,
  }) async {
    if (throwError) throw Exception('Server metrics unreachable');
    requestedPeriods.add(period);
    final p = period ?? savedPeriod;
    return DoctorDashboardMetricsModel(
      clinicId: 'clinic-a',
      clinicName: 'Sai Clinic',
      queueOwnershipMode: 'ReceptionLed',
      doctorName: 'Dr. Sharma',
      dashboardLayout: savedLayout,
      dashboardPeriod: savedPeriod,
      todayIst: '2026-12-31',
      todayDistinctPatients: 3,
      totalPatients: 94,
      period: p,
      collectedPaise: 40000,
      refundedPaise: 55000,
      netRevenuePaise: -15000, // Negative net: -₹150
      buckets: const [
        DashboardBucketModel(
          label: 'Mon',
          fromDate: '2026-12-28',
          toDate: '2026-12-28',
          visitsCount: 12,
          collectedPaise: 40000,
          netPaise: 40000,
        ),
        DashboardBucketModel(
          label: 'Tue',
          fromDate: '2026-12-29',
          toDate: '2026-12-29',
          visitsCount: 0,
          refundedPaise: 55000,
          netPaise: -55000,
        ),
        DashboardBucketModel(
          label: 'Thu',
          fromDate: '2026-12-31',
          toDate: '2026-12-31',
          visitsCount: 3,
          isPartial: true,
        ),
      ],
      todayQueue: const [
        DashboardQueueRowModel(
          id: 'q1',
          patientId: 'pat-1',
          patientName: 'Asha Devi',
          patientUhid: 'UH-01',
          tokenNumber: 'T-001',
          status: 'Waiting',
        ),
        DashboardQueueRowModel(
          id: 'q2',
          patientId: 'pat-2',
          patientName: 'Ramesh Rao',
          patientUhid: 'UH-02',
          tokenNumber: 'T-002',
          status: 'InConsult',
        ),
      ],
      latestReceipts: const [
        DashboardReceiptRowModel(
          id: 'pay1',
          receiptNumber: 'RFND-86D082',
          patientName: 'Asha Devi',
          mode: 'Cash',
          isRefund: true,
          amountPaise: 55000,
          signedAmountPaise: -55000,
        ),
        DashboardReceiptRowModel(
          id: 'pay2',
          receiptNumber: 'RCPT-9D6BAA',
          patientName: 'Ramesh Rao',
          mode: 'UPI',
          isRefund: false,
          amountPaise: 40000,
          signedAmountPaise: 40000,
        ),
      ],
    );
  }

  @override
  Future<void> setDoctorDashboardPreferences({
    String? dashboardLayout,
    String? dashboardPeriod,
  }) async {
    if (dashboardLayout != null) savedLayout = dashboardLayout;
    if (dashboardPeriod != null) savedPeriod = dashboardPeriod;
  }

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
        clinicName: 'Sai Clinic',
        dashboardLayout: savedLayout,
        dashboardPeriod: savedPeriod,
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
  Future<bool> setClinicInventoryAccess({
    required String clinicId,
    required bool inventoryEnabled,
  }) async => inventoryEnabled;
}

class _AdminStubRepo implements AdminRepository {
  @override
  Future<ClinicSettingsModel> getClinicSettings() async =>
      const ClinicSettingsModel(
        clinicId: 'clinic-a',
        name: 'Sai Clinic',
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

void main() {
  testWidgets(
    'Doctor Dashboard renders all 6 layouts, radio picker without internal IDs, negative net amounts, and Quarterly default',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final onbRepo = _DashOnboardingRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _AuthRepo(
                const AuthSession(
                  userId: 'doc-1',
                  email: 'doc@sai.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            onboardingRepositoryProvider.overrideWithValue(onbRepo),
            adminRepositoryProvider.overrideWithValue(_AdminStubRepo()),
          ],
          child: const VeayosApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Practice Overview + 3 KPI cards + partial current period + negative net amount
      expect(find.text('Doctor Dashboard'), findsOneWidget);
      expect(find.text('Practice Overview · Sai Clinic'), findsOneWidget);
      expect(find.text("Today's patients"), findsOneWidget);
      expect(find.text('Total patients'), findsOneWidget);
      expect(find.text('Total revenue'), findsOneWidget);
      expect(find.text('-₹150'), findsOneWidget);
      expect(find.text('Thu*: 3'), findsOneWidget);

      // Open Radio Layout Picker -> friendly names ONLY, ZERO internal IDs!
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
      expect(find.text('Choose Dashboard Layout'), findsOneWidget);
      expect(find.text('practice_overview'), findsNothing);
      expect(find.text('front_desk_handoff'), findsNothing);
      expect(find.text('collections_desk'), findsNothing);

      // 2. Front-Desk Handoff
      await tester.tap(find.text('Front-Desk Handoff'));
      await tester.pumpAndSettle();
      expect(onbRepo.savedLayout, 'front_desk_handoff');
      expect(find.text('Waiting (1)'), findsOneWidget);
      expect(find.text('In consultation (1)'), findsOneWidget);
      expect(find.text('Done (0)'), findsOneWidget);
      expect(
        find.text('Queue ownership: Reception-led · Sai Clinic'),
        findsOneWidget,
      );

      // 3. Consult Focus
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Consult Focus'));
      await tester.pumpAndSettle();
      expect(find.text('IN CONSULTATION'), findsOneWidget);
      expect(find.text('T-002 · Ramesh Rao'), findsOneWidget);

      // 4. Collections Desk
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Collections Desk'));
      await tester.pumpAndSettle();
      expect(find.text('LATEST RECEIPTS'), findsOneWidget);
      expect(find.text('RFND-86D082 · Asha Devi'), findsOneWidget);
      expect(find.text('-₹550'), findsOneWidget);

      // 5. Quarterly Review -> opens cleanly on Quarterly
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quarterly Review'));
      await tester.pumpAndSettle();
      expect(onbRepo.savedPeriod, 'Quarterly');
      expect(find.text('✓ Quarterly'), findsOneWidget);
      expect(find.text('Collections by period'), findsOneWidget);
      expect(find.text('Visits trend'), findsOneWidget);

      // 6. Compact Day List
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compact Day List'));
      await tester.pumpAndSettle();
      expect(find.text("Today's queue"), findsOneWidget);
    },
  );

  testWidgets(
    'Doctor Dashboard renders error/retry and phone (390px) cleanly with zero overflow and blocks Receptionist',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final onbRepo = _DashOnboardingRepo()..throwError = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _AuthRepo(
                const AuthSession(
                  userId: 'doc-1',
                  email: 'doc@sai.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            onboardingRepositoryProvider.overrideWithValue(onbRepo),
          ],
          child: MaterialApp(
            theme: VeayosTheme.dark(),
            home: const Scaffold(body: DoctorDashboardScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Server metrics unreachable'), findsOneWidget);

      onbRepo.throwError = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text("Today's patients"), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Receptionist directly opening DoctorDashboardScreen sees restricted alert
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('reception-restricted-scope'),
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _AuthRepo(
                const AuthSession(
                  userId: 'rec-1',
                  email: 'rec@sai.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.receptionist,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: DoctorDashboardScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Doctor Dashboard restricted'), findsOneWidget);
    },
  );
}
