// File: test/branch_analytics_test.dart
// Purpose: Widget & unit tests for PlatformAdmin vs Doctor Clinic Admin separation, branch switcher, and Doctor-only diagnoses analytics.

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/router/app_shell.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_connection_bar.dart';
import 'package:allopathy_veayos/core/widgets/veayos_field.dart';
import 'package:allopathy_veayos/features/admin/data/admin_repository.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/admin/domain/branch_models.dart';
import 'package:allopathy_veayos/features/admin/presentation/admin_screen.dart';
import 'package:allopathy_veayos/features/admin/presentation/analytics_screen.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _SessionAuthRepo implements AuthRepository {
  _SessionAuthRepo(this.session);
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

class _FakeBranchAdminRepo implements AdminRepository {
  String? lastReportBranchId;
  String? lastReportClinicId;

  @override
  Future<ClinicSettingsModel> getClinicSettings({String? branchId}) async =>
      const ClinicSettingsModel(
        clinicId: 'clinic-a',
        name: 'Clinic A',
        defaultConsultFeePaise: 50000,
        branchId: 'clinic-a__default',
        branchName: 'Main Branch',
      );

  @override
  Future<List<BranchModel>> listMyBranches({String? clinicId}) async => const [
    BranchModel(
      id: 'clinic-a__default',
      clinicId: 'clinic-a',
      name: 'Main Branch',
      code: 'MAIN',
      isDefault: true,
    ),
    BranchModel(
      id: 'branch-a2',
      clinicId: 'clinic-a',
      name: 'West Branch',
      code: 'WEST',
    ),
  ];

  @override
  Future<List<BranchModel>> listClinicBranches({String? clinicId}) async =>
      const [
        BranchModel(
          id: 'clinic-a__default',
          clinicId: 'clinic-a',
          name: 'Main Branch',
          code: 'MAIN',
          isDefault: true,
        ),
        BranchModel(
          id: 'branch-a2',
          clinicId: 'clinic-a',
          name: 'West Branch',
          code: 'WEST',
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
    id: id ?? 'branch-new',
    clinicId: clinicId,
    name: name,
    code: code,
  );

  @override
  Future<List<ClinicSettingsModel>> listAllClinics() async => const [
    ClinicSettingsModel(
      clinicId: 'clinic-a',
      name: 'Clinic A',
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
  }) async => ClinicSettingsModel(
    clinicId: clinicId,
    name: name,
    defaultConsultFeePaise: defaultConsultFeePaise,
  );

  List<String>? lastUpdatedBranches;
  String? lastUpdatedName;
  List<StaffModel> staffList = [
    const StaffModel(
      id: 'st-doc-a',
      clinicId: 'clinic-a',
      name: 'Dr Test A',
      email: 'doctor@clinic-a.veayos.test',
      role: 'Doctor',
      regNumber: 'MP/2026/DOC1',
      assignedBranchIds: ['clinic-a__default'],
      defaultBranchId: 'clinic-a__default',
      isActive: true,
    ),
  ];

  @override
  Future<List<StaffModel>> listStaff({String? clinicId}) async => staffList;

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
    lastUpdatedBranches = assignedBranchIds;
    lastUpdatedName = name;
    final next = StaffModel(
      id: staffId,
      clinicId: clinicId ?? 'clinic-a',
      name: name ?? 'Dr Test A',
      email: 'doctor@clinic-a.veayos.test',
      role: role ?? 'Doctor',
      regNumber: regNumber ?? 'MP/2026/DOC1',
      assignedBranchIds: assignedBranchIds ?? const ['clinic-a__default'],
      defaultBranchId: defaultBranchId ?? 'clinic-a__default',
      isActive: isActive ?? true,
    );
    staffList = [next];
    return next;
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
  }) async {
    lastReportClinicId = clinicId;
    lastReportBranchId = branchId;
    return const ClinicReportModel(
      visitsTotal: 8,
      visitsSigned: 6,
      billedPaise: 400000,
      collectedPaise: 320000,
      duePaise: 80000,
      byBranch: [
        AnalyticsBranchBucketModel(
          clinicId: 'clinic-a',
          branchId: 'clinic-a__default',
          branchName: 'Main Branch',
          visitsTotal: 8,
          visitsSigned: 6,
          queueTotal: 9,
          billsCount: 8,
          billedPaise: 400000,
          collectedPaise: 320000,
          refundedPaise: 0,
          duePaise: 80000,
        ),
      ],
      byDate: [
        AnalyticsDateBucketModel(
          date: '2026-12-30',
          visitsTotal: 8,
          visitsSigned: 6,
          billedPaise: 400000,
          collectedPaise: 320000,
          duePaise: 80000,
        ),
      ],
      commonDiagnoses: [
        CommonDiagnosisStatModel(
          branchId: 'clinic-a__default',
          branchName: 'Main Branch',
          icd10Code: 'J02.9',
          description: 'Acute pharyngitis',
          count: 4,
        ),
      ],
    );
  }

  @override
  Future<BackupStatusModel> getBackupStatus() async => const BackupStatusModel(
    pitrEnabledCount: 33,
    pitrTotalChecked: 33,
    allPitrEnabled: true,
  );
}

void main() {
  test(
    'ClinicRole parses PlatformAdmin vs Doctor and safely falls back for removed roles',
    () {
      expect(ClinicRole.fromString('PlatformAdmin'), ClinicRole.platformAdmin);
      expect(ClinicRole.fromString('Doctor'), ClinicRole.doctor);
      expect(ClinicRole.fromString('Receptionist'), ClinicRole.receptionist);
      expect(ClinicRole.fromString('Pharmacist'), ClinicRole.pharmacist);
      expect(ClinicRole.fromString('Admin'), ClinicRole.receptionist);
      expect(ClinicRole.fromString('Nurse'), ClinicRole.receptionist);
    },
  );

  testWidgets(
    'Doctor Clinic Admin stays locked to own clinic with no diagnoses/backups; PlatformAdmin sees PITR & cross-clinic UI',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final repo = _FakeBranchAdminRepo();
      Widget buildAdmin(AuthSession session) => ProviderScope(
        key: ValueKey(session.userId),
        overrides: [
          authRepositoryProvider.overrideWithValue(_SessionAuthRepo(session)),
          adminRepositoryProvider.overrideWithValue(repo),
          connectivityProvider.overrideWith((_) {
            final c = ConnectivityController();
            c.setStateValue(VeayosConnectionState.online);
            return c;
          }),
        ],
        child: MaterialApp(
          theme: VeayosTheme.light(),
          home: const Scaffold(body: AdminScreen()),
        ),
      );

      // 1. Doctor Clinic Admin view
      await tester.pumpWidget(
        buildAdmin(
          const AuthSession(
            userId: 'doc-a',
            email: 'doctor@clinic-a.veayos.test',
            clinicId: 'clinic-a',
            role: ClinicRole.doctor,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Clinic Admin (Doctor) · clinic-a'),
        findsOneWidget,
      );
      expect(
        find.textContaining('OWN CLINIC SETTINGS (CLINIC-A)'),
        findsOneWidget,
      );
      expect(find.textContaining('Common Diagnoses'), findsNothing);
      expect(find.textContaining('BACKUPS & ENCRYPTION STATUS'), findsNothing);
      final clinicIdField = tester
          .widgetList<VeayosField>(
            find.widgetWithText(VeayosField, 'Clinic ID'),
          )
          .first;
      expect(clinicIdField.state, VeayosFieldState.readonly);

      // 2. PlatformAdmin view
      await tester.pumpWidget(
        buildAdmin(
          const AuthSession(
            userId: 'plat-1',
            email: 'admin@veayos.test',
            clinicId: 'VEAYOS',
            role: ClinicRole.platformAdmin,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('VEAYOS Platform Admin'), findsOneWidget);
      expect(find.text('PITR Active (33/33)'), findsOneWidget);
      expect(find.textContaining('Common Diagnoses'), findsNothing);
    },
  );

  testWidgets(
    'Doctor Analytics displays By Branch, By Date, Common Diagnoses (zero PII) and AppShell switches branches',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final repo = _FakeBranchAdminRepo();
      const docSession = AuthSession(
        userId: 'doc-a',
        email: 'doctor@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.doctor,
      );

      final router = GoRouter(
        initialLocation: '/analytics',
        routes: [
          ShellRoute(
            builder: (_, __, child) => AppShell(child: child),
            routes: [
              GoRoute(
                path: '/analytics',
                builder: (_, __) => const AnalyticsScreen(),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _SessionAuthRepo(docSession),
            ),
            adminRepositoryProvider.overrideWithValue(repo),
            connectivityProvider.overrideWith((_) {
              final c = ConnectivityController();
              c.setStateValue(VeayosConnectionState.online);
              return c;
            }),
          ],
          child: MaterialApp.router(
            theme: VeayosTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('By Branch'), findsOneWidget);
      expect(find.text('By Date (IST)'), findsOneWidget);
      expect(
        find.text('Common Diagnoses (Doctor Only · No Patient Identity)'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          '[J02.9] Acute pharyngitis · Main Branch — 4 visit(s)',
        ),
        findsOneWidget,
      );

      // Multi-branch switcher in AppShell TopBar lets Doctor switch Main Branch -> West Branch
      await tester.tap(find.text('Main Branch').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('West Branch').last);
      await tester.pumpAndSettle();
      expect(find.text('West Branch'), findsWidgets);
    },
  );

  testWidgets(
    'Readonly VeayosField displays controller text and AdminBranchesStaffPanel Edit updates Doctor branches',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final clinicIdCtrl = TextEditingController(text: 'clinic-a');
      addTearDown(clinicIdCtrl.dispose);
      final fakeRepo = _FakeBranchAdminRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _SessionAuthRepo(
                const AuthSession(
                  userId: 'doc-a',
                  email: 'doctor@clinic-a.veayos.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            adminRepositoryProvider.overrideWithValue(fakeRepo),
            connectivityProvider.overrideWith((_) {
              final c = ConnectivityController();
              c.setStateValue(VeayosConnectionState.online);
              return c;
            }),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    VeayosField(
                      label: 'Clinic ID',
                      controller: clinicIdCtrl,
                      state: VeayosFieldState.readonly,
                    ),
                    const SizedBox(height: 12),
                    const AdminScreen(),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Readonly VeayosField shows controller value 'clinic-a'
      expect(find.text('clinic-a'), findsWidgets);

      // Click Edit on Dr Test A, assign West Branch too, and save
      await tester.tap(find.text('Edit').first);
      await tester.pumpAndSettle();
      expect(find.text('Editing Staff Member'), findsOneWidget);
      await tester.tap(find.text('West Branch (WEST)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Update Staff'));
      await tester.pumpAndSettle();
      expect(fakeRepo.lastUpdatedName, 'Dr Test A');
      expect(
        fakeRepo.lastUpdatedBranches,
        containsAll(['clinic-a__default', 'branch-a2']),
      );
    },
  );
}
