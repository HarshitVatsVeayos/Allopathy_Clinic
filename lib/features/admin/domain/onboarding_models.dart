// File: lib/features/admin/domain/onboarding_models.dart
// Purpose: Domain models for VEAYOS PlatformAdmin onboarding, CSV presets, Access recovery, and Doctor first-login flow.

/// Summary of an onboarded clinic workspace with real Doctor & Clinic names.
class ProvisionedWorkspaceModel {
  /// Creates a [ProvisionedWorkspaceModel].
  const ProvisionedWorkspaceModel({
    required this.clinicId,
    required this.clinicName,
    this.doctorStaffId,
    required this.doctorName,
    this.doctorEmail = '',
    this.doctorRegNumber = '',
    this.doctorQualification = '',
    this.phone = '',
    this.address = '',
    this.module = 'Allopathy',
    this.queueOwnershipMode = 'ReceptionLed',
    this.billingStatus = 'Paid',
    this.suspensionReason,
    this.isActive = true,
    this.cognitoStatus,
    this.createdAt = '',
  });

  /// Parses JSON from AppSync into [ProvisionedWorkspaceModel].
  factory ProvisionedWorkspaceModel.fromJson(Map<String, dynamic> json) =>
      ProvisionedWorkspaceModel(
        clinicId: json['clinicId'] as String? ?? '',
        clinicName: json['clinicName'] as String? ?? '',
        doctorStaffId: json['doctorStaffId'] as String?,
        doctorName: json['doctorName'] as String? ?? '',
        doctorEmail: json['doctorEmail'] as String? ?? '',
        doctorRegNumber: json['doctorRegNumber'] as String? ?? '',
        doctorQualification: json['doctorQualification'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        address: json['address'] as String? ?? '',
        module: json['module'] as String? ?? 'Allopathy',
        queueOwnershipMode:
            json['queueOwnershipMode'] as String? ?? 'ReceptionLed',
        billingStatus: json['billingStatus'] as String? ?? 'Paid',
        suspensionReason: json['suspensionReason'] as String?,
        isActive: json['isActive'] as bool? ?? true,
        cognitoStatus: json['cognitoStatus'] as String?,
        createdAt: json['createdAt'] as String? ?? '',
      );

  final String clinicId;
  final String clinicName;
  final String? doctorStaffId;
  final String doctorName;
  final String doctorEmail;
  final String doctorRegNumber;
  final String doctorQualification;
  final String phone;
  final String address;
  final String module;
  final String queueOwnershipMode;
  final String billingStatus;
  final String? suspensionReason;
  final bool isActive;
  final String? cognitoStatus;
  final String createdAt;

  bool get isInvitePending => cognitoStatus == 'FORCE_CHANGE_PASSWORD';
}

/// Atomic onboarding response indicating new creation vs safe idempotent replay.
class OnboardClinicResult {
  /// Creates an [OnboardClinicResult].
  const OnboardClinicResult({
    required this.workspace,
    this.idempotentReplay = false,
  });

  final ProvisionedWorkspaceModel workspace;
  final bool idempotentReplay;
}

/// Single parsed Diagnosis or Procedure preset item imported verbatim from CSV.
class PresetCodeNameItem {
  /// Creates a [PresetCodeNameItem].
  const PresetCodeNameItem({
    required this.code,
    required this.name,
    this.category,
  });

  /// Parses JSON from clinic preset store.
  factory PresetCodeNameItem.fromJson(Map<String, dynamic> json) =>
      PresetCodeNameItem(
        code: json['code'] as String? ?? '',
        name: json['name'] as String? ?? '',
        category: json['category'] as String?,
      );

  final String code;
  final String name;
  final String? category;
}

/// Clinic-configured CSV presets returned to Doctor, Receptionist, and Pharmacist.
class ClinicPresetsModel {
  /// Creates a [ClinicPresetsModel].
  const ClinicPresetsModel({
    this.diagnosisPresets = const [],
    this.procedurePresets = const [],
  });

  /// Parses JSON into [ClinicPresetsModel].
  factory ClinicPresetsModel.fromJson(
    Map<String, dynamic> json,
  ) => ClinicPresetsModel(
    diagnosisPresets: (json['diagnosisPresets'] as List<dynamic>? ?? [])
        .map(
          (e) =>
              PresetCodeNameItem.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(),
    procedurePresets: (json['procedurePresets'] as List<dynamic>? ?? [])
        .map(
          (e) =>
              PresetCodeNameItem.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(),
  );

  final List<PresetCodeNameItem> diagnosisPresets;
  final List<PresetCodeNameItem> procedurePresets;
}

/// Doctor first-login state controlling once-only Welcome & 6-layout picker.
class DoctorOnboardingStateModel {
  /// Creates a [DoctorOnboardingStateModel].
  const DoctorOnboardingStateModel({
    required this.clinicId,
    required this.clinicName,
    this.module = 'Allopathy',
    this.queueOwnershipMode = 'ReceptionLed',
    this.doctorName = 'Doctor',
    this.hasSeenWelcome = true,
    this.dashboardLayout = 'practice_overview',
    this.dashboardPeriod = 'Weekly',
  });

  /// Parses JSON into [DoctorOnboardingStateModel].
  factory DoctorOnboardingStateModel.fromJson(
    Map<String, dynamic> json,
  ) => DoctorOnboardingStateModel(
    clinicId: json['clinicId'] as String? ?? '',
    clinicName: json['clinicName'] as String? ?? '',
    module: json['module'] as String? ?? 'Allopathy',
    queueOwnershipMode: json['queueOwnershipMode'] as String? ?? 'ReceptionLed',
    doctorName: json['doctorName'] as String? ?? 'Doctor',
    hasSeenWelcome: json['hasSeenWelcome'] as bool? ?? true,
    dashboardLayout: json['dashboardLayout'] as String? ?? 'practice_overview',
    dashboardPeriod: json['dashboardPeriod'] as String? ?? 'Weekly',
  );

  final String clinicId;
  final String clinicName;
  final String module;
  final String queueOwnershipMode;
  final String doctorName;
  final bool hasSeenWelcome;
  final String dashboardLayout;
  final String dashboardPeriod;
}

/// Metadata describing each of the 6 selectable Doctor workspace dashboard layouts.
class DashboardLayoutOption {
  /// Creates a [DashboardLayoutOption].
  const DashboardLayoutOption({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.highlight,
  });

  final String id;
  final String title;
  final String subtitle;
  final String highlight;
}

/// Six dashboard layouts matching `dash-00` through `dash-06`.
const kDashboardLayoutOptions = <DashboardLayoutOption>[
  DashboardLayoutOption(
    id: 'practice_overview',
    title: 'Practice Overview',
    subtitle: 'KPI ribbon, daily patient flow, and active queue summary',
    highlight: 'Balanced default for general OPD',
  ),
  DashboardLayoutOption(
    id: 'front_desk_handoff',
    title: 'Front-Desk Handoff',
    subtitle: 'Live waiting tokens alongside nurse/reception vitals queue',
    highlight: 'Best for Reception-led triage',
  ),
  DashboardLayoutOption(
    id: 'consult_focus',
    title: 'Consult Focus',
    subtitle: 'Next patient chart ready, active labs & follow-ups pinned',
    highlight: 'Best for Doctor-led solo clinics',
  ),
  DashboardLayoutOption(
    id: 'collections_desk',
    title: 'Collections Desk',
    subtitle:
        'Daily revenue (Cash/UPI), dues, GST summary, and unbilled visits',
    highlight: 'Financial & billing clarity',
  ),
  DashboardLayoutOption(
    id: 'quarterly_review',
    title: 'Quarterly Review',
    subtitle: 'Top diagnoses, revisit rates, and period growth comparison',
    highlight: 'Longitudinal outcomes',
  ),
  DashboardLayoutOption(
    id: 'compact_day_list',
    title: 'Compact Day List',
    subtitle: 'Single-column agenda of appointments, pending labs & vaccines',
    highlight: 'Fast high-volume workflow',
  ),
];
