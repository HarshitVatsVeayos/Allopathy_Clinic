// File: lib/core/widgets/veayos_token_card.dart
// Purpose: OPD queue TokenCard with 4 lifecycle states and tabular token numbers.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';

/// Lifecycle states for an OPD queue token.
enum VeayosTokenStatus {
  /// Waiting in queue.
  waiting,

  /// Currently in consultation.
  inConsult,

  /// Consultation completed.
  done,

  /// Patient did not show up.
  noshow,
}

/// Queue token card shared by the reception board and doctor queue list.
class VeayosTokenCard extends StatelessWidget {
  /// Creates a [VeayosTokenCard].
  const VeayosTokenCard({
    super.key,
    required this.tokenNumber,
    required this.patientName,
    required this.uhid,
    required this.status,
    this.subtitle,
    this.onTap,
  });

  final String tokenNumber;
  final String patientName;
  final String uhid;
  final VeayosTokenStatus status;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;

    final (Color bg, Color fg, String label) = switch (status) {
      VeayosTokenStatus.waiting => (
        c.queueWaitingBg,
        c.queueWaitingFg,
        'Waiting',
      ),
      VeayosTokenStatus.inConsult => (
        c.queueInConsultBg,
        c.queueInConsultFg,
        'In Consult',
      ),
      VeayosTokenStatus.done => (c.queueDoneBg, c.queueDoneFg, 'Done'),
      VeayosTokenStatus.noshow => (c.queueNoshowBg, c.queueNoshowFg, 'No-Show'),
    };

    return Material(
      color: c.surfaceDefault,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        side: BorderSide(color: c.borderDefault, width: VeayosStroke.hairline),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        child: Padding(
          padding: const EdgeInsets.all(VeayosSpace.s3),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: VeayosSpace.s3,
                  vertical: VeayosSpace.s2,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(VeayosRadius.md),
                ),
                child: Text(
                  tokenNumber,
                  style: VeayosTypography.dataDefault.copyWith(color: fg),
                ),
              ),
              const SizedBox(width: VeayosSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      patientName,
                      style: VeayosTypography.bodyDefaultStrong.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: VeayosSpace.s1),
                    Text(
                      subtitle != null ? '$uhid · $subtitle' : uhid,
                      style: VeayosTypography.dataSmall.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: VeayosSpace.s3,
                  vertical: VeayosSpace.s1,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(VeayosRadius.pill),
                ),
                child: Text(
                  label,
                  style: VeayosTypography.label.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
