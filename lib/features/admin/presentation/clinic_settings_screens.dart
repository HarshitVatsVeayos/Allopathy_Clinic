// File: lib/features/admin/presentation/clinic_settings_screens.dart
// Purpose: Doctor MY SETTINGS screens matching reference screenshots: Profile & Clinic, Regulatory Permits (soft-delete), and Login & Security.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../data/admin_repository.dart';
import '../domain/admin_models.dart';

String _maskEmail(String raw) {
  final parts = raw.split('@');
  if (parts.length != 2 || parts[0].length < 2) return raw;
  return '${parts[0].substring(0, 2)}***@${parts[1]}';
}

/// Doctor `Profile & Clinic` (`/my-settings/profile`) matching screenshot `43a5b240`.
class DoctorProfileClinicScreen extends ConsumerStatefulWidget {
  /// Creates a [DoctorProfileClinicScreen].
  const DoctorProfileClinicScreen({super.key});

  @override
  ConsumerState<DoctorProfileClinicScreen> createState() =>
      _DoctorProfileClinicScreenState();
}

class _DoctorProfileClinicScreenState
    extends ConsumerState<DoctorProfileClinicScreen> {
  final _docNameCtrl = TextEditingController();
  final _qualCtrl = TextEditingController();
  final _regCtrl = TextEditingController();
  final _clinicNameCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _stateCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _waCtrl = TextEditingController();

  bool _hydrated = false;
  bool _saving = false;
  String? _statusMsg;
  String? _errorMsg;

  @override
  void dispose() {
    for (final c in [
      _docNameCtrl,
      _qualCtrl,
      _regCtrl,
      _clinicNameCtrl,
      _addrCtrl,
      _cityCtrl,
      _stateCtrl,
      _pinCtrl,
      _phoneCtrl,
      _waCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _hydrate(ClinicSettingsModel clinic) {
    if (_hydrated) return;
    _hydrated = true;
    _docNameCtrl.text = clinic.doctorName ?? '';
    _qualCtrl.text = clinic.doctorQualification ?? '';
    _regCtrl.text = clinic.doctorRegNumber ?? '';
    _clinicNameCtrl.text = clinic.name;
    _addrCtrl.text = clinic.address ?? '';
    _cityCtrl.text = clinic.city ?? '';
    _stateCtrl.text = clinic.state ?? '';
    _pinCtrl.text = clinic.pincode ?? '';
    _phoneCtrl.text = clinic.phone ?? '';
    _waCtrl.text = clinic.whatsapp ?? '';
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _statusMsg = null;
      _errorMsg = null;
    });
    try {
      await ref
          .read(adminRepositoryProvider)
          .saveDoctorProfileAndClinic(
            doctorName: _docNameCtrl.text.trim(),
            clinicName: _clinicNameCtrl.text.trim(),
            qualification: _qualCtrl.text.trim(),
            regNumber: _regCtrl.text.trim(),
            address: _addrCtrl.text.trim(),
            city: _cityCtrl.text.trim(),
            state: _stateCtrl.text.trim(),
            pincode: _pinCtrl.text.trim(),
            phone: _phoneCtrl.text.trim(),
            whatsapp: _waCtrl.text.trim(),
          );
      _hydrated = false;
      ref.invalidate(clinicSettingsProvider);
      if (mounted) {
        setState(
          () => _statusMsg =
              'Saved Profile & Clinic details and appended entry to Change Log.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Doctor access only',
          message:
              'Only the clinic Doctor can manage Profile & Clinic settings.',
        ),
      );
    }
    final conn = ref.watch(connectivityProvider);
    final clinicAsync = ref.watch(clinicSettingsProvider);
    final clinic = clinicAsync.valueOrNull;
    if (clinic != null) _hydrate(clinic);

    final logItems = clinic?.profileChangeLog ?? const [];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: VeayosStateView(
        isLoading: clinicAsync.isLoading && clinic == null,
        isEmpty: clinic == null,
        connectionState: conn,
        errorMessage: clinicAsync.hasError
            ? clinicAsync.error.toString()
            : null,
        emptyTitle: 'Clinic profile unavailable',
        emptyMessage: 'Retry to load clinic settings.',
        onRetry: () => ref.invalidate(clinicSettingsProvider),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: VeayosSpace.s3,
              runSpacing: VeayosSpace.s2,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Profile & Clinic',
                      style: VeayosTypography.headingH2.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    Text(
                      'Doctor credentials, clinic address & change log',
                      style: VeayosTypography.caption.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
                VeayosButton(
                  label: _saving ? 'Saving...' : 'Review & Save changes',
                  icon: Icons.fact_check_outlined,
                  onPressed: (_saving || conn == VeayosConnectionState.offline)
                      ? null
                      : _save,
                ),
              ],
            ),
            const SizedBox(height: VeayosSpace.s4),
            if (_statusMsg != null) ...[
              VeayosAlertBanner(
                severity: VeayosAlertSeverity.success,
                title: 'Profile updated',
                message: _statusMsg!,
              ),
              const SizedBox(height: VeayosSpace.s3),
            ],
            if (_errorMsg != null) ...[
              VeayosAlertBanner(
                severity: VeayosAlertSeverity.critical,
                title: 'Update blocked',
                message: _errorMsg!,
              ),
              const SizedBox(height: VeayosSpace.s3),
            ],
            VeayosSectionCard(
              title: 'Doctor & Clinic Details',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Doctor Details',
                    style: VeayosTypography.label.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s2),
                  Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s3,
                    children: [
                      SizedBox(
                        width: 240,
                        child: VeayosField(
                          label: 'Display name',
                          controller: _docNameCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: VeayosField(
                          label: 'Qualifications',
                          hint: 'MBBS, MD (Med)',
                          controller: _qualCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: VeayosField(
                          label: 'Registration number',
                          hint: 'MMC-2026-0001',
                          controller: _regCtrl,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s4),
                  Text(
                    'Clinic Details',
                    style: VeayosTypography.label.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s2),
                  Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s3,
                    children: [
                      SizedBox(
                        width: 240,
                        child: VeayosField(
                          label: 'Clinic name',
                          controller: _clinicNameCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 300,
                        child: VeayosField(
                          label: 'Address',
                          controller: _addrCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: VeayosField(
                          label: 'City',
                          controller: _cityCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: VeayosField(
                          label: 'State',
                          controller: _stateCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 150,
                        child: VeayosField(
                          label: 'Pincode (6 digits)',
                          isNumeric: true,
                          controller: _pinCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 180,
                        child: VeayosField(
                          label: 'Contact phone',
                          isNumeric: true,
                          controller: _phoneCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 180,
                        child: VeayosField(
                          label: 'WhatsApp number',
                          isNumeric: true,
                          controller: _waCtrl,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: VeayosSpace.s4),
            VeayosSectionCard(
              title: 'Change Log (${logItems.length})',
              child: logItems.isEmpty
                  ? Text(
                      'No profile updates logged yet.',
                      style: VeayosTypography.bodySmall.copyWith(
                        color: c.textSecondary,
                      ),
                    )
                  : Column(
                      children: [
                        for (final entry in logItems.take(25))
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: VeayosSpace.s2,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                VeayosChip(
                                  label: entry.category,
                                  tone: VeayosChipTone.neutral,
                                ),
                                const SizedBox(width: VeayosSpace.s3),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        entry.action,
                                        style: VeayosTypography.bodySmall
                                            .copyWith(color: c.textPrimary),
                                      ),
                                      Text(
                                        entry.timestamp,
                                        style: VeayosTypography.dataSmall
                                            .copyWith(color: c.textTertiary),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Doctor `Regulatory Permits` (`/my-settings/permits`) matching screenshot `27d5ea3b`.
class RegulatoryPermitsScreen extends ConsumerStatefulWidget {
  /// Creates a [RegulatoryPermitsScreen].
  const RegulatoryPermitsScreen({super.key});

  @override
  ConsumerState<RegulatoryPermitsScreen> createState() =>
      _RegulatoryPermitsScreenState();
}

class _RegulatoryPermitsScreenState
    extends ConsumerState<RegulatoryPermitsScreen> {
  final _nameCtrl = TextEditingController();
  final _numCtrl = TextEditingController();
  final _expCtrl = TextEditingController();
  bool _showForm = false;
  bool _busy = false;
  String? _statusMsg;
  String? _errorMsg;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _numCtrl.dispose();
    _expCtrl.dispose();
    super.dispose();
  }

  Future<void> _addPermit() async {
    setState(() {
      _busy = true;
      _errorMsg = null;
      _statusMsg = null;
    });
    try {
      await ref
          .read(adminRepositoryProvider)
          .manageClinicPermit(
            action: 'add',
            permitName: _nameCtrl.text.trim(),
            permitNumber: _numCtrl.text.trim(),
            expiresOn: _expCtrl.text.trim(),
          );
      _nameCtrl.clear();
      _numCtrl.clear();
      _expCtrl.clear();
      ref.invalidate(clinicSettingsProvider);
      if (mounted) {
        setState(() {
          _showForm = false;
          _statusMsg = 'Permit added to clinic registry.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removePermit(ClinicPermitModel permit) async {
    setState(() {
      _busy = true;
      _errorMsg = null;
      _statusMsg = null;
    });
    try {
      await ref
          .read(adminRepositoryProvider)
          .manageClinicPermit(action: 'remove', permitId: permit.id);
      ref.invalidate(clinicSettingsProvider);
      if (mounted) {
        setState(
          () => _statusMsg =
              'Soft-removed ${permit.permitName}; audit trail preserved.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Doctor access only',
          message: 'Only the clinic Doctor can manage regulatory permits.',
        ),
      );
    }

    final conn = ref.watch(connectivityProvider);
    final clinicAsync = ref.watch(clinicSettingsProvider);
    final state =
        clinicAsync.valueOrNull?.permitsState ?? const ClinicPermitsState();
    final active = state.activePermits;
    final removed = state.removedPermits;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s2,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Regulatory Permits',
                    style: VeayosTypography.headingH2.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    'Track registrations, expiries & soft-removed records',
                    style: VeayosTypography.caption.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
              VeayosButton(
                label: _showForm ? 'Cancel' : '+ Add permit',
                onPressed: () => setState(() => _showForm = !_showForm),
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s4),
          if (_statusMsg != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.success,
              title: 'Permits updated',
              message: _statusMsg!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (_errorMsg != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Permit action failed',
              message: _errorMsg!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (_showForm) ...[
            VeayosSectionCard(
              title: 'Add Permit',
              child: Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s3,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 220,
                    child: VeayosField(
                      label: 'Permit Name',
                      hint: 'e.g. State Medical Reg',
                      controller: _nameCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: VeayosField(
                      label: 'Permit / Reg No.',
                      hint: 'MH-9988',
                      controller: _numCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 195,
                    child: VeayosDateField(
                      label: 'Expiry (YYYY-MM-DD)',
                      hint: '2028-12-31',
                      allowClear: true,
                      controller: _expCtrl,
                    ),
                  ),
                  VeayosButton(
                    label: _busy ? 'Saving...' : 'Save Permit',
                    onPressed: (_busy || conn == VeayosConnectionState.offline)
                        ? null
                        : _addPermit,
                  ),
                ],
              ),
            ),
            const SizedBox(height: VeayosSpace.s4),
          ],
          VeayosSectionCard(
            title: 'Active Permits (${active.length})',
            child: active.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: VeayosSpace.s4,
                    ),
                    child: Center(
                      child: Text(
                        'No active permits recorded yet.',
                        style: VeayosTypography.bodySmall.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (final p in active)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${p.permitName} · ${p.permitNumber}',
                            style: VeayosTypography.bodyDefaultStrong.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            'Expires: ${p.expiresOn ?? 'No expiry set'}',
                            style: VeayosTypography.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          trailing: VeayosButton(
                            label: 'Remove',
                            size: VeayosButtonSize.sm,
                            variant: VeayosButtonVariant.secondary,
                            onPressed: _busy ? null : () => _removePermit(p),
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: VeayosSpace.s4),
          VeayosSectionCard(
            title: 'Removed Permits (Soft-Deleted)',
            child: removed.isEmpty
                ? Text(
                    'None removed.',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final r in removed)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: VeayosSpace.s2,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${r.permitName} · ${r.permitNumber}',
                                style: VeayosTypography.bodySmall.copyWith(
                                  color: c.textPrimary,
                                ),
                              ),
                              Text(
                                'Status: removed${r.expiresOn != null ? ' · Expired ${r.expiresOn}' : ''}',
                                style: VeayosTypography.caption.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: VeayosSpace.s4),
          VeayosSectionCard(
            title: 'Permit Change History',
            child: state.history.isEmpty
                ? Text(
                    'No permit changes yet.',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final h in state.history)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: VeayosSpace.s2,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                h.action,
                                style: VeayosTypography.bodySmall.copyWith(
                                  color: c.textPrimary,
                                ),
                              ),
                              Text(
                                h.timestamp,
                                style: VeayosTypography.dataSmall.copyWith(
                                  color: c.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Doctor `Login & Security` (`/my-settings/security`) matching screenshot `580eefd3`.
class LoginSecurityScreen extends ConsumerStatefulWidget {
  /// Creates a [LoginSecurityScreen].
  const LoginSecurityScreen({super.key});

  @override
  ConsumerState<LoginSecurityScreen> createState() =>
      _LoginSecurityScreenState();
}

class _LoginSecurityScreenState extends ConsumerState<LoginSecurityScreen> {
  final _currentPwdCtrl = TextEditingController();
  final _newPwdCtrl = TextEditingController();
  final _totpCtrl = TextEditingController();
  bool _savingPwd = false;
  bool _settingUpMfa = false;
  String? _totpSecret;
  String? _statusMsg;
  String? _errorMsg;

  @override
  void dispose() {
    _currentPwdCtrl.dispose();
    _newPwdCtrl.dispose();
    _totpCtrl.dispose();
    super.dispose();
  }

  Future<void> _updatePassword() async {
    final oldP = _currentPwdCtrl.text;
    final newP = _newPwdCtrl.text;
    if (oldP.isEmpty || newP.length < 12) {
      setState(
        () => _errorMsg =
            'Enter current password and a new password (12+ chars with upper/lower/num/symbol).',
      );
      return;
    }
    final repo = ref.read(authRepositoryProvider);
    if (repo is! SecurityAuthRepository) {
      setState(
        () => _errorMsg = 'Password update unavailable in this session mode.',
      );
      return;
    }
    setState(() {
      _savingPwd = true;
      _errorMsg = null;
      _statusMsg = null;
    });
    try {
      await (repo as SecurityAuthRepository).updatePassword(
        oldPassword: oldP,
        newPassword: newP,
      );
      _currentPwdCtrl.clear();
      _newPwdCtrl.clear();
      if (mounted) {
        setState(() => _statusMsg = 'Password updated in Cognito.');
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    } finally {
      if (mounted) setState(() => _savingPwd = false);
    }
  }

  Future<void> _startTotpSetup() async {
    final repo = ref.read(authRepositoryProvider);
    if (repo is! SecurityAuthRepository) {
      setState(() => _errorMsg = 'MFA setup requires live Cognito session.');
      return;
    }
    setState(() {
      _settingUpMfa = true;
      _errorMsg = null;
      _statusMsg = null;
    });
    try {
      final res = await (repo as SecurityAuthRepository).setupTotpMfa();
      if (mounted) {
        setState(() => _totpSecret = res.sharedSecret);
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    } finally {
      if (mounted) setState(() => _settingUpMfa = false);
    }
  }

  Future<void> _confirmTotp() async {
    final code = _totpCtrl.text.trim();
    if (code.length < 6) {
      setState(() => _errorMsg = 'Enter the 6-digit authenticator code.');
      return;
    }
    final repo = ref.read(authRepositoryProvider);
    if (repo is! SecurityAuthRepository) return;
    setState(() {
      _settingUpMfa = true;
      _errorMsg = null;
    });
    try {
      await (repo as SecurityAuthRepository).verifyTotpMfa(code);
      _totpCtrl.clear();
      if (mounted) {
        setState(() {
          _totpSecret = null;
          _statusMsg = 'Authenticator App MFA (TOTP) activated.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    } finally {
      if (mounted) setState(() => _settingUpMfa = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final session = ref.watch(authControllerProvider).valueOrNull;
    final role = session?.role;
    if (role != ClinicRole.doctor) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Doctor access only',
          message:
              'Login & Security settings are restricted to the clinic Doctor.',
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Login & Security',
            style: VeayosTypography.headingH2.copyWith(color: c.textPrimary),
          ),
          Text(
            'Signed in as ${_maskEmail(session?.email ?? '')} · 15-minute idle lock active',
            style: VeayosTypography.caption.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: VeayosSpace.s4),
          if (_statusMsg != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.success,
              title: 'Security updated',
              message: _statusMsg!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (_errorMsg != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Security action failed',
              message: _errorMsg!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          VeayosSectionCard(
            title: 'Change Password',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                VeayosField(
                  label: 'Current password',
                  obscureText: true,
                  controller: _currentPwdCtrl,
                ),
                const SizedBox(height: VeayosSpace.s3),
                VeayosField(
                  label: 'New password (12+ chars, upper/lower/num/symbol)',
                  obscureText: true,
                  controller: _newPwdCtrl,
                ),
                const SizedBox(height: VeayosSpace.s3),
                VeayosButton(
                  label: _savingPwd ? 'Updating...' : 'Update password',
                  onPressed: _savingPwd ? null : _updatePassword,
                ),
              ],
            ),
          ),
          const SizedBox(height: VeayosSpace.s4),
          VeayosSectionCard(
            title: 'Authenticator App MFA (TOTP)',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_totpSecret == null)
                  VeayosButton(
                    label: _settingUpMfa
                        ? 'Preparing...'
                        : 'Set up Authenticator MFA',
                    icon: Icons.security_outlined,
                    variant: VeayosButtonVariant.secondary,
                    onPressed: _settingUpMfa ? null : _startTotpSetup,
                  )
                else ...[
                  Text(
                    'Add this secret key in Google Authenticator / Authy:',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s2),
                  SelectableText(
                    _totpSecret!,
                    style: VeayosTypography.dataSmall.copyWith(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      SizedBox(
                        width: 180,
                        child: VeayosField(
                          label: '6-digit TOTP code',
                          isNumeric: true,
                          controller: _totpCtrl,
                        ),
                      ),
                      const SizedBox(width: VeayosSpace.s3),
                      VeayosButton(
                        label: 'Verify & Enable MFA',
                        onPressed: _settingUpMfa ? null : _confirmTotp,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
