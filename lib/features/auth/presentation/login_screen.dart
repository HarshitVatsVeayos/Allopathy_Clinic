// File: lib/features/auth/presentation/login_screen.dart
// Purpose: S1 Cognito email + password login screen with loading, error, and offline states.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  String? _validationError;

  bool _obscurePassword = true;

  String _formatSignInError(Object? raw) {
    if (raw == null) return '';
    final text = raw.toString();
    if (text.contains('Incorrect username or password') ||
        text.contains('NotAuthorized')) {
      return 'Incorrect email or password.';
    }
    if (text.contains('UserNotFound')) {
      return 'No staff account found for this email.';
    }
    if (text.contains('Network') || text.contains('SocketException')) {
      return 'Network unavailable. Check your internet connection and try again.';
    }
    final match = RegExp(r'"message":\s*"([^"]+)"').firstMatch(text);
    return match?.group(1) ?? text;
  }

  void _submit() {
    // Why: Prevent empty network calls and give clear inline feedback before Cognito sign-in.
    if (_email.trim().isEmpty || _password.isEmpty) {
      setState(() => _validationError = 'Enter both email and password.');
      return;
    }
    setState(() => _validationError = null);
    ref
        .read(authControllerProvider.notifier)
        .signIn(email: _email, password: _password);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final authState = ref.watch(authControllerProvider);
    final conn = ref.watch(connectivityProvider);
    final isLoading = authState.isLoading;
    final serverError = authState.hasError
        ? _formatSignInError(authState.error)
        : null;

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
                    onPressed:
                        (isLoading || conn == VeayosConnectionState.offline)
                        ? null
                        : _submit,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
