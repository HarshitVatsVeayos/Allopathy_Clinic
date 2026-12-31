// File: lib/features/auth/presentation/login_screen.dart
// Purpose: S1 Split-panel Clinic Sign-In matching uploaded Derma reference tailored for VEAYOS Allopathy ClinicalOS.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../../core/network/connectivity_provider.dart';
import '../../../core/router/app_shell.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../data/auth_repository.dart';

/// Login screen (`S1`) for VEAYOS Allopathy ClinicalOS.
class LoginScreen extends ConsumerStatefulWidget {
  /// Creates a [LoginScreen].
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  String _email = '';
  String _password = '';
  String _newPassword = '';
  String _confirmPassword = '';
  String? _validationError;
  bool _needsNewPassword = false;

  bool _obscurePassword = true;
  bool _obscureNewPassword = true;

  String _formatSignInError(Object? raw) {
    if (raw == null) return '';
    if (raw is NewPasswordRequiredException) return '';
    final text = raw.toString();
    if (text.contains('Incorrect username or password') ||
        text.contains('NotAuthorized')) {
      return 'Incorrect email or password.';
    }
    if (text.contains('UserNotFound')) {
      return 'No staff account found for this email.';
    }
    if (text.contains('InvalidPassword')) {
      return 'Password must be at least 8 characters with uppercase, lowercase, number, and symbol.';
    }
    if (text.contains('Network') || text.contains('SocketException')) {
      return 'Network unavailable. Check your internet connection and try again.';
    }
    final match = RegExp(r'"message":\s*"([^"]+)"').firstMatch(text);
    return match?.group(1) ?? text;
  }

  Future<void> _submit() async {
    if (_email.trim().isEmpty || _password.isEmpty) {
      setState(() => _validationError = 'Enter both email and password.');
      return;
    }
    setState(() => _validationError = null);
    await ref
        .read(authControllerProvider.notifier)
        .signIn(email: _email, password: _password);
    if (!mounted) return;
    final authErr = ref.read(authControllerProvider).error;
    if (authErr is NewPasswordRequiredException) {
      setState(() {
        _needsNewPassword = true;
        _newPassword = '';
        _confirmPassword = '';
      });
    }
  }

  Future<void> _submitNewPassword() async {
    if (_newPassword.length < 8) {
      setState(
        () => _validationError =
            'New password must be at least 8 characters long.',
      );
      return;
    }
    if (_newPassword != _confirmPassword) {
      setState(
        () => _validationError = 'New password and confirmation do not match.',
      );
      return;
    }
    setState(() => _validationError = null);
    await ref
        .read(authControllerProvider.notifier)
        .completeNewPassword(_newPassword);
  }

  Future<void> _cancelNewPassword() async {
    await ref.read(authControllerProvider.notifier).signOut();
    if (!mounted) return;
    setState(() {
      _needsNewPassword = false;
      _newPassword = '';
      _confirmPassword = '';
      _validationError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final authState = ref.watch(authControllerProvider);
    final conn = ref.watch(connectivityProvider);
    final isDark = ref.watch(isDarkModeProvider);
    final isLoading = authState.isLoading;
    final isChallenge =
        _needsNewPassword || authState.error is NewPasswordRequiredException;
    final rawError = authState.hasError
        ? _formatSignInError(authState.error)
        : '';
    final serverError = rawError.isEmpty ? null : rawError;
    final isWide = MediaQuery.sizeOf(context).width >= 880;

    final authFormCard = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: VeayosSectionCard(
        title: isChallenge ? 'Account Activation' : 'VEAYOS ClinicalOS',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isChallenge) ...[
              Text(
                'Staff Sign In',
                style: VeayosTypography.headingH2.copyWith(
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: VeayosSpace.s1),
              Text(
                'Sign in to your clinic with your registered email and password.',
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: VeayosSpace.s4),
              if (conn == VeayosConnectionState.offline) ...[
                const VeayosConnectionBar(state: VeayosConnectionState.offline),
                const SizedBox(height: VeayosSpace.s3),
              ],
              if (_validationError != null || serverError != null) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.critical,
                  title: 'Sign in failed',
                  message: _validationError ?? serverError!,
                ),
                const SizedBox(height: VeayosSpace.s3),
              ],
              VeayosField(
                label: 'Staff email',
                hint: 'doctor@clinic.in',
                value: _email,
                onChanged: (v) => _email = v,
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: VeayosSpace.s3),
              VeayosField(
                label: 'Password',
                hint: 'Enter password',
                value: _password,
                obscureText: _obscurePassword,
                suffix: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  iconSize: VeayosSize.iconSm,
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: c.textTertiary,
                  ),
                ),
                onChanged: (v) => _password = v,
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: VeayosSpace.s5),
              VeayosButton(
                label: isLoading ? 'Signing in...' : 'Sign In',
                size: VeayosButtonSize.lg,
                onPressed: (isLoading || conn == VeayosConnectionState.offline)
                    ? null
                    : _submit,
              ),
              const SizedBox(height: VeayosSpace.s3),
              Text(
                'Web · Windows · macOS · Android · Role-isolated workspace',
                textAlign: TextAlign.center,
                style: VeayosTypography.caption.copyWith(color: c.textAccent),
              ),
            ] else ...[
              Text(
                'Set Permanent Password',
                style: VeayosTypography.headingH2.copyWith(
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: VeayosSpace.s2),
              const VeayosAlertBanner(
                severity: VeayosAlertSeverity.info,
                title: 'First-time sign-in verification',
                message:
                    'Replace the temporary password from your email with a permanent password.',
              ),
              const SizedBox(height: VeayosSpace.s3),
              if (_validationError != null || serverError != null) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.critical,
                  title: 'Password update failed',
                  message: _validationError ?? serverError!,
                ),
                const SizedBox(height: VeayosSpace.s3),
              ],
              VeayosField(
                label: 'New Password (min 8 chars)',
                hint: 'Upper, lower, digit, symbol',
                value: _newPassword,
                obscureText: _obscureNewPassword,
                suffix: IconButton(
                  tooltip: _obscureNewPassword
                      ? 'Show password'
                      : 'Hide password',
                  iconSize: VeayosSize.iconSm,
                  onPressed: () => setState(
                    () => _obscureNewPassword = !_obscureNewPassword,
                  ),
                  icon: Icon(
                    _obscureNewPassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: c.textTertiary,
                  ),
                ),
                onChanged: (v) => _newPassword = v,
                onSubmitted: (_) => _submitNewPassword(),
              ),
              const SizedBox(height: VeayosSpace.s3),
              VeayosField(
                label: 'Confirm New Password',
                hint: 'Re-enter new password',
                value: _confirmPassword,
                obscureText: _obscureNewPassword,
                onChanged: (v) => _confirmPassword = v,
                onSubmitted: (_) => _submitNewPassword(),
              ),
              const SizedBox(height: VeayosSpace.s5),
              VeayosButton(
                label: isLoading
                    ? 'Updating password...'
                    : 'Set Password & Continue',
                size: VeayosButtonSize.lg,
                onPressed: (isLoading || conn == VeayosConnectionState.offline)
                    ? null
                    : _submitNewPassword,
              ),
              const SizedBox(height: VeayosSpace.s2),
              TextButton(
                onPressed: isLoading ? null : _cancelNewPassword,
                child: const Text('Back to Sign In'),
              ),
            ],
          ],
        ),
      ),
    );

    final heroPanel = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0A4B94), Color(0xFF0E7490), Color(0xFF0B7A73)],
        ),
      ),
      padding: EdgeInsets.all(isWide ? 48 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(VeayosRadius.md),
                ),
                alignment: Alignment.center,
                child: const Text(
                  'V',
                  style: TextStyle(
                    color: Color(0xFF0A4B94),
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
              const SizedBox(width: VeayosSpace.s3),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.28),
                    ),
                  ),
                  child: const Text(
                    'VEAYOS ALLOPATHY CLINICALOS',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isWide) const SizedBox(height: VeayosSpace.s4),
              const Text(
                'Precision Allopathy,\nFrom Intake to Follow-up',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: VeayosSpace.s3),
              Text(
                'One clinical workspace for OPD queue management, structured & auto-saved prescriptions, lab reports, billing, and A4 clinic letterhead printing.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.88),
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: VeayosSpace.s5),
              const _LoginFeatureTile(
                icon: Icons.medical_services_outlined,
                title: 'Queue & Structured Consultation',
                subtitle:
                    'Step-by-step clinical chart, ICD-10 search, allergy alerts & auto-saved clinic medicines.',
              ),
              const SizedBox(height: VeayosSpace.s3),
              const _LoginFeatureTile(
                icon: Icons.biotech_outlined,
                title: 'Lab Reports, Photos & Partner Imports',
                subtitle:
                    'Private S3 report uploads, reference range trend tracking & external CSV/JSON import.',
              ),
              const SizedBox(height: VeayosSpace.s3),
              const _LoginFeatureTile(
                icon: Icons.receipt_long_outlined,
                title: 'Clinic-Isolated Billing & A4 Print',
                subtitle:
                    'GST-ready invoices, immutable Rx versions & approved clinic letterhead printing.',
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: VeayosSpace.s4),
            child: Row(
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  size: 16,
                  color: Colors.white.withValues(alpha: 0.85),
                ),
                const SizedBox(width: VeayosSpace.s2),
                Expanded(
                  child: Text(
                    'Role-isolated workspace · Encrypted clinic records',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (!isWide) {
      return Scaffold(
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heroPanel,
              Padding(
                padding: const EdgeInsets.all(VeayosSpace.s4),
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: ActionChip(
                        avatar: Icon(
                          isDark ? Icons.dark_mode : Icons.light_mode,
                          size: 16,
                        ),
                        label: Text(isDark ? 'Dark' : 'Light'),
                        onPressed: () =>
                            ref.read(isDarkModeProvider.notifier).state =
                                !isDark,
                      ),
                    ),
                    const SizedBox(height: VeayosSpace.s2),
                    authFormCard,
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 5, child: heroPanel),
          Expanded(
            flex: 5,
            child: Container(
              color: c.surfaceCanvas,
              padding: const EdgeInsets.all(VeayosSpace.s6),
              child: Stack(
                children: [
                  Align(
                    alignment: Alignment.topRight,
                    child: ActionChip(
                      avatar: Icon(
                        isDark ? Icons.dark_mode : Icons.light_mode,
                        size: 16,
                      ),
                      label: Text(isDark ? 'Dark' : 'Light'),
                      onPressed: () =>
                          ref.read(isDarkModeProvider.notifier).state = !isDark,
                    ),
                  ),
                  Center(child: SingleChildScrollView(child: authFormCard)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginFeatureTile extends StatelessWidget {
  const _LoginFeatureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.white, size: 20),
          const SizedBox(width: VeayosSpace.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.8),
                    fontSize: 12,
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
