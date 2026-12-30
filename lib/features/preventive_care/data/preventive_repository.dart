// File: lib/features/preventive_care/data/preventive_repository.dart
// Purpose: Repository and Riverpod providers for Diabetes/BP follow-ups and Doctor-approved clinic vaccines.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/preventive_models.dart';
import '../domain/vaccine_models.dart';

/// Contract for Diabetes/BP follow-up tracking and clinic vaccination management.
abstract class PreventiveRepository {
  /// Fetches patient summary with chronological BP/sugar vitals, labs, and review plans.
  Future<ChronicCarePatientSummaryModel> getPatientSummary(String patientId);

  /// Saves or updates a Diabetes/BP follow-up plan (`targetNote` is Doctor-only on server).
  Future<ChronicFollowUpPlanModel> saveFollowUpPlan({
    String? planId,
    required String patientId,
    required String program,
    required String nextReviewDate,
    String status = 'Active',
    String? lastReviewedAt,
    String? targetNote,
    String? notes,
  });

  /// Lists clinic overdue or due-soon Diabetes/BP follow-up plans.
  Future<List<ChronicOverdueItemModel>> listOverdueFollowUps({
    String program = 'All',
    String filter = 'Overdue',
  });

  /// Lists editable clinic vaccination schedule rows (never pre-seeded).
  Future<List<ClinicVaccineScheduleItemModel>> listClinicVaccineSchedule();

  /// Creates or edits a clinic vaccination schedule row (resets status to Draft on server).
  Future<ClinicVaccineScheduleItemModel> saveClinicVaccineScheduleItem({
    String? scheduleId,
    required String vaccineName,
    required String doseLabel,
    String? scheduleNote,
    int sortOrder = 100,
  });

  /// Approves or archives a clinic vaccination schedule item (Doctor only on server).
  Future<ClinicVaccineScheduleItemModel> approveClinicVaccineScheduleItem({
    required String scheduleId,
    String decision = 'Approved',
  });

  /// Lists patient vaccinations (for one patient or clinic-wide when [patientId] is null).
  Future<List<PatientVaccinationModel>> listPatientVaccinations({
    String? patientId,
  });

  /// Assigns an approved clinic vaccine row with dueDate or records givenDate.
  Future<PatientVaccinationModel> recordPatientVaccination({
    String? vaccinationId,
    required String patientId,
    String? scheduleItemId,
    required String dueDate,
    String? givenDate,
    String? lotOrBatch,
    String? notes,
  });
}

/// Amplify AppSync implementation of [PreventiveRepository].
class AmplifyPreventiveRepository implements PreventiveRepository {
  /// Creates an [AmplifyPreventiveRepository].
  AmplifyPreventiveRepository(this._amplify);

  final AmplifyService _amplify;

  @override
  Future<ChronicCarePatientSummaryModel> getPatientSummary(
    String patientId,
  ) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'query($p: ID!) { getChronicCarePatientSummary(patientId: $p) }',
      fieldName: 'getChronicCarePatientSummary',
      variables: {'p': patientId},
    );
    return ChronicCarePatientSummaryModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<ChronicFollowUpPlanModel> saveFollowUpPlan({
    String? planId,
    required String patientId,
    required String program,
    required String nextReviewDate,
    String status = 'Active',
    String? lastReviewedAt,
    String? targetNote,
    String? notes,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { saveChronicFollowUpPlan(payloadJson: $p) }',
      fieldName: 'saveChronicFollowUpPlan',
      variables: {
        'p': jsonEncode({
          if (planId != null && planId.isNotEmpty) 'planId': planId,
          'patientId': patientId,
          'program': program,
          'nextReviewDate': nextReviewDate.trim(),
          'status': status,
          if (lastReviewedAt != null && lastReviewedAt.trim().isNotEmpty)
            'lastReviewedAt': lastReviewedAt.trim(),
          if (targetNote != null) 'targetNote': targetNote.trim(),
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        }),
      },
      isMutation: true,
    );
    return ChronicFollowUpPlanModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<List<ChronicOverdueItemModel>> listOverdueFollowUps({
    String program = 'All',
    String filter = 'Overdue',
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'query($pg: String, $f: String) { listChronicOverdueFollowUps(program: $pg, filter: $f) }',
      fieldName: 'listChronicOverdueFollowUps',
      variables: {'pg': program, 'f': filter},
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => ChronicOverdueItemModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
  }

  @override
  Future<List<ClinicVaccineScheduleItemModel>>
  listClinicVaccineSchedule() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listClinicVaccineSchedule }',
      fieldName: 'listClinicVaccineSchedule',
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => ClinicVaccineScheduleItemModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
  }

  @override
  Future<ClinicVaccineScheduleItemModel> saveClinicVaccineScheduleItem({
    String? scheduleId,
    required String vaccineName,
    required String doseLabel,
    String? scheduleNote,
    int sortOrder = 100,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { saveClinicVaccineScheduleItem(payloadJson: $p) }',
      fieldName: 'saveClinicVaccineScheduleItem',
      variables: {
        'p': jsonEncode({
          if (scheduleId != null && scheduleId.isNotEmpty)
            'scheduleId': scheduleId,
          'vaccineName': vaccineName.trim(),
          'doseLabel': doseLabel.trim(),
          if (scheduleNote != null && scheduleNote.trim().isNotEmpty)
            'scheduleNote': scheduleNote.trim(),
          'sortOrder': sortOrder,
        }),
      },
      isMutation: true,
    );
    return ClinicVaccineScheduleItemModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<ClinicVaccineScheduleItemModel> approveClinicVaccineScheduleItem({
    required String scheduleId,
    String decision = 'Approved',
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $d: String) { approveClinicVaccineScheduleItem(scheduleId: $id, decision: $d) }',
      fieldName: 'approveClinicVaccineScheduleItem',
      variables: {'id': scheduleId, 'd': decision},
      isMutation: true,
    );
    return ClinicVaccineScheduleItemModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<List<PatientVaccinationModel>> listPatientVaccinations({
    String? patientId,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'query($p: ID) { listClinicPatientVaccinations(patientId: $p) }',
      fieldName: 'listClinicPatientVaccinations',
      variables: {'p': patientId},
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => PatientVaccinationModel.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
  }

  @override
  Future<PatientVaccinationModel> recordPatientVaccination({
    String? vaccinationId,
    required String patientId,
    String? scheduleItemId,
    required String dueDate,
    String? givenDate,
    String? lotOrBatch,
    String? notes,
  }) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { recordPatientVaccination(payloadJson: $p) }',
      fieldName: 'recordPatientVaccination',
      variables: {
        'p': jsonEncode({
          if (vaccinationId != null && vaccinationId.isNotEmpty)
            'vaccinationId': vaccinationId,
          'patientId': patientId,
          if (scheduleItemId != null && scheduleItemId.isNotEmpty)
            'scheduleItemId': scheduleItemId,
          'dueDate': dueDate.trim(),
          if (givenDate != null && givenDate.trim().isNotEmpty)
            'givenDate': givenDate.trim(),
          if (lotOrBatch != null && lotOrBatch.trim().isNotEmpty)
            'lotOrBatch': lotOrBatch.trim(),
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        }),
      },
      isMutation: true,
    );
    return PatientVaccinationModel.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }
}

/// Repository provider for Diabetes/BP follow-up and vaccination schedule operations.
final preventiveRepositoryProvider = Provider<PreventiveRepository>(
  (ref) => AmplifyPreventiveRepository(ref.watch(amplifyServiceProvider)),
);

/// Clinic overdue Diabetes/BP follow-up provider scoped by filter (`Overdue`, `DueSoon`, `All`).
final overdueFollowUpsProvider = FutureProvider.autoDispose
    .family<List<ChronicOverdueItemModel>, ({String program, String filter})>((
      ref,
      arg,
    ) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      if (session == null ||
          (session.role != ClinicRole.doctor &&
              session.role != ClinicRole.nurse)) {
        return const [];
      }
      return ref
          .watch(preventiveRepositoryProvider)
          .listOverdueFollowUps(program: arg.program, filter: arg.filter);
    });

/// Clinic vaccination schedule provider scoped to Doctor & Nurse.
final clinicVaccineScheduleProvider =
    FutureProvider.autoDispose<List<ClinicVaccineScheduleItemModel>>((
      ref,
    ) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      if (session == null ||
          (session.role != ClinicRole.doctor &&
              session.role != ClinicRole.nurse)) {
        return const [];
      }
      return ref
          .watch(preventiveRepositoryProvider)
          .listClinicVaccineSchedule();
    });
