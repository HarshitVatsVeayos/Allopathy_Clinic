// File: lib/features/auth/presentation/login_screen.dart
// Purpose: S1 Cognito email + password login screen with loading, error, and offline states.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../../../core/network/connectivity_provider.dart';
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
    if (raw is NewPasswordRequiredException) {
      return '';
    }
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
    // Why: Prevent empty network calls and give clear inline feedback before Cognito sign-in.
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
    final isLoading = authState.isLoading;
    final isChallenge =
        _needsNewPassword || authState.error is NewPasswordRequiredException;
    final rawError = authState.hasError
        ? _formatSignInError(authState.error)
        : '';
    final serverError = rawError.isEmpty ? null : rawError;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(VeayosSpace.s6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: VeayosSectionCard(
              title: 'VEAYOS Allopathy ClinicalOS',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!isChallenge) ...[
                    Text(
                      'Staff Sign In',
                      style: VeayosTypography.headingH3.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: VeayosSpace.s1),
                    Text(
                      'Use your clinic email and password.',
                      style: VeayosTypography.bodySmall.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: VeayosSpace.s4),
                    if (conn == VeayosConnectionState.offline) ...[
                      const VeayosConnectionBar(
                        state: VeayosConnectionState.offline,
                      ),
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
                      label: 'Email',
                      hint: 'doctor@clinic-a.veayos.test',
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
                        tooltip: _obscurePassword
                            ? 'Show password'
                            : 'Hide password',
                        iconSize: VeayosSize.iconSm,
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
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
                      onPressed:
                          (isLoading || conn == VeayosConnectionState.offline)
                          ? null
                          : _submit,
                    ),
                  ] else ...[
                    Text(
                      'Set Permanent Password',
                      style: VeayosTypography.headingH3.copyWith(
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
                      onPressed:
                          (isLoading || conn == VeayosConnectionState.offline)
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
          ),
        ),
      ),
    );
  }
}
