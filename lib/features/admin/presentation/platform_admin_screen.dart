// File: lib/features/admin/presentation/platform_admin_screen.dart
// Purpose: Dedicated VEAYOS PlatformAdmin workspace host (Onboard doctor, Presets, Access — zero patient data).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../data/admin_repository.dart';
import '../data/onboarding_repository.dart';
import '../domain/admin_models.dart';
import '../domain/onboarding_models.dart';
import 'platform_access_panel.dart';
import 'platform_onboard_panel.dart';
import 'platform_presets_panel.dart';

/// PlatformAdmin sections mirrored in the left sidebar.
enum PlatformAdminSection { onboard, presets, access }

/// Dedicated VEAYOS `PlatformAdmin` workspace (Onboard, Presets CSV, Access & Masked Audit).
class PlatformAdminScreen extends ConsumerStatefulWidget {
  /// Creates a [PlatformAdminScreen].
  const PlatformAdminScreen({
    super.key,
    this.section = PlatformAdminSection.onboard,
  });

  final PlatformAdminSection section;

  @override
  ConsumerState<PlatformAdminScreen> createState() =>
      _PlatformAdminScreenState();
}

class _PlatformAdminScreenState extends ConsumerState<PlatformAdminScreen> {
  bool _loading = true;
  String? _loadError;
  List<ProvisionedWorkspaceModel> _workspaces = const [];
  String _suggestedId = 'D-0001';
  List<AuditLogModel> _audits = const [];
  BackupStatusModel _backupStatus = const BackupStatusModel();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final onbRepo = ref.read(onboardingRepositoryProvider);
      final admRepo = ref.read(adminRepositoryProvider);
      final results = await Future.wait([
        onbRepo.listProvisionedWorkspaces(),
        onbRepo.suggestClinicId(),
        admRepo.listAuditLogs(),
        admRepo.getBackupStatus(),
      ]);
      if (!mounted) return;
      setState(() {
        _workspaces = results[0] as List<ProvisionedWorkspaceModel>;
        _suggestedId = results[1] as String;
        _audits = results[2] as List<AuditLogModel>;
        _backupStatus = results[3] as BackupStatusModel;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _navigateSection(PlatformAdminSection next) {
    final route = switch (next) {
      PlatformAdminSection.onboard => '/admin/onboard',
      PlatformAdminSection.presets => '/admin/presets',
      PlatformAdminSection.access => '/admin/access',
    };
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.platformAdmin) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'VEAYOS PlatformAdmin only',
          message: 'Clinic staff accounts cannot access VEAYOS onboarding.',
        ),
      );
    }

    final conn = ref.watch(connectivityProvider);
    final isOffline = conn == VeayosConnectionState.offline;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: VeayosStateView(
        isLoading: _loading,
        isEmpty: false,
        connectionState: conn,
        errorMessage: _loadError,
        emptyTitle: 'No workspaces loaded',
        emptyMessage: 'Retry to load VEAYOS platform admin.',
        onRetry: _load,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: VeayosSpace.s2,
              runSpacing: VeayosSpace.s2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  label: const Text('Onboard doctor'),
                  selected: widget.section == PlatformAdminSection.onboard,
                  onSelected: (_) =>
                      _navigateSection(PlatformAdminSection.onboard),
                ),
                ChoiceChip(
                  label: const Text('Presets'),
                  selected: widget.section == PlatformAdminSection.presets,
                  onSelected: (_) =>
                      _navigateSection(PlatformAdminSection.presets),
                ),
                ChoiceChip(
                  label: const Text('Access'),
                  selected: widget.section == PlatformAdminSection.access,
                  onSelected: (_) =>
                      _navigateSection(PlatformAdminSection.access),
                ),
                const SizedBox(width: VeayosSpace.s3),
                const VeayosChip(
                  label: 'Zero Patient Data',
                  tone: VeayosChipTone.success,
                ),
              ],
            ),
            const SizedBox(height: VeayosSpace.s4),
            switch (widget.section) {
              PlatformAdminSection.onboard => PlatformOnboardPanel(
                workspaces: _workspaces,
                initialSuggestedClinicId: _suggestedId,
                isOffline: isOffline,
                onChanged: _load,
              ),
              PlatformAdminSection.presets => PlatformPresetsPanel(
                workspaces: _workspaces,
                isOffline: isOffline,
                onPublished: _load,
              ),
              PlatformAdminSection.access => PlatformAccessPanel(
                workspaces: _workspaces,
                audits: _audits,
                backupStatus: _backupStatus,
                isOffline: isOffline,
                onChanged: _load,
              ),
            },
          ],
        ),
      ),
    );
  }
}
