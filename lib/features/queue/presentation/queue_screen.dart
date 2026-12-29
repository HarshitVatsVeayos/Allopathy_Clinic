// File: lib/features/queue/presentation/queue_screen.dart
// Purpose: S3 Reception, Appointments, and Live OPD Queue Board screen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../patients/data/patient_repository.dart';
import '../data/queue_repository.dart';

/// Live OPD queue and token booking screen (`S3`).
class QueueScreen extends ConsumerStatefulWidget {
  /// Creates a [QueueScreen].
  const QueueScreen({super.key});

  @override
  ConsumerState<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends ConsumerState<QueueScreen> {
  String _selectedPatientId = '';
  String _statusFilter = 'All';
  String? _errorText;

  Future<void> _issueToken() async {
    if (_selectedPatientId.isEmpty) {
      setState(() => _errorText = 'Select a patient first.');
      return;
    }
    setState(() => _errorText = null);
    try {
      await ref
          .read(queueRepositoryProvider)
          .createToken(
            patientId: _selectedPatientId,
            doctorId: 'clinic-doctor',
          );
      ref.invalidate(queueListProvider);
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

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectivityProvider);
    final role =
        ref.watch(authControllerProvider).valueOrNull?.role ??
        ClinicRole.receptionist;
    final patients = ref.watch(patientListProvider).valueOrNull ?? [];
    final queueAsync = ref.watch(queueListProvider);

    final patientMap = {for (final p in patients) p.id: p};
    final items = (queueAsync.valueOrNull ?? []).where((q) {
      if (_statusFilter == 'All') return true;
      return q.status == _statusFilter;
    }).toList();

    if (role == ClinicRole.admin || role == ClinicRole.pharmacist) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.info,
          title: 'Queue access restricted',
          message:
              'Receptionist, Nurse, and Doctor roles manage the live OPD queue.',
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_errorText != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Queue action failed',
              message: _errorText!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (role == ClinicRole.receptionist || role == ClinicRole.doctor) ...[
            VeayosSectionCard(
              title: 'Issue Walk-in Token (IST Date)',
              child: Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s3,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<String>(
                    value: _selectedPatientId.isEmpty
                        ? null
                        : _selectedPatientId,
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
                    label: 'Issue Token',
                    onPressed: conn == VeayosConnectionState.offline
                        ? null
                        : _issueToken,
                  ),
                ],
              ),
            ),
            const SizedBox(height: VeayosSpace.s4),
          ],
          VeayosSectionCard(
            title: 'Live OPD Queue',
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
            child: VeayosStateView(
              isLoading: queueAsync.isLoading,
              isEmpty: items.isEmpty,
              connectionState: conn,
              errorMessage: queueAsync.hasError
                  ? queueAsync.error.toString()
                  : null,
              emptyTitle: 'Queue is empty',
              emptyMessage:
                  'Issue a token to add a patient to today’s IST queue.',
              onRetry: () => ref.invalidate(queueListProvider),
              child: Column(
                children: [
                  for (final q in items) ...[
                    Row(
                      children: [
                        Expanded(
                          child: VeayosTokenCard(
                            tokenNumber: q.tokenNumber,
                            patientName:
                                patientMap[q.patientId]?.name ?? q.patientId,
                            uhid: patientMap[q.patientId]?.uhid ?? '—',
                            status: q.tokenStatus,
                            subtitle: q.queueDate,
                          ),
                        ),
                        const SizedBox(width: VeayosSpace.s2),
                        if (q.status == 'Waiting')
                          VeayosButton(
                            label: 'In Consult',
                            size: VeayosButtonSize.sm,
                            variant: VeayosButtonVariant.secondary,
                            onPressed: () => _updateStatus(q.id, 'InConsult'),
                          ),
                        if (q.status == 'InConsult')
                          VeayosButton(
                            label: 'Done',
                            size: VeayosButtonSize.sm,
                            variant: VeayosButtonVariant.secondary,
                            onPressed: () => _updateStatus(q.id, 'Done'),
                          ),
                      ],
                    ),
                    const SizedBox(height: VeayosSpace.s2),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
