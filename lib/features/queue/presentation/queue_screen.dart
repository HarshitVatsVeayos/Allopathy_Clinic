// File: lib/features/queue/presentation/queue_screen.dart
// Purpose: S3 Reception: appointment booking, walk-ins, check-in, live queue, and follow-ups.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../admin/data/admin_repository.dart';
import '../../admin/data/onboarding_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../patients/data/patient_repository.dart';
import '../data/queue_repository.dart';
import 'queue_appointments_panel.dart';

/// Reception, appointment booking, check-in, live queue, and follow-ups screen (`S3`).
class QueueScreen extends ConsumerStatefulWidget {
  /// Creates a [QueueScreen].
  const QueueScreen({super.key});

  @override
  ConsumerState<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends ConsumerState<QueueScreen> {
  String _selectedPatientId = '';
  String _statusFilter = 'All';
  String _apptDate = '2026-12-30T10:00:00Z';
  String _apptReason = '';
  bool _isFollowUp = false;
  String? _errorText;

  Future<void> _issueToken([
    String? patientIdOverride,
    String? appointmentId,
  ]) async {
    final pid = patientIdOverride ?? _selectedPatientId;
    if (pid.isEmpty) {
      setState(() => _errorText = 'Select a patient first.');
      return;
    }
    setState(() => _errorText = null);
    try {
      await ref
          .read(queueRepositoryProvider)
          .createToken(
            patientId: pid,
            doctorId: 'clinic-doctor',
            appointmentId: appointmentId,
          );
      ref.invalidate(queueListProvider);
      if (appointmentId != null) ref.invalidate(appointmentListProvider);
    } catch (e) {
      if (mounted) setState(() => _errorText = e.toString());
    }
  }

  Future<void> _rescheduleAppt(
    String appointmentId,
    String nextSlot,
    String reason,
  ) async {
    setState(() => _errorText = null);
    try {
      await ref
          .read(queueRepositoryProvider)
          .rescheduleAppointment(
            appointmentId: appointmentId,
            scheduledAt: nextSlot,
            reason: reason,
          );
      ref.invalidate(appointmentListProvider);
    } catch (e) {
      if (mounted) setState(() => _errorText = e.toString());
    }
  }

  Future<void> _cancelAppt(String appointmentId, String reason) async {
    setState(() => _errorText = null);
    try {
      await ref
          .read(queueRepositoryProvider)
          .cancelAppointment(appointmentId: appointmentId, reason: reason);
      ref.invalidate(appointmentListProvider);
    } catch (e) {
      if (mounted) setState(() => _errorText = e.toString());
    }
  }

  Future<void> _bookAppointment() async {
    if (_selectedPatientId.isEmpty) {
      setState(() => _errorText = 'Select a patient first.');
      return;
    }
    setState(() => _errorText = null);
    try {
      final reason = _isFollowUp
          ? 'Follow-up: ${_apptReason.trim()}'
          : _apptReason.trim();
      await ref
          .read(queueRepositoryProvider)
          .createAppointment(
            patientId: _selectedPatientId,
            doctorId: 'clinic-doctor',
            scheduledAt: _apptDate.trim(),
            reason: reason,
          );
      _apptReason = '';
      ref.invalidate(appointmentListProvider);
    } catch (e) {
      if (mounted) setState(() => _errorText = e.toString());
    }
  }

  Future<void> _updateStatus(String queueId, String nextStatus) async {
    setState(() => _errorText = null);
    try {
      await ref
          .read(queueRepositoryProvider)
          .updateStatus(queueEntryId: queueId, status: nextStatus);
      ref.invalidate(queueListProvider);
    } catch (e) {
      if (mounted) setState(() => _errorText = e.toString());
    }
  }

  Future<void> _switchMode(String nextMode) async {
    setState(() => _errorText = null);
    try {
      await ref.read(onboardingRepositoryProvider).setClinicQueueMode(nextMode);
      ref.invalidate(doctorOnboardingStateProvider);
      ref.invalidate(clinicSettingsProvider);
    } catch (e) {
      if (mounted) setState(() => _errorText = e.toString());
    }
  }

  Future<void> _startConsultation(String queueId, String patientId) async {
    await _updateStatus(queueId, 'InConsult');
    if (mounted && _errorText == null) {
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go('/consult/$patientId');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final conn = ref.watch(connectivityProvider);
    final role =
        ref.watch(authControllerProvider).valueOrNull?.role ??
        ClinicRole.receptionist;
    final patients = ref.watch(patientListProvider).valueOrNull ?? [];
    final queueAsync = ref.watch(queueListProvider);
    final apptsAsync = ref.watch(appointmentListProvider);
    final onboardingState = role == ClinicRole.doctor
        ? ref.watch(doctorOnboardingStateProvider).valueOrNull
        : null;
    final clinicSettings = ref.watch(clinicSettingsProvider).valueOrNull;
    final activeMode =
        onboardingState?.queueOwnershipMode ??
        clinicSettings?.queueOwnershipMode ??
        'ReceptionLed';
    final isDoctorLed = activeMode == 'DoctorLed';
    final canToggleMode =
        role == ClinicRole.doctor || role == ClinicRole.platformAdmin;
    final istNow = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    final todayIst =
        '${istNow.year.toString().padLeft(4, '0')}-${istNow.month.toString().padLeft(2, '0')}-${istNow.day.toString().padLeft(2, '0')}';

    final patientMap = {for (final p in patients) p.id: p};
    final items = (queueAsync.valueOrNull ?? []).where((q) {
      if (_statusFilter == 'All') return true;
      return q.status == _statusFilter;
    }).toList();

    if (role == ClinicRole.platformAdmin || role == ClinicRole.pharmacist) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.info,
          title: 'Queue access restricted',
          message:
              'Receptionist and Doctor roles manage appointments and queue.',
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_errorText != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Queue action failed',
              message: _errorText!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          // Header matching queue-01, queue-02, queue-03
          Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s3,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Today's visit queue",
                    style: VeayosTypography.headingH2.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: VeayosSpace.s2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '$todayIst (IST) · ${isDoctorLed ? 'Doctor-led' : 'Reception-led'} ownership',
                        style: VeayosTypography.caption.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                      if (onboardingState != null)
                        VeayosChip(
                          label: 'Layout: ${onboardingState.dashboardLayout}',
                          tone: VeayosChipTone.neutral,
                        ),
                    ],
                  ),
                ],
              ),
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Tooltip(
                    message: canToggleMode
                        ? "Switch queue ownership mode (preserves today's queue)"
                        : 'Only Doctor or PlatformAdmin can change queue mode',
                    child: Wrap(
                      spacing: VeayosSpace.s1,
                      children: [
                        VeayosButton(
                          label: !isDoctorLed
                              ? '✓ Reception-led'
                              : 'Reception-led',
                          size: VeayosButtonSize.sm,
                          variant: !isDoctorLed
                              ? VeayosButtonVariant.primary
                              : VeayosButtonVariant.secondary,
                          onPressed:
                              (canToggleMode &&
                                  conn != VeayosConnectionState.offline)
                              ? () => _switchMode('ReceptionLed')
                              : null,
                        ),
                        VeayosButton(
                          label: isDoctorLed ? '✓ Doctor-led' : 'Doctor-led',
                          size: VeayosButtonSize.sm,
                          variant: isDoctorLed
                              ? VeayosButtonVariant.primary
                              : VeayosButtonVariant.secondary,
                          onPressed:
                              (canToggleMode &&
                                  conn != VeayosConnectionState.offline)
                              ? () => _switchMode('DoctorLed')
                              : null,
                        ),
                      ],
                    ),
                  ),
                  VeayosButton(
                    label: '+ Add patient',
                    size: VeayosButtonSize.sm,
                    onPressed: () {
                      final router = GoRouter.maybeOf(context);
                      if (router != null) router.go('/patients');
                    },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s4),
          // Status filter + Live queue list (matches queue-01/02/03 empty & card states)
          VeayosSectionCard(
            title: 'Live OPD Queue (${items.length})',
            trailing: Wrap(
              spacing: VeayosSpace.s2,
              children: [
                for (final s in [
                  'All',
                  'Waiting',
                  'InConsult',
                  'Done',
                  'NoShow',
                ])
                  ChoiceChip(
                    label: Text(s),
                    selected: _statusFilter == s,
                    onSelected: (_) => setState(() => _statusFilter = s),
                  ),
              ],
            ),
            child: queueAsync.hasError || queueAsync.isLoading
                ? VeayosStateView(
                    isLoading: queueAsync.isLoading,
                    isEmpty: false,
                    connectionState: conn,
                    errorMessage: queueAsync.hasError
                        ? queueAsync.error.toString()
                        : null,
                    emptyTitle: 'Queue unavailable',
                    emptyMessage: "Retry to load today's IST queue.",
                    onRetry: () => ref.invalidate(queueListProvider),
                    child: const SizedBox.shrink(),
                  )
                : items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: VeayosSpace.s6,
                        horizontal: VeayosSpace.s4,
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.inbox_outlined,
                            size: 32,
                            color: c.textTertiary,
                          ),
                          const SizedBox(height: VeayosSpace.s2),
                          Text(
                            "No patients in today's IST queue yet.",
                            style: VeayosTypography.bodyDefault.copyWith(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: VeayosSpace.s3),
                          VeayosButton(
                            label: 'Register a patient',
                            onPressed: () {
                              final router = GoRouter.maybeOf(context);
                              if (router != null) router.go('/patients');
                            },
                          ),
                        ],
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (final q in items) ...[
                        Row(
                          children: [
                            Expanded(
                              child: VeayosTokenCard(
                                tokenNumber: q.tokenNumber,
                                patientName:
                                    patientMap[q.patientId]?.name ??
                                    q.patientId,
                                uhid: patientMap[q.patientId]?.uhid ?? '—',
                                status: q.tokenStatus,
                                subtitle: 'IST ${q.queueDate}',
                              ),
                            ),
                            const SizedBox(width: VeayosSpace.s2),
                            if (q.status == 'Waiting') ...[
                              if (role == ClinicRole.doctor)
                                VeayosButton(
                                  label: 'Start consultation',
                                  size: VeayosButtonSize.sm,
                                  onPressed: () =>
                                      _startConsultation(q.id, q.patientId),
                                )
                              else
                                VeayosButton(
                                  label: 'In Consult',
                                  size: VeayosButtonSize.sm,
                                  variant: VeayosButtonVariant.secondary,
                                  onPressed: () =>
                                      _updateStatus(q.id, 'InConsult'),
                                ),
                              const SizedBox(width: VeayosSpace.s1),
                              VeayosButton(
                                label: 'No-Show',
                                size: VeayosButtonSize.sm,
                                variant: VeayosButtonVariant.ghost,
                                onPressed: () => _updateStatus(q.id, 'NoShow'),
                              ),
                            ],
                            if (q.status == 'InConsult') ...[
                              if (role == ClinicRole.doctor) ...[
                                VeayosButton(
                                  label: 'Open Consult',
                                  size: VeayosButtonSize.sm,
                                  onPressed: () {
                                    final router = GoRouter.maybeOf(context);
                                    if (router != null) {
                                      router.go('/consult/${q.patientId}');
                                    }
                                  },
                                ),
                                const SizedBox(width: VeayosSpace.s1),
                              ],
                              VeayosButton(
                                label: 'Done',
                                size: VeayosButtonSize.sm,
                                variant: VeayosButtonVariant.secondary,
                                onPressed: () => _updateStatus(q.id, 'Done'),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: VeayosSpace.s2),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: VeayosSpace.s4),
          VeayosSectionCard(
            title: 'Walk-in Token & Appointment Booking (Resets 00:00 IST)',
            child: Wrap(
              spacing: VeayosSpace.s3,
              runSpacing: VeayosSpace.s3,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                DropdownButton<String>(
                  value: _selectedPatientId.isEmpty ? null : _selectedPatientId,
                  hint: const Text('Select patient'),
                  items: [
                    for (final p in patients)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text('${p.uhid} · ${p.name}'),
                      ),
                  ],
                  onChanged: (v) =>
                      setState(() => _selectedPatientId = v ?? ''),
                ),
                VeayosButton(
                  label: 'Walk-in Token',
                  onPressed: conn == VeayosConnectionState.offline
                      ? null
                      : () => _issueToken(),
                ),
                SizedBox(
                  width: 190,
                  child: VeayosField(
                    label: 'Slot (ISO)',
                    value: _apptDate,
                    isNumeric: true,
                    onChanged: (v) => _apptDate = v,
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: VeayosField(
                    label: 'Reason',
                    hint: 'Fever / Review',
                    onChanged: (v) => _apptReason = v,
                  ),
                ),
                FilterChip(
                  label: const Text('Follow-up'),
                  selected: _isFollowUp,
                  onSelected: (v) => setState(() => _isFollowUp = v),
                ),
                VeayosButton(
                  label: 'Book Appointment',
                  variant: VeayosButtonVariant.secondary,
                  onPressed: conn == VeayosConnectionState.offline
                      ? null
                      : _bookAppointment,
                ),
              ],
            ),
          ),
          const SizedBox(height: VeayosSpace.s4),
          QueueAppointmentsPanel(
            appointments: apptsAsync.valueOrNull ?? [],
            isLoading: apptsAsync.isLoading,
            errorMessage: apptsAsync.hasError
                ? apptsAsync.error.toString()
                : null,
            connectionState: conn,
            patientMap: patientMap,
            onRetry: () => ref.invalidate(appointmentListProvider),
            onCheckIn: (a) => _issueToken(a.patientId, a.id),
            onReschedule: (a, slot, r) => _rescheduleAppt(a.id, slot, r),
            onCancel: (a, r) => _cancelAppt(a.id, r),
          ),
        ],
      ),
    );
  }
}
