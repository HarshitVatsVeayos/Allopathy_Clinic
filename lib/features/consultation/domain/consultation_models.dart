// File: lib/features/consultation/domain/consultation_models.dart
// Purpose: Domain models for Consultation draft, sync state, templates, and ICD-10 lookup.

/// Note entry mode remembered per doctor.
enum ConsultationNoteMode {
  structured('Structured'),
  freeText('FreeText');

  const ConsultationNoteMode(this.wireValue);
  final String wireValue;

  /// Parses wire value into [ConsultationNoteMode].
  static ConsultationNoteMode fromWire(String? value) => value == 'FreeText'
      ? ConsultationNoteMode.freeText
      : ConsultationNoteMode.structured;
}

/// Real local autosave & remote sync state shown in the commit bar.
enum ConsultationSyncStatus { synced, savedLocallyQueued, syncing, syncError }

/// Draft prescription line inside the Consultation workspace.
class DraftRxLine {
  /// Creates a [DraftRxLine].
  const DraftRxLine({
    required this.medicineId,
    required this.medicineName,
    required this.genericName,
    required this.drugClass,
    this.strength = '',
    this.form = 'Tablet',
    required this.dose,
    this.route = 'Oral',
    required this.frequency,
    this.mealTiming = 'After food',
    required this.durationDays,
    required this.quantity,
    this.instructions = '',
  });

  /// Parses a JSON map into [DraftRxLine].
  factory DraftRxLine.fromJson(Map<String, dynamic> json) => DraftRxLine(
    medicineId: json['medicineId'] as String? ?? '',
    medicineName: json['medicineName'] as String? ?? '',
    genericName: json['genericName'] as String? ?? '',
    drugClass: json['drugClass'] as String? ?? '',
    strength: json['strength'] as String? ?? '',
    form: json['form'] as String? ?? 'Tablet',
    dose: json['dose'] as String? ?? '',
    route: json['route'] as String? ?? 'Oral',
    frequency: json['frequency'] as String? ?? '1-0-1',
    mealTiming: json['mealTiming'] as String? ?? 'After food',
    durationDays: (json['durationDays'] as num?)?.toInt() ?? 5,
    quantity: (json['quantity'] as num?)?.toInt() ?? 10,
    instructions: json['instructions'] as String? ?? '',
  );

  /// Serializes this line to JSON.
  Map<String, dynamic> toJson() => {
    'medicineId': medicineId,
    'medicineName': medicineName,
    'genericName': genericName,
    'drugClass': drugClass,
    'strength': strength,
    'form': form,
    'dose': dose,
    'route': route,
    'frequency': frequency,
    'durationDays': durationDays,
    'quantity': quantity,
    'dispensedQuantity': 0,
    'mealTiming': mealTiming,
    'instructions': instructions,
  };

  final String medicineId;
  final String medicineName;
  final String genericName;
  final String drugClass;
  final String strength;
  final String form;
  final String dose;
  final String route;
  final String frequency;
  final int durationDays;
  final int quantity;
  final String mealTiming;
  final String instructions;
}

/// Full consultation draft across all 5 tabs, persisted in encrypted local storage.
class ConsultationDraft {
  /// Creates a [ConsultationDraft].
  const ConsultationDraft({
    required this.patientId,
    this.visitId,
    this.visitVersion = 1,
    this.visitStatus = 'Draft',
    this.noteMode = ConsultationNoteMode.structured,
    this.chiefComplaint = '',
    this.onset = '',
    this.duration = '',
    this.severity = '',
    this.aggravatingFactors = '',
    this.relievingFactors = '',
    this.complaintsFreeText = '',
    this.historyNotes = '',
    this.examinationNotes = '',
    this.diagnosisText = '',
    this.icd10Code = '',
    this.investigationsAdvised = '',
    this.advice = '',
    this.followUpDate = '',
    this.privateNoteText = '',
    this.allergyOverrideReason = '',
    this.rxLines = const [],
    this.noMedicines = false,
    this.noFollowUp = false,
    this.updatedAtIso = '',
    this.queuedForSync = false,
  });

  /// Parses a JSON map from encrypted local storage.
  factory ConsultationDraft.fromJson(Map<String, dynamic> json) =>
      ConsultationDraft(
        patientId: json['patientId'] as String? ?? '',
        visitId: json['visitId'] as String?,
        visitVersion: (json['visitVersion'] as num?)?.toInt() ?? 1,
        visitStatus: json['visitStatus'] as String? ?? 'Draft',
        noteMode: ConsultationNoteMode.fromWire(json['noteMode'] as String?),
        chiefComplaint: json['chiefComplaint'] as String? ?? '',
        onset: json['onset'] as String? ?? '',
        duration: json['duration'] as String? ?? '',
        severity: json['severity'] as String? ?? '',
        aggravatingFactors: json['aggravatingFactors'] as String? ?? '',
        relievingFactors: json['relievingFactors'] as String? ?? '',
        complaintsFreeText: json['complaintsFreeText'] as String? ?? '',
        historyNotes: json['historyNotes'] as String? ?? '',
        examinationNotes: json['examinationNotes'] as String? ?? '',
        diagnosisText: json['diagnosisText'] as String? ?? '',
        icd10Code: json['icd10Code'] as String? ?? '',
        investigationsAdvised: json['investigationsAdvised'] as String? ?? '',
        advice: json['advice'] as String? ?? '',
        followUpDate: json['followUpDate'] as String? ?? '',
        privateNoteText: json['privateNoteText'] as String? ?? '',
        allergyOverrideReason: json['allergyOverrideReason'] as String? ?? '',
        rxLines: (json['rxLines'] as List<dynamic>? ?? [])
            .map(
              (e) => DraftRxLine.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(),
        noMedicines: json['noMedicines'] as bool? ?? false,
        noFollowUp: json['noFollowUp'] as bool? ?? false,
        updatedAtIso: json['updatedAtIso'] as String? ?? '',
        queuedForSync: json['queuedForSync'] as bool? ?? false,
      );

  /// Serializes the draft to JSON.
  Map<String, dynamic> toJson() => {
    'patientId': patientId,
    if (visitId != null) 'visitId': visitId,
    'visitVersion': visitVersion,
    'visitStatus': visitStatus,
    'noteMode': noteMode.wireValue,
    'chiefComplaint': chiefComplaint,
    'onset': onset,
    'duration': duration,
    'severity': severity,
    'aggravatingFactors': aggravatingFactors,
    'relievingFactors': relievingFactors,
    'complaintsFreeText': complaintsFreeText,
    'historyNotes': historyNotes,
    'examinationNotes': examinationNotes,
    'diagnosisText': diagnosisText,
    'icd10Code': icd10Code,
    'investigationsAdvised': investigationsAdvised,
    'advice': advice,
    'followUpDate': followUpDate,
    'privateNoteText': privateNoteText,
    'allergyOverrideReason': allergyOverrideReason,
    'rxLines': rxLines.map((e) => e.toJson()).toList(),
    'noMedicines': noMedicines,
    'noFollowUp': noFollowUp,
    'updatedAtIso': updatedAtIso,
    'queuedForSync': queuedForSync,
  };

  /// Returns a modified copy of this draft.
  ConsultationDraft copyWith({
    String? visitId,
    bool clearVisitId = false,
    int? visitVersion,
    String? visitStatus,
    ConsultationNoteMode? noteMode,
    String? chiefComplaint,
    String? onset,
    String? duration,
    String? severity,
    String? aggravatingFactors,
    String? relievingFactors,
    String? complaintsFreeText,
    String? historyNotes,
    String? examinationNotes,
    String? diagnosisText,
    String? icd10Code,
    String? investigationsAdvised,
    String? advice,
    String? followUpDate,
    String? privateNoteText,
    String? allergyOverrideReason,
    List<DraftRxLine>? rxLines,
    bool? noMedicines,
    bool? noFollowUp,
    String? updatedAtIso,
    bool? queuedForSync,
  }) => ConsultationDraft(
    patientId: patientId,
    visitId: clearVisitId ? null : (visitId ?? this.visitId),
    visitVersion: visitVersion ?? this.visitVersion,
    visitStatus: visitStatus ?? this.visitStatus,
    noteMode: noteMode ?? this.noteMode,
    chiefComplaint: chiefComplaint ?? this.chiefComplaint,
    onset: onset ?? this.onset,
    duration: duration ?? this.duration,
    severity: severity ?? this.severity,
    aggravatingFactors: aggravatingFactors ?? this.aggravatingFactors,
    relievingFactors: relievingFactors ?? this.relievingFactors,
    complaintsFreeText: complaintsFreeText ?? this.complaintsFreeText,
    historyNotes: historyNotes ?? this.historyNotes,
    examinationNotes: examinationNotes ?? this.examinationNotes,
    diagnosisText: diagnosisText ?? this.diagnosisText,
    icd10Code: icd10Code ?? this.icd10Code,
    investigationsAdvised: investigationsAdvised ?? this.investigationsAdvised,
    advice: advice ?? this.advice,
    followUpDate: followUpDate ?? this.followUpDate,
    privateNoteText: privateNoteText ?? this.privateNoteText,
    allergyOverrideReason: allergyOverrideReason ?? this.allergyOverrideReason,
    rxLines: rxLines ?? this.rxLines,
    noMedicines: noMedicines ?? this.noMedicines,
    noFollowUp: noFollowUp ?? this.noFollowUp,
    updatedAtIso: updatedAtIso ?? this.updatedAtIso,
    queuedForSync: queuedForSync ?? this.queuedForSync,
  );

  final String patientId;
  final String? visitId;
  final int visitVersion;
  final String visitStatus;
  final ConsultationNoteMode noteMode;
  final String chiefComplaint;
  final String onset;
  final String duration;
  final String severity;
  final String aggravatingFactors;
  final String relievingFactors;
  final String complaintsFreeText;
  final String historyNotes;
  final String examinationNotes;
  final String diagnosisText;
  final String icd10Code;
  final String investigationsAdvised;
  final String advice;
  final String followUpDate;
  final String privateNoteText;
  final String allergyOverrideReason;
  final List<DraftRxLine> rxLines;
  final bool noMedicines;
  final bool noFollowUp;
  final String updatedAtIso;
  final bool queuedForSync;
}

/// Doctor's reusable consultation & prescription template.
class PrescriptionTemplateModel {
  /// Creates a [PrescriptionTemplateModel].
  const PrescriptionTemplateModel({
    required this.id,
    required this.name,
    required this.advice,
    required this.items,
  });

  /// Parses a JSON map from the server.
  factory PrescriptionTemplateModel.fromJson(Map<String, dynamic> json) {
    final rawItems = json['itemsJson'];
    final List<dynamic> list = rawItems is List ? rawItems : const <dynamic>[];
    return PrescriptionTemplateModel(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      advice: json['advice'] as String? ?? '',
      items: list
          .map((e) => DraftRxLine.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }

  final String id;
  final String name;
  final String advice;
  final List<DraftRxLine> items;
}

/// Single entry from a user-provided ICD-10 code list.
class Icd10Entry {
  /// Creates an [Icd10Entry].
  const Icd10Entry({required this.code, required this.title});

  final String code;
  final String title;
}
