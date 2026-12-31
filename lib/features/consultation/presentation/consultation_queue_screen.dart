// File: lib/features/consultation/presentation/consultation_queue_screen.dart
// Purpose: Doctor `Start or Resume Consultation` workspace (/consultation) matching uploaded Derma reference.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../patients/data/patient_repository.dart';
import '../../queue/data/queue_repository.dart';

/// Displays Today's Active Queue & recent patients to start or resume a consultation (`/consultation`).
class StartOrResumeConsultationScreen extends ConsumerWidget {
  /// Creates a [StartOrResumeConsultationScreen].
  const StartOrResumeConsultationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.veayosColors;
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Doctor access only',
          message: 'Only Doctors can open consultations.',
        ),
      );
    }

    final conn = ref.watch(connectivityProvider);
    final queueAsync = ref.watch(queueListProvider);
    final patients = ref.watch(patientListProvider).valueOrNull ?? const [];
    final patientById = {for (final p in patients) p.id: p};

    final activeQueue = (queueAsync.valueOrNull ?? [])
        .where((q) => q.status == 'Waiting' || q.status == 'InConsult')
        .toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: VeayosSectionCard(
        title: 'Start or Resume Consultation',
        trailing: Wrap(
          spacing: VeayosSpace.s2,
          children: [
            VeayosButton(
              label: 'Go to Queue',
              icon: Icons.format_list_numbered,
              variant: VeayosButtonVariant.secondary,
              size: VeayosButtonSize.sm,
              onPressed: () => context.go('/queue'),
            ),
            VeayosButton(
              label: 'Refresh',
              variant: VeayosButtonVariant.ghost,
              size: VeayosButtonSize.sm,
              onPressed: () => ref.invalidate(queueListProvider),
            ),
          ],
        ),
        child: VeayosStateView(
          isLoading: queueAsync.isLoading && activeQueue.isEmpty,
          isEmpty: activeQueue.isEmpty,
          connectionState: conn,
          errorMessage: queueAsync.hasError
              ? queueAsync.error.toString()
              : null,
          emptyTitle: "No active consultations in today's queue",
          emptyMessage:
              'Add or check in a patient from Queue or Patients to start consulting.',
          onRetry: () => ref.invalidate(queueListProvider),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "Select a patient from Today's Active Queue to start or resume a consultation.",
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: VeayosSpace.s3),
              for (final q in activeQueue) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: VeayosSpace.s2),
                  padding: const EdgeInsets.all(VeayosSpace.s3),
                  decoration: BoxDecoration(
                    color: c.surfaceSunken,
                    borderRadius: BorderRadius.circular(VeayosRadius.md),
                    border: Border.all(color: c.borderDefault),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: q.status == 'InConsult'
                              ? c.actionPrimary
                              : c.surfaceBrandSubtle,
                          borderRadius: BorderRadius.circular(21),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          q.tokenNumber.replaceFirst('T-', ''),
                          style: VeayosTypography.dataSmall.copyWith(
                            color: q.status == 'InConsult'
                                ? c.textInverse
                                : c.textBrand,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: VeayosSpace.s3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${patientById[q.patientId]?.name ?? q.patientId} (${patientById[q.patientId]?.uhid ?? q.tokenNumber})',
                              style: VeayosTypography.bodyDefaultStrong
                                  .copyWith(color: c.textPrimary),
                            ),
                            Text(
                              '${q.tokenNumber} · ${q.queueDate} · ${q.status == 'InConsult' ? 'InConsultation' : q.status}',
                              style: VeayosTypography.caption.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      VeayosButton(
                        label: 'Open',
                        size: VeayosButtonSize.sm,
                        onPressed: () => context.go('/consult/${q.patientId}'),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
