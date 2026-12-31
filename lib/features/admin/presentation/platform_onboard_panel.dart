// File: lib/features/admin/presentation/platform_onboard_panel.dart
// Purpose: VEAYOS PlatformAdmin Onboard Doctor view matching design/derma/admin-01-onboard-doctor.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../data/admin_repository.dart';
import '../data/onboarding_repository.dart';
import '../domain/onboarding_models.dart';

/// Onboard Doctor form + Add single-clinic staff + Provisioned Workspaces with Resend Invitation.
class PlatformOnboardPanel extends ConsumerStatefulWidget {
  /// Creates a [PlatformOnboardPanel].
  const PlatformOnboardPanel({
    super.key,
    required this.workspaces,
    required this.initialSuggestedClinicId,
    required this.isOffline,
    required this.onChanged,
  });

  final List<ProvisionedWorkspaceModel> workspaces;
  final String initialSuggestedClinicId;
  final bool isOffline;
  final Future<void> Function() onChanged;

  @override
  ConsumerState<PlatformOnboardPanel> createState() =>
      _PlatformOnboardPanelState();
}

class _PlatformOnboardPanelState extends ConsumerState<PlatformOnboardPanel> {
  final _clinicIdCtrl = TextEditingController();
  final _doctorNameCtrl = TextEditingController();
  final _clinicNameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _regCtrl = TextEditingController();
  final _qualCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  bool _inventoryEnabled = false;

  // Idempotency key resets only when form fields change or after explicit Reset.
  String _onboardingKey = 'onb-${DateTime.now().microsecondsSinceEpoch}';
  bool _submitting = false;
  String? _statusMessage;
  String? _errorMessage;
  String? _resendingStaffId;

  // Add single-clinic staff state (no password shown or returned).
  bool _showStaffCard = false;
  String _staffClinicId = '';
  final _stNameCtrl = TextEditingController();
  final _stEmailCtrl = TextEditingController();
  final _stPhoneCtrl = TextEditingController();
  final _stRegCtrl = TextEditingController();
  String _staffRole = 'Receptionist';
  bool _addingStaff = false;

  // Workspace search & filter state.
  final _wsSearchCtrl = TextEditingController();
  String _wsFilter = 'All';

  @override
  void initState() {
    super.initState();
    _clinicIdCtrl.text = widget.initialSuggestedClinicId;
    if (widget.workspaces.isNotEmpty) {
      _staffClinicId = widget.workspaces.first.clinicId;
    }
  }

  @override
  void didUpdateWidget(covariant PlatformOnboardPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_clinicIdCtrl.text.trim().isEmpty &&
        widget.initialSuggestedClinicId.isNotEmpty) {
      _clinicIdCtrl.text = widget.initialSuggestedClinicId;
    }
    if (_staffClinicId.isEmpty && widget.workspaces.isNotEmpty) {
      _staffClinicId = widget.workspaces.first.clinicId;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _clinicIdCtrl,
      _doctorNameCtrl,
      _clinicNameCtrl,
      _emailCtrl,
      _phoneCtrl,
      _regCtrl,
      _qualCtrl,
      _addressCtrl,
      _stNameCtrl,
      _stEmailCtrl,
      _stPhoneCtrl,
      _stRegCtrl,
      _wsSearchCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _gridRow(BuildContext context, List<(int flex, Widget child)> cells) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 720) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cells.length; i++) ...[
                cells[i].$2,
                if (i < cells.length - 1)
                  const SizedBox(height: VeayosSpace.s3),
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < cells.length; i++) ...[
              Expanded(flex: cells[i].$1, child: cells[i].$2),
              if (i < cells.length - 1) const SizedBox(width: VeayosSpace.s3),
            ],
          ],
        );
      },
    );
  }

  void _touchKey() {
    _onboardingKey = 'onb-${DateTime.now().microsecondsSinceEpoch}';
  }

  Future<void> _suggestId() async {
    try {
      final nextId = await ref
          .read(onboardingRepositoryProvider)
          .suggestClinicId();
      if (!mounted) return;
      setState(() {
        _clinicIdCtrl.text = nextId;
        _touchKey();
        _errorMessage = null;
      });
    } catch (e) {
      if (mounted) setState(() => _errorMessage = e.toString());
    }
  }

  Future<void> _submitOnboarding() async {
    if (_submitting) return;
    final cid = _clinicIdCtrl.text.trim().toUpperCase();
    final dName = _doctorNameCtrl.text.trim();
    final cName = _clinicNameCtrl.text.trim();
    final email = _emailCtrl.text.trim().toLowerCase();
    final phone = _phoneCtrl.text.trim();
    final reg = _regCtrl.text.trim();
    final qual = _qualCtrl.text.trim();
    final addr = _addressCtrl.text.trim();

    if (!RegExp(r'^D-\d{4,}$').hasMatch(cid)) {
      setState(() => _errorMessage = 'Clinic ID must match D-XXXX.');
      return;
    }
    if (dName.length < 2 ||
        cName.length < 2 ||
        !email.contains('@') ||
        phone.length < 7 ||
        reg.length < 2 ||
        qual.length < 2 ||
        addr.length < 3) {
      setState(
        () => _errorMessage =
            'Fill all required doctor & clinic fields cleanly before submitting.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final result = await ref
          .read(onboardingRepositoryProvider)
          .onboardClinicDoctor(
            clinicId: cid,
            doctorName: dName,
            clinicName: cName,
            email: email,
            phone: phone,
            regNumber: reg,
            qualification: qual,
            address: addr,
            queueOwnershipMode: 'ReceptionLed',
            onboardingKey: _onboardingKey,
            inventoryEnabled: _inventoryEnabled,
          );
      await widget.onChanged();
      final suggested = await ref
          .read(onboardingRepositoryProvider)
          .suggestClinicId();
      if (!mounted) return;
      setState(() {
        _statusMessage = result.idempotentReplay
            ? '${result.workspace.clinicId} (${result.workspace.doctorName}) already provisioned (idempotent replay, zero duplicates).'
            : 'Provisioned ${result.workspace.clinicId} · ${result.workspace.clinicName} for ${result.workspace.doctorName}. Cognito email invitation dispatched.';
        _clinicIdCtrl.text = suggested;
        for (final c in [
          _doctorNameCtrl,
          _clinicNameCtrl,
          _emailCtrl,
          _phoneCtrl,
          _regCtrl,
          _qualCtrl,
          _addressCtrl,
        ]) {
          c.clear();
        }
        _touchKey();
      });
    } catch (e) {
      if (mounted) setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _resendInvite(ProvisionedWorkspaceModel ws) async {
    final staffId = ws.doctorStaffId;
    if (staffId == null || staffId.isEmpty) return;
    setState(() {
      _resendingStaffId = staffId;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await ref
          .read(onboardingRepositoryProvider)
          .resendStaffInvitation(staffId);
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Cognito resent the invitation email for ${ws.clinicId} (${ws.doctorName}).';
      });
      await widget.onChanged();
    } catch (e) {
      if (mounted) setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _resendingStaffId = null);
    }
  }

  Future<void> _submitSingleStaff() async {
    if (_addingStaff || _staffClinicId.isEmpty) return;
    final name = _stNameCtrl.text.trim();
    final email = _stEmailCtrl.text.trim().toLowerCase();
    final reg = _stRegCtrl.text.trim();
    if (name.length < 2 || !email.contains('@')) {
      setState(() => _errorMessage = 'Staff name and valid email required.');
      return;
    }
    if (_staffRole == 'Doctor' && reg.length < 2) {
      setState(
        () => _errorMessage = 'Registration number is required for Doctors.',
      );
      return;
    }

    setState(() {
      _addingStaff = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await ref
          .read(adminRepositoryProvider)
          .createStaff(
            clinicId: _staffClinicId,
            name: name,
            email: email,
            role: _staffRole,
            phone: _stPhoneCtrl.text.trim(),
            regNumber: reg,
          );
      await widget.onChanged();
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Added $_staffRole $name to $_staffClinicId. Invitation email sent via Cognito.';
        for (final c in [_stNameCtrl, _stEmailCtrl, _stPhoneCtrl, _stRegCtrl]) {
          c.clear();
        }
      });
    } catch (e) {
      if (mounted) setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _addingStaff = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_statusMessage != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.success,
            title: 'Onboarding complete',
            message: _statusMessage!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        if (_errorMessage != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'Action failed',
            message: _errorMessage!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        VeayosSectionCard(
          title: 'Onboard Doctor & Provision Isolated Clinic',
          trailing: const VeayosChip(
            label: 'Module: Allopathy',
            tone: VeayosChipTone.brand,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Creates an isolated clinic, Doctor profile, and Cognito account in one atomic transaction. Cognito sends the invitation email with temporary password directly (never displayed to VEAYOS admins).',
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: VeayosSpace.s4),
              _gridRow(context, [
                (
                  2,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: VeayosField(
                          label: 'Clinic ID (D-XXXX) *',
                          hint: 'D-0001',
                          controller: _clinicIdCtrl,
                          onChanged: (_) => _touchKey(),
                        ),
                      ),
                      const SizedBox(width: VeayosSpace.s2),
                      VeayosButton(
                        label: 'Suggest ID',
                        variant: VeayosButtonVariant.secondary,
                        onPressed: (_submitting || widget.isOffline)
                            ? null
                            : _suggestId,
                      ),
                    ],
                  ),
                ),
                (
                  2,
                  VeayosField(
                    label: 'Doctor Name *',
                    hint: 'Dr. Ananya Rao',
                    controller: _doctorNameCtrl,
                    onChanged: (_) => _touchKey(),
                  ),
                ),
                (
                  2,
                  VeayosField(
                    label: 'Clinic Name *',
                    hint: 'Rao Polyclinic',
                    controller: _clinicNameCtrl,
                    onChanged: (_) => _touchKey(),
                  ),
                ),
              ]),
              const SizedBox(height: VeayosSpace.s3),
              _gridRow(context, [
                (
                  2,
                  VeayosField(
                    label: 'Doctor Login Email *',
                    hint: 'doctor@clinic.in',
                    controller: _emailCtrl,
                    onChanged: (_) => _touchKey(),
                  ),
                ),
                (
                  1,
                  VeayosField(
                    label: 'Phone *',
                    hint: '9800000001',
                    isNumeric: true,
                    controller: _phoneCtrl,
                    onChanged: (_) => _touchKey(),
                  ),
                ),
                (
                  2,
                  VeayosField(
                    label: 'Medical Reg. Number *',
                    hint: 'MH-DOC-2041',
                    controller: _regCtrl,
                    onChanged: (_) => _touchKey(),
                  ),
                ),
              ]),
              const SizedBox(height: VeayosSpace.s3),
              _gridRow(context, [
                (
                  2,
                  VeayosField(
                    label: 'Qualification *',
                    hint: 'MBBS, MD (Med)',
                    controller: _qualCtrl,
                    onChanged: (_) => _touchKey(),
                  ),
                ),
                (
                  3,
                  VeayosField(
                    label: 'Clinic Address *',
                    hint: 'Street, City, State',
                    controller: _addressCtrl,
                    onChanged: (_) => _touchKey(),
                  ),
                ),
              ]),
              const SizedBox(height: VeayosSpace.s4),
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s3,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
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
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pharmacy & Inventory Add-on',
                                style: VeayosTypography.label.copyWith(
                                  color: c.textPrimary,
                                ),
                              ),
                              Text(
                                _inventoryEnabled
                                    ? 'Paid add-on ON (Stock, Purchases & Pharmacist unlocked)'
                                    : 'Standard OPD plan (No Pharmacy tab)',
                                style: VeayosTypography.caption.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: VeayosSpace.s2),
                        Switch(
                          value: _inventoryEnabled,
                          activeColor: c.actionPrimary,
                          onChanged: (v) => setState(() {
                            _inventoryEnabled = v;
                            _touchKey();
                          }),
                        ),
                      ],
                    ),
                  ),
                  VeayosButton(
                    label: _submitting
                        ? 'Provisioning Clinic...'
                        : 'Onboard Doctor & Send Invite',
                    size: VeayosButtonSize.lg,
                    onPressed: (_submitting || widget.isOffline)
                        ? null
                        : _submitOnboarding,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'Add Single-Clinic Staff (Optional)',
          trailing: TextButton(
            onPressed: () => setState(() => _showStaffCard = !_showStaffCard),
            child: Text(_showStaffCard ? 'Hide' : 'Expand'),
          ),
          child: !_showStaffCard
              ? Text(
                  'Provision an extra Receptionist, Pharmacist, or Associate Doctor under an existing clinic without displaying passwords.',
                  style: VeayosTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _gridRow(context, [
                      (
                        3,
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: _staffClinicId.isEmpty ? null : _staffClinicId,
                          decoration: InputDecoration(
                            labelText: 'Clinic *',
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: VeayosSpace.s3,
                              vertical: VeayosSpace.s2,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                VeayosRadius.md,
                              ),
                            ),
                          ),
                          items: [
                            for (final w in widget.workspaces)
                              DropdownMenuItem(
                                value: w.clinicId,
                                child: Text(
                                  '${w.clinicId} · ${w.clinicName}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) =>
                              setState(() => _staffClinicId = v ?? ''),
                        ),
                      ),
                      (
                        2,
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: _staffRole,
                          decoration: InputDecoration(
                            labelText: 'Role *',
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: VeayosSpace.s3,
                              vertical: VeayosSpace.s2,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                VeayosRadius.md,
                              ),
                            ),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Receptionist',
                              child: Text('Receptionist'),
                            ),
                            DropdownMenuItem(
                              value: 'Pharmacist',
                              child: Text('Pharmacist'),
                            ),
                            DropdownMenuItem(
                              value: 'Doctor',
                              child: Text('Doctor'),
                            ),
                          ],
                          onChanged: (v) =>
                              setState(() => _staffRole = v ?? 'Receptionist'),
                        ),
                      ),
                    ]),
                    const SizedBox(height: VeayosSpace.s3),
                    _gridRow(context, [
                      (
                        2,
                        VeayosField(
                          label: 'Full Name *',
                          controller: _stNameCtrl,
                        ),
                      ),
                      (
                        2,
                        VeayosField(
                          label: 'Login Email *',
                          controller: _stEmailCtrl,
                        ),
                      ),
                      (
                        1,
                        VeayosField(
                          label: 'Phone',
                          isNumeric: true,
                          controller: _stPhoneCtrl,
                        ),
                      ),
                      if (_staffRole == 'Doctor')
                        (
                          1,
                          VeayosField(
                            label: 'Reg No. *',
                            controller: _stRegCtrl,
                          ),
                        ),
                    ]),
                    const SizedBox(height: VeayosSpace.s3),
                    Align(
                      alignment: Alignment.centerRight,
                      child: VeayosButton(
                        label: _addingStaff
                            ? 'Adding...'
                            : 'Add Staff & Send Invite',
                        onPressed: (_addingStaff || widget.isOffline)
                            ? null
                            : _submitSingleStaff,
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        Builder(
          builder: (context) {
            final q = _wsSearchCtrl.text.trim().toLowerCase();
            final filteredWorkspaces = widget.workspaces.where((ws) {
              final isSynth = ws.doctorEmail.toLowerCase().endsWith(
                '@veayos-synth.test',
              );
              final matchesFilter = switch (_wsFilter) {
                'Live clinics' => !isSynth,
                'Invite pending' => ws.isInvitePending,
                'Suspended' => !ws.isActive,
                _ => true,
              };
              if (!matchesFilter) return false;
              if (q.isEmpty) return true;
              return ws.clinicId.toLowerCase().contains(q) ||
                  ws.clinicName.toLowerCase().contains(q) ||
                  ws.doctorName.toLowerCase().contains(q) ||
                  ws.doctorEmail.toLowerCase().contains(q);
            }).toList();

            return VeayosSectionCard(
              title:
                  'Provisioned Workspaces (${filteredWorkspaces.length} of ${widget.workspaces.length})',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 280,
                        child: VeayosField(
                          label: 'Search Workspaces',
                          hint: 'ID, clinic, doctor or email',
                          controller: _wsSearchCtrl,
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      for (final f in const [
                        'All',
                        'Live clinics',
                        'Invite pending',
                        'Suspended',
                      ])
                        ChoiceChip(
                          label: Text(f),
                          selected: _wsFilter == f,
                          onSelected: (_) => setState(() => _wsFilter = f),
                        ),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s3),
                  if (filteredWorkspaces.isEmpty)
                    Text(
                      widget.workspaces.isEmpty
                          ? 'No clinics provisioned yet.'
                          : 'No workspaces matched this filter.',
                      style: VeayosTypography.bodySmall.copyWith(
                        color: c.textSecondary,
                      ),
                    )
                  else
                    for (final ws in filteredWorkspaces)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: VeayosSpace.s2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: VeayosSpace.s4,
                          vertical: VeayosSpace.s3,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSunken,
                          borderRadius: BorderRadius.circular(VeayosRadius.md),
                          border: Border.all(color: c.borderDefault),
                        ),
                        child: LayoutBuilder(
                          builder: (context, rowBox) {
                            final statusWidgets = Wrap(
                              spacing: VeayosSpace.s2,
                              runSpacing: VeayosSpace.s1,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                VeayosChip(
                                  label: ws.inventoryEnabled
                                      ? 'Inventory ON'
                                      : 'Standard OPD',
                                  tone: ws.inventoryEnabled
                                      ? VeayosChipTone.accent
                                      : VeayosChipTone.neutral,
                                ),
                                VeayosChip(
                                  label: ws.isActive
                                      ? ws.billingStatus
                                      : 'Suspended (${ws.billingStatus})',
                                  tone: ws.isActive
                                      ? VeayosChipTone.success
                                      : VeayosChipTone.critical,
                                ),
                                if (ws.cognitoStatus != null)
                                  VeayosChip(
                                    label: ws.isInvitePending
                                        ? 'Invite pending'
                                        : ws.cognitoStatus!,
                                    tone: ws.isInvitePending
                                        ? VeayosChipTone.warning
                                        : VeayosChipTone.neutral,
                                  ),
                                if (ws.doctorStaffId != null &&
                                    (ws.isInvitePending ||
                                        ws.cognitoStatus == null))
                                  VeayosButton(
                                    label: _resendingStaffId == ws.doctorStaffId
                                        ? 'Sending...'
                                        : 'Resend invitation',
                                    variant: VeayosButtonVariant.secondary,
                                    size: VeayosButtonSize.sm,
                                    onPressed:
                                        (widget.isOffline ||
                                            _resendingStaffId ==
                                                ws.doctorStaffId)
                                        ? null
                                        : () => _resendInvite(ws),
                                  ),
                              ],
                            );

                            final infoSection = Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                VeayosChip(
                                  label: ws.clinicId,
                                  tone: VeayosChipTone.brand,
                                ),
                                const SizedBox(width: VeayosSpace.s3),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${ws.clinicName} · ${ws.doctorName}',
                                        style: VeayosTypography.bodyDefault
                                            .copyWith(
                                              color: c.textPrimary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      Text(
                                        '${ws.doctorEmail.isEmpty ? 'No doctor email' : ws.doctorEmail}'
                                        '${ws.doctorRegNumber.isEmpty ? '' : ' · Reg ${ws.doctorRegNumber}'}'
                                        ' · ${ws.module}',
                                        style: VeayosTypography.caption
                                            .copyWith(color: c.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );

                            if (rowBox.maxWidth < 760) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  infoSection,
                                  const SizedBox(height: VeayosSpace.s2),
                                  statusWidgets,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(child: infoSection),
                                const SizedBox(width: VeayosSpace.s3),
                                statusWidgets,
                              ],
                            );
                          },
                        ),
                      ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
