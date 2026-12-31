// File: lib/features/queue/presentation/queue_appointments_panel.dart
// Purpose: Scheduled appointments & follow-ups list with Check-in, Reschedule, and Cancel controls.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../patients/domain/patient_models.dart';
import '../domain/queue_models.dart';

/// Displays clinic appointments with status chips and Check In / Reschedule / Cancel actions.
class QueueAppointmentsPanel extends StatelessWidget {
  /// Creates a [QueueAppointmentsPanel].
  const QueueAppointmentsPanel({
    super.key,
    required this.appointments,
    required this.isLoading,
    required this.errorMessage,
    required this.connectionState,
    required this.patientMap,
    required this.onRetry,
    required this.onCheckIn,
    required this.onReschedule,
    required this.onCancel,
  });

  final List<AppointmentModel> appointments;
  final bool isLoading;
  final String? errorMessage;
  final VeayosConnectionState connectionState;
  final Map<String, PatientModel> patientMap;
  final VoidCallback onRetry;
  final void Function(AppointmentModel appt) onCheckIn;
  final Future<void> Function(
    AppointmentModel appt,
    String nextScheduledAt,
    String reason,
  )
  onReschedule;
  final Future<void> Function(AppointmentModel appt, String reason) onCancel;

  VeayosChipTone _statusTone(String status) => switch (status) {
    'CheckedIn' => VeayosChipTone.accent,
    'Completed' => VeayosChipTone.success,
    'Cancelled' => VeayosChipTone.critical,
    _ => VeayosChipTone.brand,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final isOffline = connectionState == VeayosConnectionState.offline;
    return VeayosSectionCard(
      title: 'Scheduled Appointments & Follow-ups',
      child: VeayosStateView(
        isLoading: isLoading,
        isEmpty: appointments.isEmpty,
        connectionState: connectionState,
        errorMessage: errorMessage,
        emptyTitle: 'No appointments',
        emptyMessage: 'Booked appointments and follow-ups appear here.',
        onRetry: onRetry,
        child: Column(
          children: [
            for (final a in appointments)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: VeayosSpace.s2),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final info = Row(
                      children: [
                        VeayosChip(
                          label: a.status,
                          tone: _statusTone(a.status),
                        ),
                        const SizedBox(width: VeayosSpace.s3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                patientMap[a.patientId]?.name ?? a.patientId,
                                style: VeayosTypography.bodySmall.copyWith(
                                  color: c.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${a.scheduledAt} · ${a.reason ?? 'Consultation'}',
                                style: VeayosTypography.caption.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                    final actions = a.status == 'Scheduled'
                        ? Wrap(
                            spacing: VeayosSpace.s1,
                            runSpacing: VeayosSpace.s1,
                            children: [
                              VeayosButton(
                                label: 'Check In',
                                size: VeayosButtonSize.sm,
                                onPressed: isOffline
                                    ? null
                                    : () => onCheckIn(a),
                              ),
                              VeayosButton(
                                label: 'Reschedule',
                                size: VeayosButtonSize.sm,
                                variant: VeayosButtonVariant.secondary,
                                onPressed: isOffline
                                    ? null
                                    : () => showDialog<void>(
                                        context: context,
                                        builder: (_) => _RescheduleDialog(
                                          appt: a,
                                          onSave: onReschedule,
                                        ),
                                      ),
                              ),
                              VeayosButton(
                                label: 'Cancel',
                                size: VeayosButtonSize.sm,
                                variant: VeayosButtonVariant.ghost,
                                onPressed: isOffline
                                    ? null
                                    : () => showDialog<void>(
                                        context: context,
                                        builder: (_) => _CancelDialog(
                                          appt: a,
                                          onCancel: onCancel,
                                        ),
                                      ),
                              ),
                            ],
                          )
                        : null;
                    if (constraints.maxWidth < 600) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          info,
                          if (actions != null) ...[
                            const SizedBox(height: VeayosSpace.s2),
                            actions,
                          ],
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: info),
                        if (actions != null) ...[
                          const SizedBox(width: VeayosSpace.s2),
                          actions,
                        ],
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RescheduleDialog extends StatefulWidget {
  const _RescheduleDialog({required this.appt, required this.onSave});

  final AppointmentModel appt;
  final Future<void> Function(
    AppointmentModel appt,
    String nextScheduledAt,
    String reason,
  )
  onSave;

  @override
  State<_RescheduleDialog> createState() => _RescheduleDialogState();
}

class _RescheduleDialogState extends State<_RescheduleDialog> {
  late final TextEditingController _slotCtrl;
  late final TextEditingController _reasonCtrl;

  @override
  void initState() {
    super.initState();
    _slotCtrl = TextEditingController(text: widget.appt.scheduledAt);
    _reasonCtrl = TextEditingController(text: widget.appt.reason ?? '');
  }

  @override
  void dispose() {
    _slotCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reschedule Appointment'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            VeayosDateField(
              label: 'New Slot (ISO)',
              hint: 'YYYY-MM-DDTHH:MM:00Z',
              includeTime: true,
              controller: _slotCtrl,
            ),
            const SizedBox(height: VeayosSpace.s3),
            VeayosField(
              label: 'Reason (Optional)',
              hint: 'Doctor / Patient requested',
              controller: _reasonCtrl,
            ),
          ],
        ),
      ),
      actions: [
        VeayosButton(
          label: 'Back',
          variant: VeayosButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        VeayosButton(
          label: 'Save Slot',
          onPressed: () async {
            final next = _slotCtrl.text.trim();
            final reason = _reasonCtrl.text.trim();
            Navigator.of(context).pop();
            if (next.isNotEmpty) {
              await widget.onSave(widget.appt, next, reason);
            }
          },
        ),
      ],
    );
  }
}

class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.appt, required this.onCancel});

  final AppointmentModel appt;
  final Future<void> Function(AppointmentModel appt, String reason) onCancel;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Cancel Appointment'),
      content: SizedBox(
        width: 360,
        child: VeayosField(
          label: 'Cancellation Reason',
          hint: 'Patient unavailable / rescheduling later',
          controller: _reasonCtrl,
        ),
      ),
      actions: [
        VeayosButton(
          label: 'Keep Appointment',
          variant: VeayosButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        VeayosButton(
          label: 'Confirm Cancel',
          variant: VeayosButtonVariant.critical,
          onPressed: () async {
            final r = _reasonCtrl.text.trim();
            Navigator.of(context).pop();
            await widget.onCancel(widget.appt, r);
          },
        ),
      ],
    );
  }
}
