// File: test/analytics_test.dart
// Purpose: Widget & unit tests for PlatformAdmin vs Doctor Clinic Admin separation, zero-PII clinic analytics, and branchless staff editing.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_connection_bar.dart';
import 'package:allopathy_veayos/core/widgets/veayos_field.dart';
import 'package:allopathy_veayos/features/admin/data/admin_repository.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/admin/presentation/admin_screen.dart';
import 'package:allopathy_veayos/features/admin/presentation/analytics_screen.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';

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

class _FakeAdminRepo implements AdminRepository {
  String? lastUpdatedName;
  String? lastUpdatedReg;

  @override
  Future<ClinicSettingsModel> getClinicSettings() async =>
      const ClinicSettingsModel(
        clinicId: 'clinic-a',
        name: 'Clinic A',
        opdTimings: 'Mon-Sat 09:00-13:00',
        defaultConsultFeePaise: 50000,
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
    String? address,
    String? phone,
    String? letterheadText,
    String? opdTimings,
    String? gstin,
  }) async => ClinicSettingsModel(
    clinicId: clinicId,
    name: name,
    defaultConsultFeePaise: defaultConsultFeePaise,
    gstRatePct: gstRatePct,
  );

  @override
  Future<List<StaffModel>> listStaff({String? clinicId}) async => const [
    StaffModel(
      id: 'st-doc-a',
      clinicId: 'clinic-a',
      name: 'Dr Test A',
      email: 'doctor@clinic-a.veayos.test',
      role: 'Doctor',
      regNumber: 'MP/2026/A1',
      isActive: true,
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
  }) async {
    lastUpdatedName = name;
    lastUpdatedReg = regNumber;
    return StaffModel(
      id: staffId,
      clinicId: clinicId ?? 'clinic-a',
      name: name ?? 'Dr Test A',
      email: 'doctor@clinic-a.veayos.test',
      role: role ?? 'Doctor',
      regNumber: regNumber,
      isActive: isActive ?? true,
    );
  }

  @override
  Future<List<AuditLogModel>> listAuditLogs({String? clinicId}) async =>
      const [];

  @override
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? fromDate,
    String? toDate,
  }) async => const ClinicReportModel(
    visitsTotal: 8,
    visitsSigned: 7,
    queueTotal: 10,
    queueWaiting: 1,
    queueInConsult: 1,
    queueDone: 7,
    queueNoShow: 1,
    billsCount: 6,
    billedPaise: 300000,
    gstPaise: 15000,
    collectedPaise: 250000,
    refundedPaise: 20000,
    duePaise: 50000,
    cashCollectedPaise: 100000,
    upiCollectedPaise: 150000,
    byDate: [
      AnalyticsDateBucketModel(
        date: '2026-12-30',
        visitsTotal: 8,
        visitsSigned: 7,
        billedPaise: 300000,
        collectedPaise: 250000,
        duePaise: 50000,
      ),
    ],
    commonDiagnoses: [
      CommonDiagnosisStatModel(
        icd10Code: 'J02.9',
        description: 'Acute pharyngitis',
        count: 4,
      ),
    ],
  );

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

ConnectivityController _onlineConn() {
  final c = ConnectivityController();
  c.setStateValue(VeayosConnectionState.online);
  return c;
}

void main() {
  testWidgets(
    'PlatformAdmin sees all clinics, PITR, and hides clinical diagnoses; Doctor sees own clinic without branches',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _FakeAdminRepo();

      await tester.pumpWidget(
        ProviderScope(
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
            connectivityProvider.overrideWith((_) => _onlineConn()),
            adminRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: AdminScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('VEAYOS Platform Admin'), findsOneWidget);
      expect(find.textContaining('PITR Active'), findsOneWidget);
      expect(find.text('By Branch'), findsNothing);
      expect(find.textContaining('Common Diagnoses'), findsNothing);
    },
  );

  testWidgets(
    'Doctor Analytics shows IST date totals, net revenue after refund, and Doctor-only common diagnoses without branches',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _FakeAdminRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(
                const AuthSession(
                  userId: 'doc-a1',
                  email: 'doctor@clinic-a.veayos.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            connectivityProvider.overrideWith((_) => _onlineConn()),
            adminRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: AnalyticsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('By Branch'), findsNothing);
      expect(find.text('By Date (IST)'), findsOneWidget);
      expect(
        find.text('[J02.9] Acute pharyngitis — 4 visit(s)'),
        findsOneWidget,
      );
      expect(find.text('Collected: ₹2500.00 · Net: ₹2300.00'), findsOneWidget);
    },
  );

  testWidgets(
    'Readonly VeayosField displays controller text and AdminStaffPanel Edit updates Doctor without branch selection',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _FakeAdminRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(
                const AuthSession(
                  userId: 'doc-a1',
                  email: 'doctor@clinic-a.veayos.test',
                  clinicId: 'clinic-a',
                  role: ClinicRole.doctor,
                ),
              ),
            ),
            connectivityProvider.overrideWith((_) => _onlineConn()),
            adminRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: AdminScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Branches (0)'), findsNothing);
      expect(find.text('Save Branch'), findsNothing);

      final roClinicFields = find.byWidgetPredicate(
        (w) => w is VeayosField && w.state == VeayosFieldState.readonly,
      );
      expect(roClinicFields, findsWidgets);
      for (final widget in tester.widgetList<VeayosField>(roClinicFields)) {
        expect(widget.controller?.text, 'clinic-a');
      }

      final editBtn = find.text('Edit').first;
      await tester.ensureVisible(editBtn);
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      final nameField = find.descendant(
        of: find.widgetWithText(VeayosField, 'Full Name'),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(nameField, 'Dr Test A Updated');

      final updBtn = find.text('Update Staff');
      await tester.ensureVisible(updBtn);
      await tester.tap(updBtn);
      await tester.pumpAndSettle();

      expect(repo.lastUpdatedName, 'Dr Test A Updated');
      expect(repo.lastUpdatedReg, 'MP/2026/A1');
    },
  );
}
