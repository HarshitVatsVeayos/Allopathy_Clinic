// File: lib/core/preview/component_preview_screen.dart
// Purpose: Design-system preview screen displaying every component state in light and dark mode.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';
import 'component_preview_sections.dart';

/// Preview screen showing every state of the VEAYOS design-system components.
class ComponentPreviewScreen extends StatelessWidget {
  /// Creates a [ComponentPreviewScreen].
  const ComponentPreviewScreen({
    super.key,
    required this.isDarkMode,
    required this.onToggleTheme,
  });

  final bool isDarkMode;
  final ValueChanged<bool> onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(VeayosSize.topbar),
        child: Container(
          height: VeayosSize.topbar,
          padding: const EdgeInsets.symmetric(horizontal: VeayosSpace.s6),
          decoration: BoxDecoration(
            color: c.surfaceDefault,
            border: Border(
              bottom: BorderSide(
                color: c.borderDefault,
                width: VeayosStroke.hairline,
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'VEAYOS Allopathy ClinicalOS · Component Preview',
                  style: VeayosTypography.headingH4.copyWith(
                    color: c.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: VeayosSpace.s3),
              Text(
                isDarkMode ? 'Dark theme' : 'Light theme',
                style: VeayosTypography.label.copyWith(color: c.textSecondary),
              ),
              const SizedBox(width: VeayosSpace.s2),
              Switch(value: isDarkMode, onChanged: onToggleTheme),
            ],
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(VeayosSpace.s6),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                buildControlsPreviewSection(context),
                const SizedBox(height: VeayosSpace.s4),
                buildClinicalPreviewSection(context),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
