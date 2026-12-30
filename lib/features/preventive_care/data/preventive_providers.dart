// File: lib/features/preventive_care/data/preventive_providers.dart
// Purpose: Auto-disposing Riverpod providers for patient chronic summaries and vaccination records.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/preventive_models.dart';
import '../domain/vaccine_models.dart';
import 'preventive_repository.dart';

/// Fetches chronological Diabetes/BP readings, labs, and review plans for [patientId].
final chronicPatientSummaryProvider = FutureProvider.autoDispose
    .family<ChronicCarePatientSummaryModel?, String>((ref, patientId) async {
      if (patientId.trim().isEmpty) return null;
      final session = ref.watch(authControllerProvider).valueOrNull;
      if (session == null ||
          (session.role != ClinicRole.doctor &&
              session.role != ClinicRole.nurse)) {
        return null;
      }
      return ref
          .watch(preventiveRepositoryProvider)
          .getPatientSummary(patientId);
    });

/// Fetches patient vaccinations for [patientId] or clinic-wide when null/empty.
final patientVaccinationsProvider = FutureProvider.autoDispose
    .family<List<PatientVaccinationModel>, String?>((ref, patientId) async {
      final session = ref.watch(authControllerProvider).valueOrNull;
      if (session == null ||
          (session.role != ClinicRole.doctor &&
              session.role != ClinicRole.nurse)) {
        return const [];
      }
      final pid = (patientId == null || patientId.trim().isEmpty)
          ? null
          : patientId.trim();
      return ref
          .watch(preventiveRepositoryProvider)
          .listPatientVaccinations(patientId: pid);
    });
