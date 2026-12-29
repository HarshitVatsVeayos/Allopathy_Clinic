// File: lib/features/consultation/presentation/consultation_commit_bar.dart
// Purpose: 68px commit bar showing real sync state, Discard, Save draft, and Sign & print.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/consultation_models.dart';

/// Persistent bottom commit bar for the Consultation workspace.
/// Teal accent is used ONLY for `Sign & print`.
class ConsultationCommitBar extends StatelessWidget {
  /// Creates a [ConsultationCommitBar].
  const ConsultationCommitBar({
    super.key,
    required this.syncStatus,
    required this.updatedAtIso,
    required this.isSigned,
    required this.onDiscard,
    required this.onSaveDraft,
    required this.onSignAndPrint,
  });

  final ConsultationSyncStatus syncStatus;
  final String updatedAtIso;
  final bool isSigned;
  final VoidCallback onDiscard;
  final VoidCallback onSaveDraft;
  final VoidCallback onSignAndPrint;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final time = updatedAtIso.length >= 16
        ? updatedAtIso.substring(11, 16)
        : 'now';

    final (Color dotColor, String statusText) = switch (syncStatus) {
      ConsultationSyncStatus.synced => (
        c.textSuccess,
        isSigned ? 'Signed & locked · synced' : 'Draft saved $time · synced',
      ),
      ConsultationSyncStatus.savedLocallyQueued => (
        c.textWarning,
        'Draft saved locally (encrypted) $time · queued for sync',
      ),
      ConsultationSyncStatus.syncing => (
        c.stateSyncFg,
        'Syncing encrypted draft...',
      ),
      ConsultationSyncStatus.syncError => (
        c.textCritical,
        'Saved locally (encrypted) · sync retry pending',
      ),
    };

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: VeayosSize.topbar + 4),
      padding: const EdgeInsets.symmetric(
        horizontal: VeayosSpace.s5,
        vertical: VeayosSpace.s2,
      ),
      decoration: BoxDecoration(
        color: c.surfaceDefault,
        border: Border(
          top: BorderSide(color: c.borderDefault, width: VeayosStroke.hairline),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final statusWidget = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: VeayosSpace.s2,
                height: VeayosSpace.s2,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: VeayosSpace.s2),
              Flexible(
                child: Text(
                  statusText,
                  style: VeayosTypography.label.copyWith(
                    color: c.textSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );

          final actionsWidget = Wrap(
            spacing: VeayosSpace.s2,
            runSpacing: VeayosSpace.s2,
            children: [
              VeayosButton(
                label: 'Discard',
                variant: VeayosButtonVariant.ghost,
                onPressed: isSigned ? null : onDiscard,
              ),
              VeayosButton(
                label: 'Save draft',
                variant: VeayosButtonVariant.secondary,
                onPressed: isSigned ? null : onSaveDraft,
              ),
              VeayosButton(
                label: isSigned ? 'Signed' : 'Sign & print',
                variant: VeayosButtonVariant.accent,
                shortcutHint: isSigned ? null : '⏎',
                onPressed: isSigned ? null : onSignAndPrint,
              ),
            ],
          );

          if (constraints.maxWidth < 640) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                statusWidget,
                const SizedBox(height: VeayosSpace.s2),
                Align(alignment: Alignment.centerRight, child: actionsWidget),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: statusWidget),
              const SizedBox(width: VeayosSpace.s3),
              actionsWidget,
            ],
          );
        },
      ),
    );
  }
}
