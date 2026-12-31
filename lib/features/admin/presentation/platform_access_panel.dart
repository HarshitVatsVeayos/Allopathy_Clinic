// File: lib/features/admin/presentation/platform_access_panel.dart
// Purpose: VEAYOS PlatformAdmin Access, Suspend/Reactivate, Login Email Recovery, PITR, and Masked Audit Log.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../data/onboarding_repository.dart';
import '../domain/admin_models.dart';
import '../domain/onboarding_models.dart';
import 'admin_audit_panel.dart';

/// Access control & emergency recovery matching `design/derma/admin-03-access-suspend`.
class PlatformAccessPanel extends ConsumerStatefulWidget {
  /// Creates a [PlatformAccessPanel].
  const PlatformAccessPanel({
    super.key,
    required this.workspaces,
    required this.audits,
    required this.backupStatus,
    required this.isOffline,
    required this.onChanged,
  });

  final List<ProvisionedWorkspaceModel> workspaces;
  final List<AuditLogModel> audits;
  final BackupStatusModel backupStatus;
  final bool isOffline;
  final Future<void> Function() onChanged;

  @override
  ConsumerState<PlatformAccessPanel> createState() =>
      _PlatformAccessPanelState();
}

class _PlatformAccessPanelState extends ConsumerState<PlatformAccessPanel> {
  String _selectedClinicId = '';
  String _billingStatus = 'Paid';
  final _reasonCtrl = TextEditingController();
  final _newEmailCtrl = TextEditingController();
  final _emailReasonCtrl = TextEditingController();
  bool _saving = false;
  String? _statusMessage;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _syncSelection();
  }

  @override
  void didUpdateWidget(covariant PlatformAccessPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedClinicId.isEmpty && widget.workspaces.isNotEmpty) {
      _syncSelection();
    }
  }

  void _syncSelection() {
    if (widget.workspaces.isEmpty) return;
    final ws = widget.workspaces.firstWhere(
      (w) => w.clinicId == _selectedClinicId,
      orElse: () => widget.workspaces.first,
    );
    _selectedClinicId = ws.clinicId;
    _billingStatus = ws.billingStatus;
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    _newEmailCtrl.dispose();
    _emailReasonCtrl.dispose();
    super.dispose();
  }

  ProvisionedWorkspaceModel? get _selectedWorkspace {
    for (final w in widget.workspaces) {
      if (w.clinicId == _selectedClinicId) return w;
    }
    return null;
  }

  Future<void> _runAccessAction({
    required String action,
    required String billingStatus,
  }) async {
    if (_saving || _selectedClinicId.isEmpty) return;
    setState(() {
      _saving = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await ref
          .read(onboardingRepositoryProvider)
          .setClinicAccessStatus(
            clinicId: _selectedClinicId,
            action: action,
            billingStatus: billingStatus,
            reason: _reasonCtrl.text.trim(),
          );
      await widget.onChanged();
      if (!mounted) return;
      setState(() {
        _statusMessage = switch (action) {
          'suspend' =>
            'Suspended $_selectedClinicId, disabled Cognito sign-in, and revoked active sessions.',
          'reactivate' =>
            'Reactivated $_selectedClinicId and re-enabled clinic Cognito accounts.',
          _ =>
            'Updated billing status of $_selectedClinicId to $billingStatus.',
        };
      });
    } catch (e) {
      if (mounted) setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleInventoryAddon(bool next) async {
    if (_saving || _selectedClinicId.isEmpty) return;
    setState(() {
      _saving = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await ref
          .read(onboardingRepositoryProvider)
          .setClinicInventoryAccess(
            clinicId: _selectedClinicId,
            inventoryEnabled: next,
          );
      await widget.onChanged();
      if (!mounted) return;
      setState(
        () => _statusMessage =
            '${next ? 'Enabled' : 'Disabled'} Pharmacy & Inventory Add-on for $_selectedClinicId.',
      );
    } catch (e) {
      if (mounted) setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _recoverEmail() async {
    if (_saving || _selectedClinicId.isEmpty) return;
    final newEmail = _newEmailCtrl.text.trim().toLowerCase();
    final reason = _emailReasonCtrl.text.trim();
    if (!newEmail.contains('@')) {
      setState(() => _errorMessage = 'Enter a valid new Doctor login email.');
      return;
    }
    if (reason.length < 5) {
      setState(
        () => _errorMessage =
            'Recorded reason (>= 5 chars) is mandatory for email recovery.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await ref
          .read(onboardingRepositoryProvider)
          .recoverDoctorLoginEmail(
            clinicId: _selectedClinicId,
            newEmail: newEmail,
            reason: reason,
          );
      await widget.onChanged();
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Doctor login email updated for $_selectedClinicId and active Cognito sessions signed out. Masked entry logged in Audit Log.';
        _newEmailCtrl.clear();
        _emailReasonCtrl.clear();
      });
    } catch (e) {
      if (mounted) setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final ws = _selectedWorkspace;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_statusMessage != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.success,
            title: 'Access action applied',
            message: _statusMessage!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        if (_errorMessage != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'Access action blocked',
            message: _errorMessage!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        VeayosSectionCard(
          title: 'Workspace Billing & Suspension Control',
          trailing: ws == null
              ? null
              : VeayosChip(
                  label: ws.isActive
                      ? 'Active · ${ws.billingStatus}'
                      : 'Suspended',
                  tone: ws.isActive
                      ? VeayosChipTone.success
                      : VeayosChipTone.critical,
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s3,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  DropdownButton<String>(
                    value: _selectedClinicId.isEmpty ? null : _selectedClinicId,
                    hint: const Text('Select clinic workspace'),
                    items: [
                      for (final item in widget.workspaces)
                        DropdownMenuItem(
                          value: item.clinicId,
                          child: Text(
                            '${item.clinicId} · ${item.clinicName} (${item.doctorName})',
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      final next = widget.workspaces.firstWhere(
                        (e) => e.clinicId == v,
                      );
                      setState(() {
                        _selectedClinicId = v;
                        _billingStatus = next.billingStatus;
                      });
                    },
                  ),
                  DropdownButton<String>(
                    value: _billingStatus,
                    items: const [
                      DropdownMenuItem(value: 'Paid', child: Text('Paid')),
                      DropdownMenuItem(value: 'Trial', child: Text('Trial')),
                      DropdownMenuItem(
                        value: 'Overdue',
                        child: Text('Overdue'),
                      ),
                      DropdownMenuItem(
                        value: 'Suspended',
                        child: Text('Suspended'),
                      ),
                    ],
                    onChanged: (v) =>
                        setState(() => _billingStatus = v ?? 'Paid'),
                  ),
                  SizedBox(
                    width: 240,
                    child: VeayosField(
                      label: 'Reason / Invoice Ref',
                      hint: 'e.g. Overdue invoice #204',
                      controller: _reasonCtrl,
                    ),
                  ),
                  if (ws != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: VeayosSpace.s3,
                        vertical: VeayosSpace.s1,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceSunken,
                        borderRadius: BorderRadius.circular(VeayosRadius.md),
                        border: Border.all(color: c.borderDefault),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Pharmacy & Inventory Add-on',
                            style: VeayosTypography.label.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(width: VeayosSpace.s2),
                          Switch(
                            value: ws.inventoryEnabled,
                            activeColor: c.actionPrimary,
                            onChanged: (_saving || widget.isOffline)
                                ? null
                                : _toggleInventoryAddon,
                          ),
                        ],
                      ),
                    ),
                  VeayosButton(
                    label: 'Save Billing Status',
                    variant: VeayosButtonVariant.secondary,
                    onPressed: (_saving || widget.isOffline)
                        ? null
                        : () => _runAccessAction(
                            action: 'billing',
                            billingStatus: _billingStatus,
                          ),
                  ),
                  VeayosButton(
                    label: 'Suspend & Sign Out All Sessions',
                    variant: VeayosButtonVariant.critical,
                    onPressed: (_saving || widget.isOffline)
                        ? null
                        : () => _runAccessAction(
                            action: 'suspend',
                            billingStatus: 'Suspended',
                          ),
                  ),
                  VeayosButton(
                    label: 'Reactivate',
                    onPressed: (_saving || widget.isOffline)
                        ? null
                        : () => _runAccessAction(
                            action: 'reactivate',
                            billingStatus: 'Paid',
                          ),
                  ),
                ],
              ),
              if (ws != null) ...[
                const SizedBox(height: VeayosSpace.s3),
                Wrap(
                  spacing: VeayosSpace.s2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Queue Ownership Mode:',
                      style: VeayosTypography.caption.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Reception-led'),
                      selected: ws.queueOwnershipMode != 'DoctorLed',
                      onSelected: (_saving || widget.isOffline)
                          ? null
                          : (_) async {
                              setState(() => _saving = true);
                              try {
                                await ref
                                    .read(onboardingRepositoryProvider)
                                    .setClinicQueueMode(
                                      'ReceptionLed',
                                      clinicId: ws.clinicId,
                                    );
                                await widget.onChanged();
                              } catch (e) {
                                if (mounted) {
                                  setState(() => _errorMessage = e.toString());
                                }
                              } finally {
                                if (mounted) setState(() => _saving = false);
                              }
                            },
                    ),
                    ChoiceChip(
                      label: const Text('Doctor-led'),
                      selected: ws.queueOwnershipMode == 'DoctorLed',
                      onSelected: (_saving || widget.isOffline)
                          ? null
                          : (_) async {
                              setState(() => _saving = true);
                              try {
                                await ref
                                    .read(onboardingRepositoryProvider)
                                    .setClinicQueueMode(
                                      'DoctorLed',
                                      clinicId: ws.clinicId,
                                    );
                                await widget.onChanged();
                              } catch (e) {
                                if (mounted) {
                                  setState(() => _errorMessage = e.toString());
                                }
                              } finally {
                                if (mounted) setState(() => _saving = false);
                              }
                            },
                    ),
                  ],
                ),
              ],
              if (ws?.suspensionReason != null &&
                  ws!.suspensionReason!.isNotEmpty) ...[
                const SizedBox(height: VeayosSpace.s2),
                Text(
                  'Last recorded note: ${ws.suspensionReason}',
                  style: VeayosTypography.caption.copyWith(
                    color: c.textWarning,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'Emergency Recovery · Change Doctor Login Email',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Updates the primary Doctor Cognito email and Staff login email, signs out active sessions, and records a masked audit entry. Recorded reason is required.',
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: VeayosSpace.s3),
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s3,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 240,
                    child: VeayosField(
                      label: 'New Doctor Email *',
                      hint: 'new.doctor@clinic.in',
                      controller: _newEmailCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 300,
                    child: VeayosField(
                      label: 'Recorded Reason * (min 5 chars)',
                      hint: 'e.g. Mailbox migrated per signed doctor request',
                      controller: _emailReasonCtrl,
                    ),
                  ),
                  VeayosButton(
                    label: 'Change Login Email & Sign Out',
                    onPressed: (_saving || widget.isOffline)
                        ? null
                        : _recoverEmail,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'Database Continuous Backups (PITR · Zero Patient Data)',
          trailing: VeayosChip(
            label:
                'PITR ${widget.backupStatus.pitrEnabledCount}/${widget.backupStatus.pitrTotalChecked}',
            tone: widget.backupStatus.allPitrEnabled
                ? VeayosChipTone.success
                : VeayosChipTone.warning,
          ),
          child: Text(
            'Region ${widget.backupStatus.region} · Point-in-Time Recovery ${widget.backupStatus.allPitrEnabled ? 'enabled on all checked tables' : 'check pending'} · S3 Versioning: ${widget.backupStatus.s3ObjectVersioningEnabled ? 'On' : 'Off'}',
            style: VeayosTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        AdminAuditPanel(audits: widget.audits),
      ],
    );
  }
}
