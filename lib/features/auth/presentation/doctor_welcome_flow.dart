// File: lib/features/auth/presentation/doctor_welcome_flow.dart
// Purpose: Doctor first-login "Welcome to the VEAYOS Group" screen + 6-dashboard layout picker (shown once).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../admin/data/onboarding_repository.dart';
import '../../admin/domain/onboarding_models.dart';
import 'auth_controller_actions.dart';

/// Once-only first-login flow for newly onboarded Allopathy Doctors.
class DoctorWelcomeScreen extends ConsumerStatefulWidget {
  /// Creates a [DoctorWelcomeScreen].
  const DoctorWelcomeScreen({super.key});

  @override
  ConsumerState<DoctorWelcomeScreen> createState() =>
      _DoctorWelcomeScreenState();
}

class _DoctorWelcomeScreenState extends ConsumerState<DoctorWelcomeScreen> {
  int _step = 0;
  String _selectedLayout = 'practice_overview';
  bool _saving = false;
  String? _error;

  Future<void> _completeSetup() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(onboardingRepositoryProvider)
          .completeDoctorWelcomeFlow(_selectedLayout);
      ref.invalidate(doctorOnboardingStateProvider);
      await ref.read(doctorOnboardingStateProvider.future);
      if (!mounted) return;
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go('/dashboard');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectivityProvider);
    final isOffline = conn == VeayosConnectionState.offline;
    final stateAsync = ref.watch(doctorOnboardingStateProvider);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(VeayosSpace.s6),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: VeayosStateView(
                isLoading: stateAsync.isLoading,
                isEmpty:
                    stateAsync.valueOrNull == null && !stateAsync.isLoading,
                connectionState: conn,
                errorMessage: stateAsync.hasError
                    ? stateAsync.error.toString()
                    : null,
                emptyTitle: 'Doctor profile unavailable',
                emptyMessage: 'Retry to load your clinic workspace details.',
                onRetry: () => ref.invalidate(doctorOnboardingStateProvider),
                child: Builder(
                  builder: (context) {
                    final st = stateAsync.valueOrNull;
                    if (st == null) return const SizedBox.shrink();
                    if (_step == 0) {
                      return _WelcomeStepCard(
                        state: st,
                        isOffline: isOffline,
                        onContinue: () => setState(() {
                          _selectedLayout = st.dashboardLayout;
                          _step = 1;
                        }),
                        onSignOut: () => signOutFromWelcome(ref),
                      );
                    }
                    return _LayoutPickerStep(
                      clinicName: st.clinicName,
                      selectedLayout: _selectedLayout,
                      saving: _saving,
                      isOffline: isOffline,
                      error: _error,
                      onSelect: (id) => setState(() => _selectedLayout = id),
                      onBack: () => setState(() => _step = 0),
                      onFinish: _completeSetup,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomeStepCard extends StatelessWidget {
  const _WelcomeStepCard({
    required this.state,
    required this.isOffline,
    required this.onContinue,
    required this.onSignOut,
  });

  final DoctorOnboardingStateModel state;
  final bool isOffline;
  final VoidCallback onContinue;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final modeText = state.queueOwnershipMode == 'DoctorLed'
        ? 'Doctor-led (solo/direct queue)'
        : 'Reception-led (front-desk check-in & vitals)';

    return VeayosSectionCard(
      title: 'VEAYOS ClinicalOS · First-Time Setup',
      trailing: VeayosChip(
        label: 'Module: ${state.module}',
        tone: VeayosChipTone.brand,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(VeayosSpace.s5),
            decoration: BoxDecoration(
              color: c.surfaceBrandSubtle,
              borderRadius: BorderRadius.circular(VeayosRadius.lg),
              border: Border.all(color: c.borderDefault),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Welcome to the VEAYOS Group',
                  style: VeayosTypography.headingH2.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: VeayosSpace.s2),
                Text(
                  '${state.doctorName} · ${state.clinicName} (${state.clinicId})',
                  style: VeayosTypography.bodyDefault.copyWith(
                    color: c.textAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: VeayosSpace.s3),
                Text(
                  'Your dedicated Allopathy clinic workspace is provisioned and isolated cleanly to ${state.clinicId}. Queue mode is configured as $modeText (switchable anytime in Queue).',
                  style: VeayosTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: VeayosSpace.s4),
          Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s3,
            children: const [
              VeayosChip(
                label: 'OPD Queue & Tokens',
                tone: VeayosChipTone.success,
              ),
              VeayosChip(
                label: 'Structured / Free-text Consult',
                tone: VeayosChipTone.brand,
              ),
              VeayosChip(
                label: 'A4/A5 Print & Multilingual Instructions',
                tone: VeayosChipTone.neutral,
              ),
              VeayosChip(
                label: 'Labs, Pharmacy & GST Billing',
                tone: VeayosChipTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s5),
          Row(
            children: [
              VeayosButton(
                label: 'Choose Workspace Layout',
                size: VeayosButtonSize.lg,
                onPressed: isOffline ? null : onContinue,
              ),
              const SizedBox(width: VeayosSpace.s3),
              VeayosButton(
                label: 'Sign out',
                variant: VeayosButtonVariant.ghost,
                onPressed: onSignOut,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LayoutPickerStep extends StatelessWidget {
  const _LayoutPickerStep({
    required this.clinicName,
    required this.selectedLayout,
    required this.saving,
    required this.isOffline,
    this.error,
    required this.onSelect,
    required this.onBack,
    required this.onFinish,
  });

  final String clinicName;
  final String selectedLayout;
  final bool saving;
  final bool isOffline;
  final String? error;
  final ValueChanged<String> onSelect;
  final VoidCallback onBack;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;

    return VeayosSectionCard(
      title: 'Select Home Workspace Layout · $clinicName',
      trailing: const VeayosChip(
        label: 'Step 2 of 2',
        tone: VeayosChipTone.brand,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Pick one of the six clinical dashboard layouts. This onboarding screen appears only on your first sign-in.',
            style: VeayosTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: VeayosSpace.s4),
          if (error != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Could not save layout',
              message: error!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 300,
              mainAxisSpacing: VeayosSpace.s3,
              crossAxisSpacing: VeayosSpace.s3,
              childAspectRatio: 1.45,
            ),
            itemCount: kDashboardLayoutOptions.length,
            itemBuilder: (context, idx) {
              final opt = kDashboardLayoutOptions[idx];
              final selected = opt.id == selectedLayout;
              return InkWell(
                borderRadius: BorderRadius.circular(VeayosRadius.lg),
                onTap: () => onSelect(opt.id),
                child: Container(
                  padding: const EdgeInsets.all(VeayosSpace.s3),
                  decoration: BoxDecoration(
                    color: selected ? c.surfaceBrandSubtle : c.surfaceDefault,
                    borderRadius: BorderRadius.circular(VeayosRadius.lg),
                    border: Border.all(
                      color: selected ? c.borderFocus : c.borderDefault,
                      width: selected
                          ? VeayosStroke.focus
                          : VeayosStroke.hairline,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            selected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            size: 18,
                            color: selected ? c.textAccent : c.textTertiary,
                          ),
                          const SizedBox(width: VeayosSpace.s2),
                          Expanded(
                            child: Text(
                              opt.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: VeayosTypography.bodySmall.copyWith(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: VeayosSpace.s2),
                      Expanded(
                        child: Text(
                          opt.subtitle,
                          style: VeayosTypography.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      VeayosChip(
                        label: opt.highlight,
                        tone: selected
                            ? VeayosChipTone.accent
                            : VeayosChipTone.neutral,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: VeayosSpace.s5),
          Row(
            children: [
              VeayosButton(
                label: 'Back',
                variant: VeayosButtonVariant.secondary,
                onPressed: saving ? null : onBack,
              ),
              const Spacer(),
              VeayosButton(
                label: saving ? 'Finishing Setup...' : 'Enter Clinic Workspace',
                size: VeayosButtonSize.lg,
                onPressed: (saving || isOffline) ? null : onFinish,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
