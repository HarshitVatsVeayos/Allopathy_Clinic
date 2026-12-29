// File: lib/features/queue/domain/queue_models.dart
// Purpose: Domain models for OPD QueueEntry and Appointment records.

import '../../../core/widgets/veayos_token_card.dart';

/// OPD queue entry for a single patient visit on an IST date.
class QueueEntryModel {
  /// Creates a [QueueEntryModel].
  const QueueEntryModel({
    required this.id,
    required this.patientId,
    required this.doctorId,
    required this.tokenNumber,
    required this.queueDate,
    required this.status,
  });

  /// Parses a JSON map returned by the server.
  factory QueueEntryModel.fromJson(Map<String, dynamic> json) =>
      QueueEntryModel(
        id: json['id'] as String? ?? '',
        patientId: json['patientId'] as String? ?? '',
        doctorId: json['doctorId'] as String? ?? '',
        tokenNumber: json['tokenNumber'] as String? ?? '',
        queueDate: json['queueDate'] as String? ?? '',
        status: json['status'] as String? ?? 'Waiting',
      );

  final String id;
  final String patientId;
  final String doctorId;
  final String tokenNumber;
  final String queueDate;
  final String status;

  /// Maps server status string to [VeayosTokenStatus] for UI rendering.
  VeayosTokenStatus get tokenStatus => switch (status) {
    'InConsult' => VeayosTokenStatus.inConsult,
    'Done' => VeayosTokenStatus.done,
    'NoShow' => VeayosTokenStatus.noshow,
    _ => VeayosTokenStatus.waiting,
  };
}

/// Scheduled clinic appointment.
class AppointmentModel {
  /// Creates an [AppointmentModel].
  const AppointmentModel({
    required this.id,
    required this.patientId,
    required this.doctorId,
    required this.scheduledAt,
    required this.status,
    this.reason,
  });

  /// Parses a JSON map returned by the server.
  factory AppointmentModel.fromJson(Map<String, dynamic> json) =>
      AppointmentModel(
        id: json['id'] as String? ?? '',
        patientId: json['patientId'] as String? ?? '',
        doctorId: json['doctorId'] as String? ?? '',
        scheduledAt: json['scheduledAt'] as String? ?? '',
        status: json['status'] as String? ?? 'Scheduled',
        reason: json['reason'] as String?,
      );

  final String id;
  final String patientId;
  final String doctorId;
  final String scheduledAt;
  final String status;
  final String? reason;
}
