// File: lib/features/patients/data/patient_repository.dart
// Purpose: Patient repository communicating with server-enforced AppSync operations.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/patient_models.dart';

/// Contract for patient demographics and clinical history access.
abstract class PatientRepository {
  /// Lists patients belonging to the signed-in user's clinic.
  Future<List<PatientModel>> listPatients();

  /// Creates a new patient record (requires explicit DPDP consent).
  Future<PatientModel> createPatient({
    required String uhid,
    required String name,
    required int ageYears,
    required String sex,
    required String phone,
    String? address,
    String? emergencyContact,
    String? abhaNumber,
    bool consentAccepted = true,
  });

  /// Updates an existing patient record's demographics (Receptionist or Doctor).
  Future<PatientModel> updatePatient({
    required String patientId,
    String? uhid,
    String? name,
    int? ageYears,
    String? sex,
    String? phone,
    String? address,
    String? emergencyContact,
    String? abhaNumber,
  }) => throw UnimplementedError();

  /// Adds a past illness, surgery, or hospitalization record (Doctor only).
  Future<void> addPastHistory({
    required String patientId,
    required String category,
    required String description,
    String? yearOrDate,
    String? notes,
  }) async {}

  /// Loads clinical history & visit timeline (Doctor only).
  Future<PatientClinicalHistory> getClinicalHistory(String patientId);

  /// Adds an allergy (Doctor only).
  Future<void> addAllergy({
    required String patientId,
    required String allergen,
    required String type,
    required String severity,
  });

  /// Adds a chronic condition (Doctor only).
  Future<void> addChronicCondition({
    required String patientId,
    required String conditionName,
    required String status,
  });

  /// Adds a family history item (Doctor only).
  Future<void> addFamilyHistory({
    required String patientId,
    required String relation,
    required String condition,
  });

  /// Adds a current medicine item (Doctor only).
  Future<void> addCurrentMedicine({
    required String patientId,
    required String medicineName,
    required String dose,
    required String frequency,
  });
}

/// Amplify AppSync implementation of [PatientRepository].
class AmplifyPatientRepository implements PatientRepository {
  /// Creates an [AmplifyPatientRepository].
  AmplifyPatientRepository(this._amplify);

  final AmplifyService _amplify;

  @override
  Future<List<PatientModel>> listPatients() async {
    final data = await _amplify.executeGraphQL(
      document: 'query { listClinicPatients }',
      fieldName: 'listClinicPatients',
    );
    final list = (data as List<dynamic>? ?? []);
    return list
        .map((e) => PatientModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<PatientModel> createPatient({
    required String uhid,
    required String name,
    required int ageYears,
    required String sex,
    required String phone,
    String? address,
    String? emergencyContact,
    String? abhaNumber,
    bool consentAccepted = true,
  }) async {
    final payload = jsonEncode({
      'uhid': uhid,
      'name': name,
      'ageYears': ageYears,
      'sex': sex,
      'phone': phone,
      if (address != null && address.isNotEmpty) 'address': address,
      if (emergencyContact != null && emergencyContact.isNotEmpty)
        'emergencyContact': emergencyContact,
      if (abhaNumber != null && abhaNumber.isNotEmpty) 'abhaNumber': abhaNumber,
      'consentAccepted': consentAccepted,
    });
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createPatientRecord(payloadJson: $p) }',
      fieldName: 'createPatientRecord',
      variables: {'p': payload},
      isMutation: true,
    );
    return PatientModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<PatientModel> updatePatient({
    required String patientId,
    String? uhid,
    String? name,
    int? ageYears,
    String? sex,
    String? phone,
    String? address,
    String? emergencyContact,
    String? abhaNumber,
  }) async {
    final payload = jsonEncode({
      if (uhid != null && uhid.isNotEmpty) 'uhid': uhid,
      if (name != null && name.isNotEmpty) 'name': name,
      if (ageYears != null) 'ageYears': ageYears,
      if (sex != null && sex.isNotEmpty) 'sex': sex,
      if (phone != null && phone.isNotEmpty) 'phone': phone,
      if (address != null) 'address': address,
      if (emergencyContact != null) 'emergencyContact': emergencyContact,
      if (abhaNumber != null) 'abhaNumber': abhaNumber,
    });
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $p: AWSJSON!) { updatePatientRecord(patientId: $id, payloadJson: $p) }',
      fieldName: 'updatePatientRecord',
      variables: {'id': patientId, 'p': payload},
      isMutation: true,
    );
    return PatientModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<void> addPastHistory({
    required String patientId,
    required String category,
    required String description,
    String? yearOrDate,
    String? notes,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { addPastHistoryRecord(payloadJson: $p) }',
      fieldName: 'addPastHistoryRecord',
      variables: {
        'p': jsonEncode({
          'patientId': patientId,
          'category': category,
          'description': description,
          if (yearOrDate != null && yearOrDate.isNotEmpty)
            'yearOrDate': yearOrDate,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        }),
      },
      isMutation: true,
    );
  }

  @override
  Future<PatientClinicalHistory> getClinicalHistory(String patientId) async {
    final data = await _amplify.executeGraphQL(
      document:
          r'query($id: ID!) { getPatientClinicalHistory(patientId: $id) }',
      fieldName: 'getPatientClinicalHistory',
      variables: {'id': patientId},
    );
    final map = Map<String, dynamic>.from(data as Map? ?? {});
    return PatientClinicalHistory(
      allergies: (map['allergies'] as List<dynamic>? ?? [])
          .map(
            (e) => AllergyModel.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      chronicConditions: (map['chronicConditions'] as List<dynamic>? ?? [])
          .map(
            (e) => ChronicConditionModel.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
      familyHistory: (map['familyHistory'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      currentMedicines: (map['currentMedicines'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      pastHistory: (map['pastHistory'] as List<dynamic>? ?? [])
          .map(
            (e) =>
                PastHistoryModel.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      visits: (map['visits'] as List<dynamic>? ?? [])
          .map(
            (e) =>
                VisitTimelineItem.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
    );
  }

  @override
  Future<void> addAllergy({
    required String patientId,
    required String allergen,
    required String type,
    required String severity,
  }) async {
    await _amplify.executeGraphQL(
      document: r'mutation($p: AWSJSON!) { addAllergyRecord(payloadJson: $p) }',
      fieldName: 'addAllergyRecord',
      variables: {
        'p': jsonEncode({
          'patientId': patientId,
          'allergen': allergen,
          'type': type,
          'severity': severity,
        }),
      },
      isMutation: true,
    );
  }

  @override
  Future<void> addChronicCondition({
    required String patientId,
    required String conditionName,
    required String status,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { addChronicConditionRecord(payloadJson: $p) }',
      fieldName: 'addChronicConditionRecord',
      variables: {
        'p': jsonEncode({
          'patientId': patientId,
          'conditionName': conditionName,
          'status': status,
        }),
      },
      isMutation: true,
    );
  }

  @override
  Future<void> addFamilyHistory({
    required String patientId,
    required String relation,
    required String condition,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { addFamilyHistoryRecord(payloadJson: $p) }',
      fieldName: 'addFamilyHistoryRecord',
      variables: {
        'p': jsonEncode({
          'patientId': patientId,
          'relation': relation,
          'condition': condition,
        }),
      },
      isMutation: true,
    );
  }

  @override
  Future<void> addCurrentMedicine({
    required String patientId,
    required String medicineName,
    required String dose,
    required String frequency,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { addCurrentMedicineRecord(payloadJson: $p) }',
      fieldName: 'addCurrentMedicineRecord',
      variables: {
        'p': jsonEncode({
          'patientId': patientId,
          'medicineName': medicineName,
          'dose': dose,
          'frequency': frequency,
          'isActive': true,
        }),
      },
      isMutation: true,
    );
  }
}

/// Repository provider for patient operations.
final patientRepositoryProvider = Provider<PatientRepository>(
  (ref) => AmplifyPatientRepository(ref.watch(amplifyServiceProvider)),
);

/// Reactive patient list provider scoped to the signed-in session (clears cache on sign-out/clinic switch).
final patientListProvider = FutureProvider.autoDispose<List<PatientModel>>((
  ref,
) {
  final session = ref.watch(authControllerProvider).valueOrNull;
  if (session == null || session.role == ClinicRole.platformAdmin) {
    return const [];
  }
  return ref.watch(patientRepositoryProvider).listPatients();
});
