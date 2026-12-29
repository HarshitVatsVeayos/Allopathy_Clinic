// File: lib/features/consultation/presentation/consultation_rx_section.dart
// Purpose: Clean grid Prescription composer with TEST Medicine Master, favourites, templates, and Allergy warning confirmation.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../patients/domain/patient_models.dart';
import '../data/allergy_checker.dart';
import '../data/medicine_master.dart';
import '../domain/consultation_models.dart';

/// Prescription composer with Medicine Master search, doctor favourites, templates, and allergy warning confirmation.
/// Never displays that a medicine or combination is safe.
class ConsultationRxSection extends StatefulWidget {
  /// Creates a [ConsultationRxSection].
  const ConsultationRxSection({
    super.key,
    required this.draft,
    required this.allergies,
    required this.medicines,
    required this.favouriteIds,
    required this.templates,
    required this.onDraftChanged,
    required this.onToggleFavourite,
    required this.onApplyTemplate,
    required this.onSaveTemplate,
  });

  final ConsultationDraft draft;
  final List<AllergyModel> allergies;
  final List<MedicineMasterItem> medicines;
  final Set<String> favouriteIds;
  final List<PrescriptionTemplateModel> templates;
  final ValueChanged<ConsultationDraft> onDraftChanged;
  final ValueChanged<String> onToggleFavourite;
  final ValueChanged<PrescriptionTemplateModel> onApplyTemplate;
  final ValueChanged<String> onSaveTemplate;

  @override
  State<ConsultationRxSection> createState() => _ConsultationRxSectionState();
}

class _ConsultationRxSectionState extends State<ConsultationRxSection> {
  final _searchCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _strengthCtrl = TextEditingController();
  final _formCtrl = TextEditingController(text: 'Tablet');
  final _doseCtrl = TextEditingController();
  final _routeCtrl = TextEditingController(text: 'Oral');
  final _freqCtrl = TextEditingController(text: '1-0-1');
  final _mealCtrl = TextEditingController(text: 'After food');
  final _daysCtrl = TextEditingController(text: '5');
  final _qtyCtrl = TextEditingController(text: '10');
  final _notesCtrl = TextEditingController();

  MedicineMasterItem? _selectedMaster;
  bool _favouritesOnly = false;
  String _templateName = '';

  @override
  void dispose() {
    for (final ctrl in [
      _searchCtrl,
      _nameCtrl,
      _strengthCtrl,
      _formCtrl,
      _doseCtrl,
      _routeCtrl,
      _freqCtrl,
      _mealCtrl,
      _daysCtrl,
      _qtyCtrl,
      _notesCtrl,
    ]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _selectMaster(MedicineMasterItem item) {
    setState(() {
      _selectedMaster = item;
      _nameCtrl.text = item.brandName;
      _strengthCtrl.text = item.strength;
      _formCtrl.text = item.form;
      _doseCtrl.text = item.strength;
      _routeCtrl.text = item.defaultRoute;
    });
  }

  void _addLine() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final matchesMaster =
        _selectedMaster != null &&
        _selectedMaster!.brandName.trim().toLowerCase() == name.toLowerCase();
    final days = int.tryParse(_daysCtrl.text.trim()) ?? 5;
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 10;

    final line = DraftRxLine(
      medicineId: matchesMaster
          ? _selectedMaster!.id
          : 'custom-${DateTime.now().millisecondsSinceEpoch}',
      medicineName: name,
      genericName: matchesMaster ? _selectedMaster!.genericName : name,
      drugClass: matchesMaster ? _selectedMaster!.drugClass : '',
      strength: _strengthCtrl.text.trim(),
      form: _formCtrl.text.trim().isEmpty ? 'Tablet' : _formCtrl.text.trim(),
      dose: _doseCtrl.text.trim().isEmpty
          ? _strengthCtrl.text.trim()
          : _doseCtrl.text.trim(),
      route: _routeCtrl.text.trim().isEmpty ? 'Oral' : _routeCtrl.text.trim(),
      frequency: _freqCtrl.text.trim().isEmpty
          ? '1-0-1'
          : _freqCtrl.text.trim(),
      mealTiming: _mealCtrl.text.trim().isEmpty
          ? 'After food'
          : _mealCtrl.text.trim(),
      durationDays: days > 0 ? days : 5,
      quantity: qty > 0 ? qty : 10,
      instructions: _notesCtrl.text.trim(),
    );

    widget.onDraftChanged(
      widget.draft.copyWith(rxLines: [...widget.draft.rxLines, line]),
    );
    _nameCtrl.clear();
    _strengthCtrl.clear();
    _doseCtrl.clear();
    _notesCtrl.clear();
    setState(() => _selectedMaster = null);
  }

  Widget _gridRow(double maxWidth, List<(int flex, Widget child)> cells) {
    if (maxWidth < 560) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            cells[i].$2,
            if (i < cells.length - 1) const SizedBox(height: VeayosSpace.s2),
          ],
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          Expanded(flex: cells[i].$1, child: cells[i].$2),
          if (i < cells.length - 1) const SizedBox(width: VeayosSpace.s3),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final c = context.veayosColors;
    final matches = searchMedicineMaster(
      items: widget.medicines,
      query: _searchCtrl.text,
      favouriteIds: widget.favouriteIds,
      favouritesOnly: _favouritesOnly,
    );
    // Why: Warn the doctor immediately when prescribed lines match any recorded allergy/class.
    final allergyWarnings = AllergyChecker.findMatches(
      allergies: widget.allergies,
      lines: d.rxLines,
    );

    return VeayosSectionCard(
      title: 'Prescription Draft (${d.rxLines.length})',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (allergyWarnings.isNotEmpty) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.critical,
                  title: 'Allergy warning — doctor confirmation required',
                  message: allergyWarnings.join('\n'),
                ),
                const SizedBox(height: VeayosSpace.s3),
                VeayosField(
                  label: 'Allergy override confirmation (Required to sign)',
                  value: d.allergyOverrideReason,
                  hint: 'Enter clinical reason confirming override',
                  state: d.allergyOverrideReason.trim().isEmpty
                      ? VeayosFieldState.error
                      : VeayosFieldState.normal,
                  errorText: d.allergyOverrideReason.trim().isEmpty
                      ? 'Required before signing when an allergy warning is present'
                      : null,
                  onChanged: (v) => widget.onDraftChanged(
                    d.copyWith(allergyOverrideReason: v),
                  ),
                ),
                const SizedBox(height: VeayosSpace.s4),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: VeayosField(
                      label: 'Medicine Master (TEST data)',
                      hint: 'Search generic, brand, or class',
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: VeayosSpace.s3),
                  FilterChip(
                    label: Text('Favourites (${widget.favouriteIds.length})'),
                    selected: _favouritesOnly,
                    onSelected: (v) => setState(() => _favouritesOnly = v),
                  ),
                ],
              ),
              if (widget.templates.isNotEmpty) ...[
                const SizedBox(height: VeayosSpace.s2),
                Wrap(
                  spacing: VeayosSpace.s2,
                  children: [
                    for (final t in widget.templates)
                      ActionChip(
                        label: Text('Template: ${t.name}'),
                        onPressed: () => widget.onApplyTemplate(t),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: VeayosSpace.s2),
              _MedicineMasterList(
                matches: matches,
                favouriteIds: widget.favouriteIds,
                onSelect: _selectMaster,
                onToggleFavourite: widget.onToggleFavourite,
              ),
              const SizedBox(height: VeayosSpace.s4),
              _gridRow(w, [
                (
                  3,
                  VeayosField(
                    label: 'Medicine Name',
                    hint: 'Brand or generic',
                    controller: _nameCtrl,
                  ),
                ),
                (
                  1,
                  VeayosField(
                    label: 'Strength',
                    hint: '500 mg',
                    controller: _strengthCtrl,
                  ),
                ),
                (1, VeayosField(label: 'Form', controller: _formCtrl)),
              ]),
              const SizedBox(height: VeayosSpace.s3),
              _gridRow(w, [
                (
                  1,
                  VeayosField(
                    label: 'Dose',
                    hint: '500 mg',
                    controller: _doseCtrl,
                  ),
                ),
                (1, VeayosField(label: 'Route', controller: _routeCtrl)),
                (
                  1,
                  VeayosField(
                    label: 'Frequency',
                    controller: _freqCtrl,
                    isNumeric: true,
                  ),
                ),
                (2, VeayosField(label: 'With Meals', controller: _mealCtrl)),
              ]),
              const SizedBox(height: VeayosSpace.s3),
              _gridRow(w, [
                (
                  1,
                  VeayosField(
                    label: 'Days',
                    controller: _daysCtrl,
                    isNumeric: true,
                  ),
                ),
                (
                  1,
                  VeayosField(
                    label: 'Qty',
                    controller: _qtyCtrl,
                    isNumeric: true,
                    onSubmitted: (_) => _addLine(),
                  ),
                ),
                (
                  3,
                  VeayosField(
                    label: 'Instructions',
                    hint: 'Optional note',
                    controller: _notesCtrl,
                    onSubmitted: (_) => _addLine(),
                  ),
                ),
              ]),
              const SizedBox(height: VeayosSpace.s3),
              Align(
                alignment: Alignment.centerRight,
                child: VeayosButton(
                  label: 'Add Line',
                  size: VeayosButtonSize.sm,
                  onPressed: _addLine,
                ),
              ),
              if (d.rxLines.isNotEmpty) const SizedBox(height: VeayosSpace.s3),
              for (var i = 0; i < d.rxLines.length; i++) ...[
                Builder(
                  builder: (context) {
                    final line = d.rxLines[i];
                    final hits = AllergyChecker.findMatches(
                      allergies: widget.allergies,
                      lines: [line],
                    );
                    return VeayosMedicineLine(
                      medicineName:
                          '${line.medicineName}${line.strength.isNotEmpty ? ' ${line.strength}' : ''}',
                      dosageSummary:
                          '${line.form} · ${line.dose} · ${line.route} · ${line.frequency} · ${line.mealTiming} · ${line.durationDays}d',
                      quantityText: '${line.quantity}',
                      state: hits.isNotEmpty
                          ? VeayosMedicineLineState.flagged
                          : VeayosMedicineLineState.normal,
                      flagReason: hits.isNotEmpty ? hits.first : null,
                      onRemove: () {
                        final next = [...d.rxLines]..removeAt(i);
                        widget.onDraftChanged(d.copyWith(rxLines: next));
                      },
                    );
                  },
                ),
                const SizedBox(height: VeayosSpace.s2),
              ],
              Divider(height: VeayosSpace.s5, color: c.borderDefault),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: VeayosField(
                      label: 'Save Rx as Template',
                      hint: 'Template name',
                      onChanged: (v) => _templateName = v,
                    ),
                  ),
                  const SizedBox(width: VeayosSpace.s3),
                  VeayosButton(
                    label: 'Save Template',
                    size: VeayosButtonSize.sm,
                    variant: VeayosButtonVariant.secondary,
                    onPressed: () => widget.onSaveTemplate(_templateName),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MedicineMasterList extends StatelessWidget {
  const _MedicineMasterList({
    required this.matches,
    required this.favouriteIds,
    required this.onSelect,
    required this.onToggleFavourite,
  });

  final List<MedicineMasterItem> matches;
  final Set<String> favouriteIds;
  final ValueChanged<MedicineMasterItem> onSelect;
  final ValueChanged<String> onToggleFavourite;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return Container(
      constraints: const BoxConstraints(maxHeight: 170),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: BorderRadius.circular(VeayosRadius.md),
        border: Border.all(color: c.borderDefault),
      ),
      child: matches.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(VeayosSpace.s3),
              child: Text(
                'No matching medicines in TEST master. Type custom medicine below.',
                style: VeayosTypography.caption.copyWith(color: c.textTertiary),
              ),
            )
          : ListView.separated(
              shrinkWrap: true,
              itemCount: matches.length,
              separatorBuilder: (_, __) =>
                  Divider(height: 1, color: c.borderDefault),
              itemBuilder: (context, i) {
                final m = matches[i];
                final isFav = favouriteIds.contains(m.id);
                return InkWell(
                  onTap: () => onSelect(m),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: VeayosSpace.s3,
                      vertical: VeayosSpace.s1,
                    ),
                    child: Row(
                      children: [
                        if (m.isTestData) ...[
                          const VeayosChip(
                            label: 'TEST',
                            tone: VeayosChipTone.warning,
                          ),
                          const SizedBox(width: VeayosSpace.s2),
                        ],
                        Expanded(
                          child: Text(
                            '${m.brandName} · ${m.genericName} ${m.strength} (${m.form}, ${m.drugClass})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VeayosTypography.bodySmall.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: isFav ? 'Remove favourite' : 'Add favourite',
                          iconSize: VeayosSize.iconSm,
                          onPressed: () => onToggleFavourite(m.id),
                          icon: Icon(
                            isFav ? Icons.star : Icons.star_border,
                            color: isFav ? c.textWarning : c.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
