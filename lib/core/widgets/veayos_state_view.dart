// File: lib/core/widgets/veayos_state_view.dart
// Purpose: Shared loading, empty, error, and offline state view for all feature screens.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';
import 'veayos_alert_banner.dart';
import 'veayos_button.dart';
import 'veayos_connection_bar.dart';

/// Displays consistent loading, offline, error, and empty states on feature screens.
class VeayosStateView extends StatelessWidget {
  /// Creates a [VeayosStateView].
  const VeayosStateView({
    super.key,
    required this.isLoading,
    required this.isEmpty,
    required this.connectionState,
    required this.emptyTitle,
    required this.emptyMessage,
    required this.child,
    this.errorMessage,
    this.onRetry,
  });

  final bool isLoading;
  final bool isEmpty;
  final VeayosConnectionState connectionState;
  final String emptyTitle;
  final String emptyMessage;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;

    if (isLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(VeayosSpace.s8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: c.actionPrimary),
              const SizedBox(height: VeayosSpace.s3),
              Text(
                'Loading records...',
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (connectionState == VeayosConnectionState.offline && isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(VeayosSpace.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const VeayosAlertBanner(
                severity: VeayosAlertSeverity.warning,
                title: 'Offline mode',
                message:
                    'Network connection is paused. Connect to load or sync clinic records.',
              ),
              if (onRetry != null) ...[
                const SizedBox(height: VeayosSpace.s4),
                VeayosButton(
                  label: 'Retry',
                  variant: VeayosButtonVariant.secondary,
                  onPressed: onRetry,
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(VeayosSpace.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              VeayosAlertBanner(
                severity: VeayosAlertSeverity.critical,
                title: 'Could not complete request',
                message: errorMessage!,
              ),
              if (onRetry != null) ...[
                const SizedBox(height: VeayosSpace.s4),
                VeayosButton(
                  label: 'Retry',
                  variant: VeayosButtonVariant.secondary,
                  onPressed: onRetry,
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(VeayosSpace.s8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                emptyTitle,
                style: VeayosTypography.headingH4.copyWith(
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: VeayosSpace.s2),
              Text(
                emptyMessage,
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return child;
  }
}
