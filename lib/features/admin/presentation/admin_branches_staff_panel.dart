// File: lib/features/admin/presentation/admin_branches_staff_panel.dart
// Purpose: Branches and Staff branch-assignment management for PlatformAdmin and own-clinic Admin.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/admin_models.dart';
import '../domain/branch_models.dart';

/// Manages clinic Branches and Staff branch assignments (respects PlatformAdmin vs own-clinic Admin).
class AdminBranchesStaffPanel extends StatefulWidget {
  /// Creates an [AdminBranchesStaffPanel].
  const AdminBranchesStaffPanel({
    super.key,
    required this.isPlatformAdmin,
    required this.ownClinicId,
    required this.branches,
    required this.staff,
    required this.isOffline,
    required this.onSaveBranch,
    required this.onSaveStaff,
    required this.onToggleStaffActive,
  });

  final bool isPlatformAdmin;
  final String ownClinicId;
  final List<BranchModel> branches;
  final List<StaffModel> staff;
  final bool isOffline;
  final Future<void> Function({
    String? id,
    required String clinicId,
    required String name,
    required String code,
    String? address,
    String? phone,
    String? opdTimings,
  })
  onSaveBranch;
  final Future<void> Function({
    String? staffId,
    required String clinicId,
    required String name,
    required String email,
    required String phone,
    required String role,
    required String regNumber,
    required String password,
    required List<String> assignedBranchIds,
  })
  onSaveStaff;
  final Future<void> Function(StaffModel staff) onToggleStaffActive;

  @override
  State<AdminBranchesStaffPanel> createState() =>
      _AdminBranchesStaffPanelState();
}

class _AdminBranchesStaffPanelState extends State<AdminBranchesStaffPanel> {
  String? _editingBranchId;
  late final TextEditingController _brClinicCtrl;
  final _brNameCtrl = TextEditingController();
  final _brCodeCtrl = TextEditingController();
  final _brTimingsCtrl = TextEditingController();
  final _brAddrCtrl = TextEditingController();
  final _brPhoneCtrl = TextEditingController();

  String? _editingStaffId;
  String? _editingStaffEmail;
  bool _showSyntheticTestStaff = false;
  final _staffSectionKey = GlobalKey();
  late final TextEditingController _stClinicCtrl;
  final _stNameCtrl = TextEditingController();
  final _stEmailCtrl = TextEditingController();
  final _stPhoneCtrl = TextEditingController();
  String _stRole = 'Doctor';
  final _stRegCtrl = TextEditingController();
  final _stPassCtrl = TextEditingController();
  final Set<String> _selectedBranchIds = <String>{};
  String? _err;

  @override
  void initState() {
    super.initState();
    final initClinic = widget.isPlatformAdmin ? 'clinic-a' : widget.ownClinicId;
    _brClinicCtrl = TextEditingController(text: initClinic);
    _stClinicCtrl = TextEditingController(text: initClinic);
  }

  @override
  void didUpdateWidget(covariant AdminBranchesStaffPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isPlatformAdmin &&
        widget.ownClinicId.isNotEmpty &&
        widget.ownClinicId != oldWidget.ownClinicId) {
      _brClinicCtrl.text = widget.ownClinicId;
      _stClinicCtrl.text = widget.ownClinicId;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _brClinicCtrl,
      _brNameCtrl,
      _brCodeCtrl,
      _brTimingsCtrl,
      _brAddrCtrl,
      _brPhoneCtrl,
      _stClinicCtrl,
      _stNameCtrl,
      _stEmailCtrl,
      _stPhoneCtrl,
      _stRegCtrl,
      _stPassCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  List<BranchModel> get _branchesForStaffClinic {
    final targetClinic = widget.isPlatformAdmin
        ? _stClinicCtrl.text.trim()
        : widget.ownClinicId;
    return widget.branches.where((b) => b.clinicId == targetClinic).toList();
  }

  Future<void> _submitBranch() async {
    final clinicId = widget.isPlatformAdmin
        ? _brClinicCtrl.text.trim()
        : widget.ownClinicId;
    if (clinicId.isEmpty ||
        _brNameCtrl.text.trim().length < 2 ||
        _brCodeCtrl.text.trim().length < 2) {
      setState(() => _err = 'Enter clinic ID, branch name, and branch code.');
      return;
    }
    setState(() => _err = null);
    await widget.onSaveBranch(
      id: _editingBranchId,
      clinicId: clinicId,
      name: _brNameCtrl.text.trim(),
      code: _brCodeCtrl.text.trim(),
      address: _brAddrCtrl.text.trim(),
      phone: _brPhoneCtrl.text.trim(),
      opdTimings: _brTimingsCtrl.text.trim(),
    );
    if (mounted) {
      setState(() {
        _editingBranchId = null;
        _brNameCtrl.clear();
        _brCodeCtrl.clear();
        _brTimingsCtrl.clear();
        _brAddrCtrl.clear();
        _brPhoneCtrl.clear();
      });
    }
  }

  Future<void> _submitStaff() async {
    final clinicId = widget.isPlatformAdmin
        ? _stClinicCtrl.text.trim()
        : widget.ownClinicId;
    if (_stRole == 'Doctor' && _stRegCtrl.text.trim().isEmpty) {
      setState(
        () => _err = 'Medical registration number is required for Doctors.',
      );
      return;
    }
    if (_editingStaffId == null &&
        (_stNameCtrl.text.trim().isEmpty || _stEmailCtrl.text.trim().isEmpty)) {
      setState(() => _err = 'Name and Email are required.');
      return;
    }
    setState(() => _err = null);
    await widget.onSaveStaff(
      staffId: _editingStaffId,
      clinicId: clinicId,
      name: _stNameCtrl.text.trim(),
      email: _stEmailCtrl.text.trim(),
      phone: _stPhoneCtrl.text.trim(),
      role: _stRole,
      regNumber: _stRegCtrl.text.trim(),
      password: _stPassCtrl.text,
      assignedBranchIds: _stRole == 'PlatformAdmin'
          ? const []
          : _selectedBranchIds.toList(),
    );
    if (mounted) {
      setState(() {
        _editingStaffId = null;
        _editingStaffEmail = null;
        _selectedBranchIds.clear();
        for (final c in [
          _stNameCtrl,
          _stEmailCtrl,
          _stPhoneCtrl,
          _stRegCtrl,
          _stPassCtrl,
        ]) {
          c.clear();
        }
      });
    }
  }

  bool _isSyntheticTestStaff(StaffModel s) =>
      RegExp(r'-\d{10,}@').hasMatch(s.email);

  List<StaffModel> get _visibleSortedStaff {
    final sorted = [...widget.staff]
      ..sort((a, b) {
        final aSynth = _isSyntheticTestStaff(a) ? 1 : 0;
        final bSynth = _isSyntheticTestStaff(b) ? 1 : 0;
        if (aSynth != bSynth) return aSynth.compareTo(bSynth);
        if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
        final aDoc = a.role == 'Doctor' ? 0 : 1;
        final bDoc = b.role == 'Doctor' ? 0 : 1;
        if (aDoc != bDoc) return aDoc.compareTo(bDoc);
        return a.email.compareTo(b.email);
      });
    if (_showSyntheticTestStaff) return sorted;
    return sorted.where((s) => !_isSyntheticTestStaff(s)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final clinicBranches = _branchesForStaffClinic;
    final roles = widget.isPlatformAdmin
        ? const [
            'Doctor',
            'Receptionist',
            'Nurse',
            'Pharmacist',
            'Admin',
            'PlatformAdmin',
          ]
        : const ['Doctor', 'Receptionist', 'Nurse', 'Pharmacist', 'Admin'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_err != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'Check branch or staff fields',
            message: _err!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        VeayosSectionCard(
          title: 'Branches (${widget.branches.length})',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s2,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 130,
                    child: VeayosField(
                      label: 'Clinic ID',
                      controller: _brClinicCtrl,
                      state: widget.isPlatformAdmin
                          ? VeayosFieldState.normal
                          : VeayosFieldState.readonly,
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: VeayosField(
                      label: 'Branch Name',
                      hint: 'e.g. West Branch',
                      controller: _brNameCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 110,
                    child: VeayosField(
                      label: 'Code',
                      hint: 'WEST',
                      controller: _brCodeCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: VeayosField(
                      label: 'OPD Timings',
                      controller: _brTimingsCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 130,
                    child: VeayosField(
                      label: 'Phone',
                      isNumeric: true,
                      controller: _brPhoneCtrl,
                    ),
                  ),
                  VeayosButton(
                    label: _editingBranchId == null
                        ? 'Save Branch'
                        : 'Update Branch',
                    onPressed: widget.isOffline ? null : _submitBranch,
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s2),
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s2,
                children: [
                  for (final b in widget.branches)
                    ActionChip(
                      label: Text(
                        '${b.clinicId} · ${b.name} (${b.code})${b.isDefault ? ' [Default]' : ''}',
                      ),
                      onPressed: () => setState(() {
                        _editingBranchId = b.id;
                        _brClinicCtrl.text = b.clinicId;
                        _brNameCtrl.text = b.name;
                        _brCodeCtrl.text = b.code;
                        _brTimingsCtrl.text = b.opdTimings ?? '';
                        _brAddrCtrl.text = b.address ?? '';
                        _brPhoneCtrl.text = b.phone ?? '';
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          key: _staffSectionKey,
          title: _editingStaffId == null
              ? 'Register Staff & Branch Access (${widget.staff.length})'
              : 'Edit Staff & Branch Access',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_editingStaffId != null) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.info,
                  title: 'Editing Staff Member',
                  message:
                      '${_stNameCtrl.text.trim()} (${_editingStaffEmail ?? ''}) · Modify name, role, Reg No., or branch access and click Update Staff.',
                ),
                const SizedBox(height: VeayosSpace.s2),
              ],
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s2,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 130,
                    child: VeayosField(
                      label: 'Clinic ID',
                      controller: _stClinicCtrl,
                      state: widget.isPlatformAdmin
                          ? VeayosFieldState.normal
                          : VeayosFieldState.readonly,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: VeayosField(
                      label: 'Full Name',
                      controller: _stNameCtrl,
                    ),
                  ),
                  if (_editingStaffId == null)
                    SizedBox(
                      width: 200,
                      child: VeayosField(
                        label: 'Email',
                        controller: _stEmailCtrl,
                      ),
                    ),
                  SizedBox(
                    width: 130,
                    child: VeayosField(
                      label: 'Phone',
                      isNumeric: true,
                      controller: _stPhoneCtrl,
                    ),
                  ),
                  DropdownButton<String>(
                    value: roles.contains(_stRole) ? _stRole : 'Doctor',
                    items: [
                      for (final r in roles)
                        DropdownMenuItem(value: r, child: Text(r)),
                    ],
                    onChanged: (v) => setState(() => _stRole = v ?? 'Doctor'),
                  ),
                  SizedBox(
                    width: 160,
                    child: VeayosField(
                      label: 'Medical Reg No.',
                      controller: _stRegCtrl,
                    ),
                  ),
                  if (_editingStaffId == null)
                    SizedBox(
                      width: 150,
                      child: VeayosField(
                        label: 'Password',
                        obscureText: true,
                        controller: _stPassCtrl,
                      ),
                    ),
                ],
              ),
              if (_stRole != 'PlatformAdmin' && clinicBranches.isNotEmpty) ...[
                const SizedBox(height: VeayosSpace.s2),
                Text(
                  'Assigned Branches (staff see only checked branches):',
                  style: VeayosTypography.caption.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: VeayosSpace.s1),
                Wrap(
                  spacing: VeayosSpace.s2,
                  runSpacing: VeayosSpace.s1,
                  children: [
                    for (final b in clinicBranches)
                      FilterChip(
                        label: Text('${b.name} (${b.code})'),
                        selected: _selectedBranchIds.contains(b.id),
                        onSelected: (sel) => setState(() {
                          if (sel) {
                            _selectedBranchIds.add(b.id);
                          } else {
                            _selectedBranchIds.remove(b.id);
                          }
                        }),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: VeayosSpace.s2),
              Wrap(
                spacing: VeayosSpace.s2,
                children: [
                  VeayosButton(
                    label: _editingStaffId == null
                        ? 'Register Staff'
                        : 'Update Staff',
                    onPressed: widget.isOffline ? null : _submitStaff,
                  ),
                  if (_editingStaffId != null)
                    VeayosButton(
                      label: 'Cancel Edit',
                      variant: VeayosButtonVariant.ghost,
                      onPressed: () => setState(() {
                        _editingStaffId = null;
                        _editingStaffEmail = null;
                        _selectedBranchIds.clear();
                        _stNameCtrl.clear();
                        _stPhoneCtrl.clear();
                        _stRegCtrl.clear();
                      }),
                    ),
                  if (widget.staff.any(_isSyntheticTestStaff))
                    FilterChip(
                      label: Text(
                        'Show synthetic test users (${widget.staff.where(_isSyntheticTestStaff).length})',
                      ),
                      selected: _showSyntheticTestStaff,
                      onSelected: (v) =>
                          setState(() => _showSyntheticTestStaff = v),
                    ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              for (final s in _visibleSortedStaff)
                ListTile(
                  leading: VeayosChip(
                    label: s.isActive ? 'Active' : 'Disabled',
                    tone: s.isActive
                        ? VeayosChipTone.success
                        : VeayosChipTone.critical,
                  ),
                  title: Text(
                    '${s.name} · ${s.role} (${s.clinicId})',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${s.email}${s.assignedBranchIds.isNotEmpty ? ' · Branches: ${s.assignedBranchIds.join(', ')}' : ''}',
                    style: VeayosTypography.caption.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  trailing: Wrap(
                    spacing: VeayosSpace.s2,
                    children: [
                      VeayosButton(
                        label: 'Edit',
                        size: VeayosButtonSize.sm,
                        variant: VeayosButtonVariant.secondary,
                        onPressed: () {
                          setState(() {
                            _editingStaffId = s.id;
                            _editingStaffEmail = s.email;
                            _stClinicCtrl.text = s.clinicId;
                            _stNameCtrl.text = s.name;
                            _stPhoneCtrl.text = s.phone ?? '';
                            _stRole = roles.contains(s.role)
                                ? s.role
                                : 'Doctor';
                            _stRegCtrl.text = s.regNumber ?? '';
                            _selectedBranchIds
                              ..clear()
                              ..addAll(s.assignedBranchIds);
                          });
                          final ctx = _staffSectionKey.currentContext;
                          if (ctx != null) {
                            Scrollable.ensureVisible(
                              ctx,
                              duration: const Duration(milliseconds: 220),
                            );
                          }
                        },
                      ),
                      VeayosButton(
                        label: s.isActive ? 'Disable' : 'Enable',
                        size: VeayosButtonSize.sm,
                        variant: s.isActive
                            ? VeayosButtonVariant.critical
                            : VeayosButtonVariant.secondary,
                        onPressed: widget.isOffline
                            ? null
                            : () => widget.onToggleStaffActive(s),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
