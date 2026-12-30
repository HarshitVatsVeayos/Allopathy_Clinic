// File: lib/features/preventive_care/presentation/chronic_overdue_panel.dart
// Purpose: Clinic-wide overdue Diabetes and BP review list sorted by days overdue.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/preventive_models.dart';

/// Displays overdue and upcoming Diabetes/BP follow-up plans across the clinic.
class ChronicOverduePanel extends StatelessWidget {
  /// Creates a [ChronicOverduePanel].
  const ChronicOverduePanel({
    super.key,
    required this.items,
    required this.programFilter,
    required this.dueFilter,
    required this.onProgramChanged,
    required this.onDueFilterChanged,
    required this.onSelectPatient,
  });

  final List<ChronicOverdueItemModel> items;
  final String programFilter;
  final String dueFilter;
  final ValueChanged<String> onProgramChanged;
  final ValueChanged<String> onDueFilterChanged;
  final ValueChanged<String> onSelectPatient;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: VeayosSpace.s2,
          runSpacing: VeayosSpace.s2,
          children: [
            for (final f in [
              ('Overdue', 'Overdue'),
              ('DueSoon', 'Due <=7d'),
              ('All', 'All Active'),
            ])
              ChoiceChip(
                label: Text(f.$2),
                selected: dueFilter == f.$1,
                onSelected: (_) => onDueFilterChanged(f.$1),
              ),
            const SizedBox(width: VeayosSpace.s3),
            for (final pg in ['All', 'Diabetes', 'BP'])
              FilterChip(
                label: Text(pg == 'All' ? 'All Programs' : pg),
                selected: programFilter == pg,
                onSelected: (_) => onProgramChanged(pg),
              ),
          ],
        ),
        const SizedBox(height: VeayosSpace.s3),
        VeayosSectionCard(
          title: 'Diabetes & BP Follow-Up Queue (${items.length})',
          state: items.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage:
              'No Diabetes or BP follow-ups match the selected filter.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final it in items)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: VeayosSpace.s2),
                  padding: const EdgeInsets.all(VeayosSpace.s3),
                  decoration: BoxDecoration(
                    color: it.isOverdue ? c.statusCriticalBg : c.surfaceSunken,
                    borderRadius: BorderRadius.circular(VeayosRadius.md),
                    border: Border.all(
                      color: it.isOverdue ? c.borderCritical : c.borderDefault,
                      width: VeayosStroke.hairline,
                    ),
                  ),
                  child: Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s2,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: VeayosSpace.s2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${it.patientName} (${it.patientUhid})',
                                style: VeayosTypography.headingH4.copyWith(
                                  color: c.textPrimary,
                                ),
                              ),
                              VeayosChip(
                                label: it.program,
                                tone: VeayosChipTone.brand,
                              ),
                              VeayosChip(
                                label: it.isOverdue
                                    ? 'Overdue ${it.daysOverdue}d'
                                    : it.dueBucket,
                                tone: it.isOverdue
                                    ? VeayosChipTone.critical
                                    : VeayosChipTone.warning,
                              ),
                            ],
                          ),
                          const SizedBox(height: VeayosSpace.s1),
                          Text(
                            'Next review: ${it.nextReviewDate} · Ph: ${it.patientPhoneMasked}'
                            '${it.latestBp != null ? ' · Last BP: ${it.latestBp}' : ''}'
                            '${it.latestSugar != null ? ' · Last Sugar: ${it.latestSugar}' : ''}',
                            style: VeayosTypography.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      VeayosButton(
                        label: 'Open Follow-Up',
                        size: VeayosButtonSize.sm,
                        variant: VeayosButtonVariant.secondary,
                        onPressed: () => onSelectPatient(it.patientId),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
