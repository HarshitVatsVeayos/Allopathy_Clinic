// File: lib/features/preventive_care/domain/preventive_models.dart
// Purpose: Domain models for Diabetes and BP follow-up plans, longitudinal readings, and overdue tracking.

import '../../patients/domain/patient_models.dart';

/// Server-tracked Diabetes and/or BP follow-up plan for a clinic patient.
class ChronicFollowUpPlanModel {
  /// Creates a [ChronicFollowUpPlanModel].
  const ChronicFollowUpPlanModel({
    required this.id,
    required this.clinicId,
    required this.patientId,
    required this.program,
    required this.nextReviewDate,
    required this.status,
    required this.isOverdue,
    required this.daysOverdue,
    required this.dueBucket,
    this.lastReviewedAt,
    this.targetNote,
    this.notes,
  });

  /// Parses AppSync JSON into a [ChronicFollowUpPlanModel].
  factory ChronicFollowUpPlanModel.fromJson(Map<String, dynamic> j) =>
      ChronicFollowUpPlanModel(
        id: (j['id'] ?? '').toString(),
        clinicId: (j['clinicId'] ?? '').toString(),
        patientId: (j['patientId'] ?? '').toString(),
        program: (j['program'] ?? 'Both').toString(),
        nextReviewDate: (j['nextReviewDate'] ?? '').toString(),
        status: (j['status'] ?? 'Active').toString(),
        isOverdue: j['isOverdue'] == true,
        daysOverdue: (j['daysOverdue'] as num?)?.toInt() ?? 0,
        dueBucket: (j['dueBucket'] ?? 'Scheduled').toString(),
        lastReviewedAt: j['lastReviewedAt'] as String?,
        targetNote: j['targetNote'] as String?,
        notes: j['notes'] as String?,
      );

  final String id;
  final String clinicId;
  final String patientId;
  final String program;
  final String nextReviewDate;
  final String status;
  final bool isOverdue;
  final int daysOverdue;
  final String dueBucket;
  final String? lastReviewedAt;
  final String? targetNote;
  final String? notes;
}

/// Chronological vital sign reading displayed in Diabetes & BP follow-up views.
class ChronicVitalsPointModel {
  /// Creates a [ChronicVitalsPointModel].
  const ChronicVitalsPointModel({
    required this.id,
    required this.recordedAt,
    this.bpSystolic,
    this.bpDiastolic,
    this.bloodSugarMgDl,
    this.sugarType,
    this.weightKg,
    this.bmi,
  });

  /// Parses AppSync JSON into a [ChronicVitalsPointModel].
  factory ChronicVitalsPointModel.fromJson(Map<String, dynamic> j) =>
      ChronicVitalsPointModel(
        id: (j['id'] ?? '').toString(),
        recordedAt: (j['recordedAt'] ?? '').toString(),
        bpSystolic: (j['bpSystolic'] as num?)?.toInt(),
        bpDiastolic: (j['bpDiastolic'] as num?)?.toInt(),
        bloodSugarMgDl: (j['bloodSugarMgDl'] as num?)?.toDouble(),
        sugarType: j['sugarType'] as String?,
        weightKg: (j['weightKg'] as num?)?.toDouble(),
        bmi: (j['bmi'] as num?)?.toDouble(),
      );

  final String id;
  final String recordedAt;
  final int? bpSystolic;
  final int? bpDiastolic;
  final double? bloodSugarMgDl;
  final String? sugarType;
  final double? weightKg;
  final double? bmi;

  /// Returns `YYYY-MM-DD` display date from [recordedAt].
  String get dateShort =>
      recordedAt.length >= 10 ? recordedAt.substring(0, 10) : recordedAt;
}

/// Lab result snapshot included alongside Diabetes/BP follow-up readings.
class ChronicLabSnapshotModel {
  /// Creates a [ChronicLabSnapshotModel].
  const ChronicLabSnapshotModel({
    required this.id,
    required this.testName,
    required this.valueText,
    required this.abnormalFlag,
    required this.resultDate,
    this.valueNumeric,
    this.unit,
    this.referenceRange,
  });

  /// Parses AppSync JSON into a [ChronicLabSnapshotModel].
  factory ChronicLabSnapshotModel.fromJson(Map<String, dynamic> j) =>
      ChronicLabSnapshotModel(
        id: (j['id'] ?? '').toString(),
        testName: (j['testName'] ?? '').toString(),
        valueText: (j['valueText'] ?? '').toString(),
        abnormalFlag: (j['abnormalFlag'] ?? 'NotSpecified').toString(),
        resultDate: (j['resultDate'] ?? '').toString(),
        valueNumeric: (j['valueNumeric'] as num?)?.toDouble(),
        unit: j['unit'] as String?,
        referenceRange: j['referenceRange'] as String?,
      );

  final String id;
  final String testName;
  final String valueText;
  final String abnormalFlag;
  final String resultDate;
  final double? valueNumeric;
  final String? unit;
  final String? referenceRange;
}

/// Complete Diabetes/BP follow-up summary bundle for one patient.
class ChronicCarePatientSummaryModel {
  /// Creates a [ChronicCarePatientSummaryModel].
  const ChronicCarePatientSummaryModel({
    required this.patient,
    required this.todayIst,
    required this.plans,
    required this.vitals,
    required this.labResults,
  });

  /// Parses AppSync JSON into a [ChronicCarePatientSummaryModel].
  factory ChronicCarePatientSummaryModel.fromJson(
    Map<String, dynamic> j,
  ) => ChronicCarePatientSummaryModel(
    patient: PatientModel.fromJson(
      Map<String, dynamic>.from(j['patient'] as Map),
    ),
    todayIst: (j['todayIst'] ?? '').toString(),
    plans: (j['plans'] as List<dynamic>? ?? [])
        .map(
          (e) => ChronicFollowUpPlanModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList(),
    vitals: (j['vitals'] as List<dynamic>? ?? [])
        .map(
          (e) => ChronicVitalsPointModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList(),
    labResults: (j['labResults'] as List<dynamic>? ?? [])
        .map(
          (e) => ChronicLabSnapshotModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList(),
  );

  final PatientModel patient;
  final String todayIst;
  final List<ChronicFollowUpPlanModel> plans;
  final List<ChronicVitalsPointModel> vitals;
  final List<ChronicLabSnapshotModel> labResults;
}

/// Clinic-wide overdue or upcoming Diabetes/BP follow-up row with masked PII.
class ChronicOverdueItemModel {
  /// Creates a [ChronicOverdueItemModel].
  const ChronicOverdueItemModel({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.patientUhid,
    required this.patientPhoneMasked,
    required this.program,
    required this.nextReviewDate,
    required this.isOverdue,
    required this.daysOverdue,
    required this.dueBucket,
    this.latestBp,
    this.latestSugar,
    this.targetNote,
  });

  /// Parses AppSync JSON into a [ChronicOverdueItemModel].
  factory ChronicOverdueItemModel.fromJson(Map<String, dynamic> j) =>
      ChronicOverdueItemModel(
        id: (j['id'] ?? '').toString(),
        patientId: (j['patientId'] ?? '').toString(),
        patientName: (j['patientName'] ?? '').toString(),
        patientUhid: (j['patientUhid'] ?? '').toString(),
        patientPhoneMasked: (j['patientPhoneMasked'] ?? '').toString(),
        program: (j['program'] ?? '').toString(),
        nextReviewDate: (j['nextReviewDate'] ?? '').toString(),
        isOverdue: j['isOverdue'] == true,
        daysOverdue: (j['daysOverdue'] as num?)?.toInt() ?? 0,
        dueBucket: (j['dueBucket'] ?? 'Scheduled').toString(),
        latestBp: j['latestBp'] as String?,
        latestSugar: j['latestSugar'] as String?,
        targetNote: j['targetNote'] as String?,
      );

  final String id;
  final String patientId;
  final String patientName;
  final String patientUhid;
  final String patientPhoneMasked;
  final String program;
  final String nextReviewDate;
  final bool isOverdue;
  final int daysOverdue;
  final String dueBucket;
  final String? latestBp;
  final String? latestSugar;
  final String? targetNote;
}
