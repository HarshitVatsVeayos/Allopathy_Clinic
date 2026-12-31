// File: lib/features/admin/data/onboarding_repository.dart
// Purpose: PlatformAdmin onboarding, CSV presets, Access suspend/recovery, and Doctor first-login flow repository.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/onboarding_models.dart';

/// Contract for VEAYOS onboarding, CSV presets, Access recovery, and first-login flow.
abstract class OnboardingRepository {
  /// Returns next unique sequential `D-XXXX` clinic ID suggestion.
  Future<String> suggestClinicId();

  /// Lists provisioned non-VEAYOS clinic workspaces with real Doctor and Clinic names.
  Future<List<ProvisionedWorkspaceModel>> listProvisionedWorkspaces();

  /// Atomically creates Clinic, Doctor Staff (hasSeenWelcome=false), Cognito email invite, and AuditLog.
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
  });

  /// Resends Cognito invitation email when user status is `FORCE_CHANGE_PASSWORD`.
  Future<void> resendStaffInvitation(String staffId);

  /// Imports verbatim `Diagnosis`, `Procedures`, or `Medicines` CSV rows into clinic presets.
  Future<int> publishClinicPresets({
    required String clinicId,
    required String presetType,
    required String csvText,
  });

  /// Reads clinic-configured Diagnosis and Procedure CSV presets.
  Future<ClinicPresetsModel> getClinicPresets();

  /// Updates billing status or suspends (with Cognito global sign-out) / reactivates a clinic.
  Future<void> setClinicAccessStatus({
    required String clinicId,
    required String action,
    required String billingStatus,
    String? reason,
  });

  /// Updates Doctor login email with mandatory audit reason and global Cognito sign-out.
  Future<void> recoverDoctorLoginEmail({
    required String clinicId,
    required String newEmail,
    required String reason,
  });

  /// Reads current Doctor's `hasSeenWelcome`, `dashboardLayout`, `module`, and `queueOwnershipMode`.
  Future<DoctorOnboardingStateModel> getDoctorOnboardingState();

  /// Marks Welcome completed permanently and stores chosen dashboard layout ID.
  Future<DoctorOnboardingStateModel> completeDoctorWelcomeFlow(
    String dashboardLayout,
  );

  /// Toggles clinic queue ownership mode (`ReceptionLed` or `DoctorLed`, Doctor or PlatformAdmin only).
  Future<String> setClinicQueueMode(
    String queueOwnershipMode, {
    String? clinicId,
  });

  /// Lists finalised non-superseded prescriptions and signed clinical documents for printing.
  Future<PrintableFinalisedBundleModel> listPrintableFinalisedItems();

  /// Records a finalised print audit event on the server (blocks Draft/Superseded).
  Future<void> recordPrintAuditEvent({
    required String resourceType,
    required String resourceId,
    String? actionDetail,
  });

  /// Fetches server-calculated Doctor Dashboard metrics scoped to caller clinic.
  Future<DoctorDashboardMetricsModel> getDoctorDashboardMetrics({
    String? period,
  }) async => const DoctorDashboardMetricsModel();

  /// Persists the Doctor's chosen dashboard layout and/or period on the server.
  Future<void> setDoctorDashboardPreferences({
    String? dashboardLayout,
    String? dashboardPeriod,
  }) async {}

  /// Enables or disables the paid Pharmacy & Inventory add-on for a clinic (`PlatformAdmin` only).
  Future<bool> setClinicInventoryAccess({
    required String clinicId,
    required bool inventoryEnabled,
  }) async => inventoryEnabled;
}

/// Amplify AppSync implementation of [OnboardingRepository].
class AmplifyOnboardingRepository implements OnboardingRepository {
  /// Creates an [AmplifyOnboardingRepository].
  AmplifyOnboardingRepository(this._amplify);

  final AmplifyService _amplify;

  @override
  Future<String> suggestClinicId() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { suggestClinicId }',
      fieldName: 'suggestClinicId',
    );
    final map = Map<String, dynamic>.from(data as Map);
    return map['clinicId'] as String? ?? 'D-0001';
  }

  @override
  Future<List<ProvisionedWorkspaceModel>> listProvisionedWorkspaces() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listProvisionedWorkspaces }',
      fieldName: 'listProvisionedWorkspaces',
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => ProvisionedWorkspaceModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
  }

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
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { onboardClinicDoctor(payloadJson: $p) }',
      fieldName: 'onboardClinicDoctor',
      variables: {
        'p': jsonEncode({
          'clinicId': clinicId,
          'doctorName': doctorName,
          'clinicName': clinicName,
          'email': email,
          'phone': phone,
          'regNumber': regNumber,
          'qualification': qualification,
          'address': address,
          'module': 'Allopathy',
          'queueOwnershipMode': queueOwnershipMode,
          'inventoryEnabled': inventoryEnabled,
          'onboardingKey': onboardingKey,
        }),
      },
      isMutation: true,
    );
    final map = Map<String, dynamic>.from(data as Map);
    return OnboardClinicResult(
      workspace: ProvisionedWorkspaceModel.fromJson(
        Map<String, dynamic>.from(map['workspace'] as Map),
      ),
      idempotentReplay: map['idempotentReplay'] as bool? ?? false,
    );
  }

  @override
  Future<void> resendStaffInvitation(String staffId) async {
    await _amplify.executeGraphQL(
      document: r'mutation($id: ID!) { resendStaffInvitation(staffId: $id) }',
      fieldName: 'resendStaffInvitation',
      variables: {'id': staffId},
      isMutation: true,
    );
  }

  @override
  Future<int> publishClinicPresets({
    required String clinicId,
    required String presetType,
    required String csvText,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($c: String!, $t: String!, $csv: String!) { publishClinicPresets(clinicId: $c, presetType: $t, csvText: $csv) }',
      fieldName: 'publishClinicPresets',
      variables: {'c': clinicId, 't': presetType, 'csv': csvText},
      isMutation: true,
    );
    final map = Map<String, dynamic>.from(data as Map);
    return (map['importedCount'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<ClinicPresetsModel> getClinicPresets() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { getClinicPresets }',
      fieldName: 'getClinicPresets',
    );
    return ClinicPresetsModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<void> setClinicAccessStatus({
    required String clinicId,
    required String action,
    required String billingStatus,
    String? reason,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { setClinicAccessStatus(payloadJson: $p) }',
      fieldName: 'setClinicAccessStatus',
      variables: {
        'p': jsonEncode({
          'clinicId': clinicId,
          'action': action,
          'billingStatus': billingStatus,
          if (reason != null && reason.isNotEmpty) 'reason': reason,
        }),
      },
      isMutation: true,
    );
  }

  @override
  Future<void> recoverDoctorLoginEmail({
    required String clinicId,
    required String newEmail,
    required String reason,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { recoverDoctorLoginEmail(payloadJson: $p) }',
      fieldName: 'recoverDoctorLoginEmail',
      variables: {
        'p': jsonEncode({
          'clinicId': clinicId,
          'newEmail': newEmail,
          'reason': reason,
        }),
      },
      isMutation: true,
    );
  }

  @override
  Future<DoctorOnboardingStateModel> getDoctorOnboardingState() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { getDoctorOnboardingState }',
      fieldName: 'getDoctorOnboardingState',
    );
    return DoctorOnboardingStateModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<DoctorOnboardingStateModel> completeDoctorWelcomeFlow(
    String dashboardLayout,
  ) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($l: String!) { completeDoctorWelcomeFlow(dashboardLayout: $l) }',
      fieldName: 'completeDoctorWelcomeFlow',
      variables: {'l': dashboardLayout},
      isMutation: true,
    );
    final map = Map<String, dynamic>.from(data as Map);
    final current = await getDoctorOnboardingState();
    return DoctorOnboardingStateModel(
      clinicId: current.clinicId,
      clinicName: current.clinicName,
      module: current.module,
      queueOwnershipMode: current.queueOwnershipMode,
      doctorName: current.doctorName,
      hasSeenWelcome: map['hasSeenWelcome'] as bool? ?? true,
      dashboardLayout:
          map['dashboardLayout'] as String? ?? current.dashboardLayout,
      dashboardPeriod: current.dashboardPeriod,
    );
  }

  @override
  Future<String> setClinicQueueMode(
    String queueOwnershipMode, {
    String? clinicId,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($m: String!, $c: String) { setClinicQueueMode(queueOwnershipMode: $m, clinicId: $c) }',
      fieldName: 'setClinicQueueMode',
      variables: {
        'm': queueOwnershipMode,
        if (clinicId != null && clinicId.isNotEmpty) 'c': clinicId,
      },
      isMutation: true,
    );
    final map = Map<String, dynamic>.from(data as Map);
    return map['queueOwnershipMode'] as String? ?? queueOwnershipMode;
  }

  @override
  Future<PrintableFinalisedBundleModel> listPrintableFinalisedItems() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listPrintableFinalisedItems }',
      fieldName: 'listPrintableFinalisedItems',
    );
    return PrintableFinalisedBundleModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<void> recordPrintAuditEvent({
    required String resourceType,
    required String resourceId,
    String? actionDetail,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($t: String!, $id: ID!, $d: String) { recordPrintAuditEvent(resourceType: $t, resourceId: $id, actionDetail: $d) }',
      fieldName: 'recordPrintAuditEvent',
      variables: {
        't': resourceType,
        'id': resourceId,
        if (actionDetail != null && actionDetail.isNotEmpty) 'd': actionDetail,
      },
      isMutation: true,
    );
  }

  @override
  Future<DoctorDashboardMetricsModel> getDoctorDashboardMetrics({
    String? period,
  }) async {
    final data = await _amplify.executeGraphQL(
      document: r'query($p: String) { getDoctorDashboardMetrics(period: $p) }',
      fieldName: 'getDoctorDashboardMetrics',
      variables: {if (period != null && period.isNotEmpty) 'p': period},
    );
    return DoctorDashboardMetricsModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<void> setDoctorDashboardPreferences({
    String? dashboardLayout,
    String? dashboardPeriod,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($l: String, $p: String) { setDoctorDashboardPreferences(dashboardLayout: $l, dashboardPeriod: $p) }',
      fieldName: 'setDoctorDashboardPreferences',
      variables: {
        if (dashboardLayout != null && dashboardLayout.isNotEmpty)
          'l': dashboardLayout,
        if (dashboardPeriod != null && dashboardPeriod.isNotEmpty)
          'p': dashboardPeriod,
      },
      isMutation: true,
    );
  }

  @override
  Future<bool> setClinicInventoryAccess({
    required String clinicId,
    required bool inventoryEnabled,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($c: String!, $e: Boolean!) { setClinicInventoryAccess(clinicId: $c, inventoryEnabled: $e) }',
      fieldName: 'setClinicInventoryAccess',
      variables: {'c': clinicId, 'e': inventoryEnabled},
      isMutation: true,
    );
    final map = Map<String, dynamic>.from(data as Map);
    return map['inventoryEnabled'] as bool? ?? inventoryEnabled;
  }
}

/// Repository provider for PlatformAdmin onboarding & Doctor Welcome flow.
final onboardingRepositoryProvider = Provider<OnboardingRepository>(
  (ref) => AmplifyOnboardingRepository(ref.watch(amplifyServiceProvider)),
);

/// Watches signed-in Doctor's first-login onboarding state (null for non-Doctors).
final doctorOnboardingStateProvider =
    FutureProvider<DoctorOnboardingStateModel?>((ref) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      if (session == null || session.role != ClinicRole.doctor) {
        return null;
      }
      return ref.read(onboardingRepositoryProvider).getDoctorOnboardingState();
    });

/// Loads clinic-specific Diagnosis and Procedure CSV presets cleanly.
final clinicPresetsProvider = FutureProvider<ClinicPresetsModel>((ref) async {
  final session = ref.watch(authControllerProvider).valueOrNull;
  if (session == null || session.role == ClinicRole.platformAdmin) {
    return const ClinicPresetsModel();
  }
  return ref.read(onboardingRepositoryProvider).getClinicPresets();
});

/// Loads finalised printable prescriptions & documents for Doctor and Receptionist.
final printableFinalisedItemsProvider =
    FutureProvider.autoDispose<PrintableFinalisedBundleModel>((ref) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      if (session == null ||
          (session.role != ClinicRole.doctor &&
              session.role != ClinicRole.receptionist)) {
        return const PrintableFinalisedBundleModel();
      }
      return ref
          .read(onboardingRepositoryProvider)
          .listPrintableFinalisedItems();
    });
