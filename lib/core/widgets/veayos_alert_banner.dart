// File: lib/core/widgets/veayos_alert_banner.dart
// Purpose: Clinical and operational AlertBanner with 4 severity levels.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';

/// Severity levels for [VeayosAlertBanner].
enum VeayosAlertSeverity {
  /// Allergy or contraindication — carries a 3px left rule and never auto-dismisses.
  critical,

  /// Caution or expiry warning.
  warning,

  /// Success confirmation.
  success,

  /// Informational notice.
  info,
}

/// Persistent alert banner bound to VEAYOS status tokens.
class VeayosAlertBanner extends StatelessWidget {
  /// Creates a [VeayosAlertBanner].
  const VeayosAlertBanner({
    super.key,
    required this.severity,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final VeayosAlertSeverity severity;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;

    final (Color bg, Color fg, Color border) = switch (severity) {
      VeayosAlertSeverity.critical => (
        c.statusCriticalBg,
        c.textCritical,
        c.borderCritical,
      ),
      VeayosAlertSeverity.warning => (
        c.statusWarningBg,
        c.textWarning,
        c.textWarning,
      ),
      VeayosAlertSeverity.success => (
        c.statusSuccessBg,
        c.textSuccess,
        c.textSuccess,
      ),
      VeayosAlertSeverity.info => (c.statusInfoBg, c.textBrand, c.borderFocus),
    };

    return ClipRRect(
      borderRadius: const BorderRadius.only(
        topRight: Radius.circular(VeayosRadius.lg),
        bottomRight: Radius.circular(VeayosRadius.lg),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          border: Border(
            left: BorderSide(color: border, width: VeayosStroke.aiRule),
            top: BorderSide(color: border, width: VeayosStroke.hairline),
            right: BorderSide(color: border, width: VeayosStroke.hairline),
            bottom: BorderSide(color: border, width: VeayosStroke.hairline),
          ),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: VeayosSpace.s4,
          vertical: VeayosSpace.s3,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: VeayosSpace.s2,
              height: VeayosSpace.s2,
              margin: const EdgeInsets.only(top: VeayosSpace.s1),
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: VeayosSpace.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: VeayosTypography.bodySmall.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s1),
                  Text(
                    message,
                    style: VeayosTypography.label.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(width: VeayosSpace.s3),
              TextButton(
                onPressed: onAction,
                child: Text(
                  actionLabel!,
                  style: VeayosTypography.label.copyWith(color: fg),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
