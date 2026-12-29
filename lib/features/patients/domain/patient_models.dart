// File: lib/features/patients/domain/patient_models.dart
// Purpose: Domain models for Patient demographics, clinical history, and visit timeline.

/// Patient demographic record (identity fields may be DPDP-masked by the server).
class PatientModel {
  /// Creates a [PatientModel].
  const PatientModel({
    required this.id,
    required this.clinicId,
    required this.uhid,
    required this.name,
    required this.ageYears,
    required this.sex,
    required this.phone,
    this.address,
    this.emergencyContact,
    this.abhaNumber,
    this.dpdpConsentAt,
  });

  /// Parses a JSON map returned by the server.
  factory PatientModel.fromJson(Map<String, dynamic> json) => PatientModel(
    id: json['id'] as String? ?? '',
    clinicId: json['clinicId'] as String? ?? '',
    uhid: json['uhid'] as String? ?? '',
    name: json['name'] as String? ?? '',
    ageYears: (json['ageYears'] as num?)?.toInt() ?? 0,
    sex: json['sex'] as String? ?? 'Other',
    phone: json['phone'] as String? ?? '',
    address: json['address'] as String?,
    emergencyContact: json['emergencyContact'] as String?,
    abhaNumber: json['abhaNumber'] as String?,
    dpdpConsentAt: json['dpdpConsentAt'] as String?,
  );

  final String id;
  final String clinicId;
  final String uhid;
  final String name;
  final int ageYears;
  final String sex;
  final String phone;
  final String? address;
  final String? emergencyContact;
  final String? abhaNumber;
  final String? dpdpConsentAt;
}

/// Recorded patient allergy.
class AllergyModel {
  /// Creates an [AllergyModel].
  const AllergyModel({
    required this.id,
    required this.allergen,
    required this.type,
    required this.severity,
  });

  /// Parses a JSON map returned by the server.
  factory AllergyModel.fromJson(Map<String, dynamic> json) => AllergyModel(
    id: json['id'] as String? ?? '',
    allergen: json['allergen'] as String? ?? '',
    type: json['type'] as String? ?? 'Drug',
    severity: json['severity'] as String? ?? 'Mild',
  );

  final String id;
  final String allergen;
  final String type;
  final String severity;
}

/// Recorded chronic condition.
class ChronicConditionModel {
  /// Creates a [ChronicConditionModel].
  const ChronicConditionModel({
    required this.id,
    required this.conditionName,
    required this.status,
  });

  /// Parses a JSON map returned by the server.
  factory ChronicConditionModel.fromJson(Map<String, dynamic> json) =>
      ChronicConditionModel(
        id: json['id'] as String? ?? '',
        conditionName: json['conditionName'] as String? ?? '',
        status: json['status'] as String? ?? 'Active',
      );

  final String id;
  final String conditionName;
  final String status;
}

/// Recorded past illness, surgery, or hospitalization entry.
class PastHistoryModel {
  /// Creates a [PastHistoryModel].
  const PastHistoryModel({
    required this.id,
    required this.category,
    required this.description,
    this.yearOrDate,
    this.notes,
  });

  /// Parses a JSON map returned by the server.
  factory PastHistoryModel.fromJson(Map<String, dynamic> json) =>
      PastHistoryModel(
        id: json['id'] as String? ?? '',
        category: json['category'] as String? ?? 'PastIllness',
        description: json['description'] as String? ?? '',
        yearOrDate: json['yearOrDate'] as String?,
        notes: json['notes'] as String?,
      );

  final String id;
  final String category;
  final String description;
  final String? yearOrDate;
  final String? notes;
}

/// Visit summary item in the patient longitudinal timeline.
class VisitTimelineItem {
  /// Creates a [VisitTimelineItem].
  const VisitTimelineItem({
    required this.id,
    required this.version,
    required this.status,
    required this.chiefComplaint,
    required this.createdAt,
    this.historyNotes = '',
    this.examinationNotes = '',
    this.advice = '',
    this.followUpDate = '',
  });

  /// Parses a JSON map returned by the server.
  factory VisitTimelineItem.fromJson(Map<String, dynamic> json) =>
      VisitTimelineItem(
        id: json['id'] as String? ?? '',
        version: (json['version'] as num?)?.toInt() ?? 1,
        status: json['status'] as String? ?? 'Draft',
        chiefComplaint: json['chiefComplaint'] as String? ?? 'Consultation',
        createdAt: json['createdAt'] as String? ?? '',
        historyNotes: json['historyNotes'] as String? ?? '',
        examinationNotes: json['examinationNotes'] as String? ?? '',
        advice: json['advice'] as String? ?? '',
        followUpDate: json['followUpDate'] as String? ?? '',
      );

  final String id;
  final int version;
  final String status;
  final String chiefComplaint;
  final String createdAt;
  final String historyNotes;
  final String examinationNotes;
  final String advice;
  final String followUpDate;
}

/// Clinical history bundle for Nurse and Doctor roles.
class PatientClinicalHistory {
  /// Creates a [PatientClinicalHistory].
  const PatientClinicalHistory({
    this.allergies = const [],
    this.chronicConditions = const [],
    this.familyHistory = const [],
    this.currentMedicines = const [],
    this.pastHistory = const [],
    this.visits = const [],
  });

  final List<AllergyModel> allergies;
  final List<ChronicConditionModel> chronicConditions;
  final List<Map<String, dynamic>> familyHistory;
  final List<Map<String, dynamic>> currentMedicines;
  final List<PastHistoryModel> pastHistory;
  final List<VisitTimelineItem> visits;
}
