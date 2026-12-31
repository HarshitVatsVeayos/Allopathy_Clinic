// File: lib/core/widgets/veayos_section_card.dart
// Purpose: Container SectionCard with default, collapsed, empty, and offline-disabled states.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';

/// Display states for [VeayosSectionCard].
enum VeayosSectionState {
  /// Expanded card showing [child].
  normal,

  /// Collapsed card showing only the header.
  collapsed,

  /// Empty card showing [emptyMessage].
  empty,

  /// Disabled when offline, naming the paused capability.
  offlineDisabled,
}

/// Standard section container used across consultation and clinical screens.
class VeayosSectionCard extends StatelessWidget {
  /// Creates a [VeayosSectionCard].
  const VeayosSectionCard({
    super.key,
    required this.title,
    this.state = VeayosSectionState.normal,
    this.child,
    this.emptyMessage = 'Nothing recorded yet.',
    this.offlineReason = 'Paused while offline.',
    this.trailing,
    this.onToggleCollapse,
  });

  final String title;
  final VeayosSectionState state;
  final Widget? child;
  final String emptyMessage;
  final String offlineReason;
  final Widget? trailing;
  final VoidCallback? onToggleCollapse;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final isOffline = state == VeayosSectionState.offlineDisabled;

    return Container(
      decoration: BoxDecoration(
        color: isOffline ? c.surfaceDisabled : c.surfaceDefault,
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        border: Border.all(
          color: c.borderDefault,
          width: VeayosStroke.hairline,
        ),
      ),
      padding: const EdgeInsets.all(VeayosSpace.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (trailing == null && onToggleCollapse == null) {
                return Row(
                  children: [
                    Flexible(
                      child: Text(
                        title.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VeayosTypography.labelAllcaps.copyWith(
                          color: isOffline ? c.textDisabled : c.textAccent,
                        ),
                      ),
                    ),
                    const SizedBox(width: VeayosSpace.s3),
                    Expanded(
                      child: Divider(
                        height: VeayosStroke.hairline,
                        color: c.borderDefault,
                      ),
                    ),
                  ],
                );
              }
              final titleRow = Row(
                children: [
                  Expanded(
                    child: Text(
                      title.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VeayosTypography.labelAllcaps.copyWith(
                        color: isOffline ? c.textDisabled : c.textAccent,
                      ),
                    ),
                  ),
                  if (constraints.maxWidth >= 500 && trailing != null) ...[
                    const SizedBox(width: VeayosSpace.s3),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * 0.48,
                      ),
                      child: trailing!,
                    ),
                  ],
                  if (onToggleCollapse != null)
                    IconButton(
                      onPressed: onToggleCollapse,
                      iconSize: VeayosSize.iconSm,
                      color: c.textSecondary,
                      icon: Icon(
                        state == VeayosSectionState.collapsed
                            ? Icons.expand_more
                            : Icons.expand_less,
                      ),
                    ),
                ],
              );
              if (constraints.maxWidth < 500 && trailing != null) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleRow,
                    const SizedBox(height: VeayosSpace.s2),
                    trailing!,
                  ],
                );
              }
              return titleRow;
            },
          ),
          if (state == VeayosSectionState.normal && child != null) ...[
            const SizedBox(height: VeayosSpace.s3),
            child!,
          ] else if (state == VeayosSectionState.empty) ...[
            const SizedBox(height: VeayosSpace.s3),
            Text(
              emptyMessage,
              style: VeayosTypography.bodySmall.copyWith(color: c.textTertiary),
            ),
          ] else if (isOffline) ...[
            const SizedBox(height: VeayosSpace.s3),
            Text(
              offlineReason,
              style: VeayosTypography.bodySmall.copyWith(color: c.textDisabled),
            ),
          ],
        ],
      ),
    );
  }
}
