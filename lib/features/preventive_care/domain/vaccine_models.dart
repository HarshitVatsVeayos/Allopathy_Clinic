// File: lib/features/preventive_care/domain/vaccine_models.dart
// Purpose: Domain models for Doctor-approved clinic vaccination schedules and patient vaccination dates.

/// Editable clinic vaccination schedule item requiring explicit Doctor approval.
class ClinicVaccineScheduleItemModel {
  /// Creates a [ClinicVaccineScheduleItemModel].
  const ClinicVaccineScheduleItemModel({
    required this.id,
    required this.clinicId,
    required this.vaccineName,
    required this.doseLabel,
    required this.status,
    required this.version,
    required this.sortOrder,
    this.scheduleNote,
    this.approvedByName,
    this.approvedAt,
  });

  /// Parses AppSync JSON into a [ClinicVaccineScheduleItemModel].
  factory ClinicVaccineScheduleItemModel.fromJson(Map<String, dynamic> j) =>
      ClinicVaccineScheduleItemModel(
        id: (j['id'] ?? '').toString(),
        clinicId: (j['clinicId'] ?? '').toString(),
        vaccineName: (j['vaccineName'] ?? '').toString(),
        doseLabel: (j['doseLabel'] ?? '').toString(),
        status: (j['status'] ?? 'Draft').toString(),
        version: (j['version'] as num?)?.toInt() ?? 1,
        sortOrder: (j['sortOrder'] as num?)?.toInt() ?? 100,
        scheduleNote: j['scheduleNote'] as String?,
        approvedByName: j['approvedByName'] as String?,
        approvedAt: j['approvedAt'] as String?,
      );

  final String id;
  final String clinicId;
  final String vaccineName;
  final String doseLabel;
  final String status;
  final int version;
  final int sortOrder;
  final String? scheduleNote;
  final String? approvedByName;
  final String? approvedAt;

  /// True only when a clinic Doctor explicitly approved the current version.
  bool get isApproved => status == 'Approved';
}

/// Patient vaccination dose record tracking due and given dates against an approved schedule item.
class PatientVaccinationModel {
  /// Creates a [PatientVaccinationModel].
  const PatientVaccinationModel({
    required this.id,
    required this.clinicId,
    required this.patientId,
    required this.scheduleItemId,
    required this.vaccineName,
    required this.doseLabel,
    required this.dueDate,
    required this.computedStatus,
    required this.daysOverdue,
    this.givenDate,
    this.lotOrBatch,
    this.notes,
    this.patientName,
    this.patientUhid,
  });

  /// Parses AppSync JSON into a [PatientVaccinationModel].
  factory PatientVaccinationModel.fromJson(Map<String, dynamic> j) =>
      PatientVaccinationModel(
        id: (j['id'] ?? '').toString(),
        clinicId: (j['clinicId'] ?? '').toString(),
        patientId: (j['patientId'] ?? '').toString(),
        scheduleItemId: (j['scheduleItemId'] ?? '').toString(),
        vaccineName: (j['vaccineName'] ?? '').toString(),
        doseLabel: (j['doseLabel'] ?? '').toString(),
        dueDate: (j['dueDate'] ?? '').toString(),
        computedStatus: (j['computedStatus'] ?? 'Due').toString(),
        daysOverdue: (j['daysOverdue'] as num?)?.toInt() ?? 0,
        givenDate: j['givenDate'] as String?,
        lotOrBatch: j['lotOrBatch'] as String?,
        notes: j['notes'] as String?,
        patientName: j['patientName'] as String?,
        patientUhid: j['patientUhid'] as String?,
      );

  final String id;
  final String clinicId;
  final String patientId;
  final String scheduleItemId;
  final String vaccineName;
  final String doseLabel;
  final String dueDate;
  final String computedStatus;
  final int daysOverdue;
  final String? givenDate;
  final String? lotOrBatch;
  final String? notes;
  final String? patientName;
  final String? patientUhid;
}
