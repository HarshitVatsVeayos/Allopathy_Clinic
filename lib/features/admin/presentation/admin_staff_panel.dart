// File: lib/features/admin/presentation/admin_staff_panel.dart
// Purpose: Clinic Staff registration, editing, and Enable/Disable controls for PlatformAdmin and Clinic Doctor.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/admin_models.dart';

/// Manages clinic Doctors and Staff (respects PlatformAdmin across clinics vs Doctor own clinic only).
class AdminStaffPanel extends StatefulWidget {
  /// Creates an [AdminStaffPanel].
  const AdminStaffPanel({
    super.key,
    required this.isPlatformAdmin,
    required this.ownClinicId,
    required this.staff,
    required this.isOffline,
    this.allowPharmacist = true,
    required this.onSaveStaff,
    required this.onToggleStaffActive,
  });

  final bool isPlatformAdmin;
  final String ownClinicId;
  final List<StaffModel> staff;
  final bool isOffline;
  final bool allowPharmacist;
  final Future<void> Function({
    String? staffId,
    required String clinicId,
    required String name,
    required String email,
    required String phone,
    required String role,
    required String regNumber,
    required String password,
  })
  onSaveStaff;
  final Future<void> Function(StaffModel staff) onToggleStaffActive;

  @override
  State<AdminStaffPanel> createState() => _AdminStaffPanelState();
}

class _AdminStaffPanelState extends State<AdminStaffPanel> {
  String? _editingStaffId;
  String? _editingStaffEmail;
  bool _showSyntheticTestStaff = false;
  final _staffSectionKey = GlobalKey();
  late final TextEditingController _stClinicCtrl;
  final _stNameCtrl = TextEditingController();
  final _stEmailCtrl = TextEditingController();
  final _stPhoneCtrl = TextEditingController();
  String _stRole = 'Receptionist';
  final _stRegCtrl = TextEditingController();
  final _stPassCtrl = TextEditingController();
  String? _err;

  @override
  void initState() {
    super.initState();
    final initClinic = widget.isPlatformAdmin ? 'clinic-a' : widget.ownClinicId;
    _stClinicCtrl = TextEditingController(text: initClinic);
    _stRole = widget.isPlatformAdmin ? 'Doctor' : 'Receptionist';
  }

  @override
  void didUpdateWidget(covariant AdminStaffPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isPlatformAdmin &&
        widget.ownClinicId.isNotEmpty &&
        widget.ownClinicId != oldWidget.ownClinicId) {
      _stClinicCtrl.text = widget.ownClinicId;
    }
  }

  @override
  void dispose() {
    for (final c in [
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
    );
    if (mounted) {
      setState(() {
        _editingStaffId = null;
        _editingStaffEmail = null;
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
    final roles = widget.isPlatformAdmin
        ? const ['Doctor', 'Receptionist', 'Pharmacist', 'PlatformAdmin']
        : widget.allowPharmacist
        ? const ['Doctor', 'Receptionist', 'Pharmacist']
        : const ['Doctor', 'Receptionist'];
    if (!roles.contains(_stRole)) {
      _stRole = roles.first;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_err != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'Check staff fields',
            message: _err!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        VeayosSectionCard(
          key: _staffSectionKey,
          title: _editingStaffId == null
              ? 'Register Clinic Staff (${widget.staff.length})'
              : 'Edit Clinic Staff',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_editingStaffId != null) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.info,
                  title: 'Editing Staff Member',
                  message:
                      '${_stNameCtrl.text.trim()} (${_editingStaffEmail ?? ''}) · Modify name, role, or Reg No. and click Update Staff.',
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
                      width: 170,
                      child: VeayosField(
                        label: 'Password',
                        hint: 'Blank = email invite',
                        obscureText: true,
                        controller: _stPassCtrl,
                      ),
                    ),
                ],
              ),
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
                    s.email,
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
