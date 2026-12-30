// File: lib/features/queue/data/queue_repository.dart
// Purpose: Queue and Appointment repository calling server-enforced AppSync operations.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../admin/data/branch_state.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/queue_models.dart';

/// Contract for OPD queue and appointment operations.
abstract class QueueRepository {
  /// Lists queue entries for the clinic (defaults to today IST on server).
  Future<List<QueueEntryModel>> listQueue({String? queueDate});

  /// Issues a walk-in or appointment token (server prevents duplicates in IST).
  Future<QueueEntryModel> createToken({
    required String patientId,
    required String doctorId,
    String? appointmentId,
  });

  /// Reschedules an existing scheduled appointment (Receptionist or Doctor).
  Future<void> rescheduleAppointment({
    required String appointmentId,
    required String scheduledAt,
    int? slotMinutes,
    String? reason,
  }) async {}

  /// Cancels an appointment cleanly (Receptionist or Doctor).
  Future<void> cancelAppointment({
    required String appointmentId,
    String? reason,
  }) async {}

  /// Updates queue status (`Waiting`, `InConsult`, `Done`, `NoShow`).
  Future<void> updateStatus({
    required String queueEntryId,
    required String status,
  });

  /// Lists appointments for the clinic.
  Future<List<AppointmentModel>> listAppointments();

  /// Schedules a new appointment.
  Future<void> createAppointment({
    required String patientId,
    required String doctorId,
    required String scheduledAt,
    String? reason,
  });
}

/// Amplify AppSync implementation of [QueueRepository].
class AmplifyQueueRepository implements QueueRepository {
  /// Creates an [AmplifyQueueRepository].
  AmplifyQueueRepository(this._amplify, [this._readBranchId]);

  final AmplifyService _amplify;
  final String? Function()? _readBranchId;

  @override
  Future<List<QueueEntryModel>> listQueue({String? queueDate}) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'query($d: String, $b: String) { listClinicQueueEntries(queueDate: $d, branchId: $b) }',
      fieldName: 'listClinicQueueEntries',
      variables: {
        if (queueDate != null) 'd': queueDate,
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
      },
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => QueueEntryModel.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  @override
  Future<QueueEntryModel> createToken({
    required String patientId,
    required String doctorId,
    String? appointmentId,
  }) async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document:
          r'mutation($p: ID!, $d: String!, $a: ID, $b: String) { createQueueToken(patientId: $p, doctorId: $d, appointmentId: $a, branchId: $b) }',
      fieldName: 'createQueueToken',
      variables: {
        'p': patientId,
        'd': doctorId,
        if (appointmentId != null && appointmentId.isNotEmpty)
          'a': appointmentId,
        if (branchId != null && branchId.isNotEmpty) 'b': branchId,
      },
      isMutation: true,
    );
    return QueueEntryModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<void> rescheduleAppointment({
    required String appointmentId,
    required String scheduledAt,
    int? slotMinutes,
    String? reason,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $at: String!, $m: Int, $r: String) { rescheduleAppointment(appointmentId: $id, scheduledAt: $at, slotMinutes: $m, reason: $r) }',
      fieldName: 'rescheduleAppointment',
      variables: {
        'id': appointmentId,
        'at': scheduledAt,
        if (slotMinutes != null) 'm': slotMinutes,
        if (reason != null && reason.isNotEmpty) 'r': reason,
      },
      isMutation: true,
    );
  }

  @override
  Future<void> cancelAppointment({
    required String appointmentId,
    String? reason,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $r: String) { cancelAppointment(appointmentId: $id, reason: $r) }',
      fieldName: 'cancelAppointment',
      variables: {
        'id': appointmentId,
        if (reason != null && reason.isNotEmpty) 'r': reason,
      },
      isMutation: true,
    );
  }

  @override
  Future<void> updateStatus({
    required String queueEntryId,
    required String status,
  }) async {
    await _amplify.executeGraphQL(
      document:
          r'mutation($id: ID!, $s: String!) { updateQueueEntryStatus(queueEntryId: $id, status: $s) }',
      fieldName: 'updateQueueEntryStatus',
      variables: {'id': queueEntryId, 's': status},
      isMutation: true,
    );
  }

  @override
  Future<List<AppointmentModel>> listAppointments() async {
    final branchId = _readBranchId?.call();
    final data = await _amplify.executeGraphQL(
      document: r'query($b: String) { listClinicAppointments(branchId: $b) }',
      fieldName: 'listClinicAppointments',
      variables: {if (branchId != null && branchId.isNotEmpty) 'b': branchId},
    );
    return (data as List<dynamic>? ?? [])
        .map(
          (e) => AppointmentModel.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  @override
  Future<void> createAppointment({
    required String patientId,
    required String doctorId,
    required String scheduledAt,
    String? reason,
  }) async {
    final branchId = _readBranchId?.call();
    await _amplify.executeGraphQL(
      document:
          r'mutation($p: AWSJSON!) { createAppointmentRecord(payloadJson: $p) }',
      fieldName: 'createAppointmentRecord',
      variables: {
        'p': jsonEncode({
          'patientId': patientId,
          'doctorId': doctorId,
          'scheduledAt': scheduledAt,
          if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
          if (reason != null && reason.isNotEmpty) 'reason': reason,
        }),
      },
      isMutation: true,
    );
  }
}

/// Repository provider for queue & appointments.
final queueRepositoryProvider = Provider<QueueRepository>(
  (ref) => AmplifyQueueRepository(
    ref.watch(amplifyServiceProvider),
    () => ref.read(activeBranchIdProvider),
  ),
);

/// Reactive live queue provider scoped to the signed-in session and branch.
final queueListProvider = FutureProvider.autoDispose<List<QueueEntryModel>>((
  ref,
) {
  final session = ref.watch(authControllerProvider).valueOrNull;
  ref.watch(activeBranchIdProvider);
  if (session == null) return const [];
  return ref.watch(queueRepositoryProvider).listQueue();
});

/// Reactive clinic appointments & follow-ups provider scoped to session and branch.
final appointmentListProvider =
    FutureProvider.autoDispose<List<AppointmentModel>>((ref) {
      final session = ref.watch(authControllerProvider).valueOrNull;
      ref.watch(activeBranchIdProvider);
      if (session == null) return const [];
      return ref.watch(queueRepositoryProvider).listAppointments();
    });
