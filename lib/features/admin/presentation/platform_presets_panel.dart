// File: lib/features/admin/presentation/platform_presets_panel.dart
// Purpose: VEAYOS PlatformAdmin Presets CSV importer (Diagnosis, Procedures, Medicines — ZERO Body Atlas).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../data/onboarding_repository.dart';
import '../domain/onboarding_models.dart';

/// CSV preset importer for Diagnosis, Procedures, and Medicines (Allopathy has no Body Atlas).
class PlatformPresetsPanel extends ConsumerStatefulWidget {
  /// Creates a [PlatformPresetsPanel].
  const PlatformPresetsPanel({
    super.key,
    required this.workspaces,
    required this.isOffline,
    required this.onPublished,
  });

  final List<ProvisionedWorkspaceModel> workspaces;
  final bool isOffline;
  final Future<void> Function() onPublished;

  @override
  ConsumerState<PlatformPresetsPanel> createState() =>
      _PlatformPresetsPanelState();
}

class _PlatformPresetsPanelState extends ConsumerState<PlatformPresetsPanel> {
  String _selectedClinicId = '';
  String _presetType = 'Diagnosis';
  final _csvCtrl = TextEditingController();
  bool _publishing = false;
  List<String> _previewRows = const [];
  String? _statusMessage;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.workspaces.isNotEmpty) {
      _selectedClinicId = widget.workspaces.first.clinicId;
    }
  }

  @override
  void didUpdateWidget(covariant PlatformPresetsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedClinicId.isEmpty && widget.workspaces.isNotEmpty) {
      _selectedClinicId = widget.workspaces.first.clinicId;
    }
  }

  @override
  void dispose() {
    _csvCtrl.dispose();
    super.dispose();
  }

  String _sampleForType(String type) => switch (type) {
    'Diagnosis' =>
      'code,name\nJ00,Acute nasopharyngitis\nI10,Essential hypertension\nE11.9,Type 2 diabetes mellitus without complications',
    'Procedures' =>
      'code,name,category\nPROC-ECG,12-Lead ECG,Cardiology\nPROC-NEB,Nebulisation Therapy,Respiratory',
    _ =>
      'code,name,form\nMED-PCM,Paracetamol 500mg,Tablet\nMED-AMX,Amoxicillin 500mg,Capsule',
  };

  void _validatePreview() {
    final lines = _csvCtrl.text
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) {
      setState(() {
        _previewRows = const [];
        _errorMessage =
            'Provide a header row plus at least one data row matching the expected CSV format.';
      });
      return;
    }
    setState(() {
      _errorMessage = null;
      _previewRows = lines.skip(1).take(15).toList();
    });
  }

  Future<void> _publish() async {
    if (_publishing || _selectedClinicId.isEmpty) return;
    if (_csvCtrl.text.trim().isEmpty) {
      setState(() => _errorMessage = 'Paste or load a CSV payload first.');
      return;
    }
    setState(() {
      _publishing = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final count = await ref
          .read(onboardingRepositoryProvider)
          .publishClinicPresets(
            clinicId: _selectedClinicId,
            presetType: _presetType,
            csvText: _csvCtrl.text,
          );
      await widget.onPublished();
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Imported $count $_presetType preset row(s) into $_selectedClinicId verbatim.';
        _previewRows = const [];
      });
    } catch (e) {
      if (mounted) setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final expectedHeader = switch (_presetType) {
      'Diagnosis' => 'code,name (verbatim only — never invents codes)',
      'Procedures' => 'code,name[,category]',
      _ =>
        'code,name[,form] or genericName,brandName,drugClass,form,strength,unit',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_statusMessage != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.success,
            title: 'Presets published',
            message: _statusMessage!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        if (_errorMessage != null) ...[
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'CSV error',
            message: _errorMessage!,
          ),
          const SizedBox(height: VeayosSpace.s3),
        ],
        VeayosSectionCard(
          title: 'Clinic CSV Presets (Diagnosis · Procedures · Medicines)',
          trailing: const VeayosChip(
            label: 'Allopathy CSV Import',
            tone: VeayosChipTone.brand,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Upload CSV presets per clinic. Diagnosis codes are imported strictly verbatim from your file — never invented.',
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: VeayosSpace.s3),
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 340,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: _selectedClinicId.isEmpty
                          ? null
                          : _selectedClinicId,
                      decoration: InputDecoration(
                        labelText: 'Target Clinic',
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: VeayosSpace.s3,
                          vertical: VeayosSpace.s2,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(VeayosRadius.md),
                        ),
                      ),
                      items: [
                        for (final w in widget.workspaces)
                          DropdownMenuItem(
                            value: w.clinicId,
                            child: Text(
                              '${w.clinicId} · ${w.clinicName} (${w.doctorName})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) =>
                          setState(() => _selectedClinicId = v ?? ''),
                    ),
                  ),
                  for (final tab in const [
                    'Diagnosis',
                    'Procedures',
                    'Medicines',
                  ])
                    ChoiceChip(
                      label: Text(tab),
                      selected: _presetType == tab,
                      onSelected: (_) => setState(() {
                        _presetType = tab;
                        _previewRows = const [];
                        _errorMessage = null;
                      }),
                    ),
                  VeayosButton(
                    label: 'Load TEST CSV Sample',
                    variant: VeayosButtonVariant.secondary,
                    size: VeayosButtonSize.sm,
                    onPressed: () {
                      _csvCtrl.text = _sampleForType(_presetType);
                      _validatePreview();
                    },
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              Text(
                'Expected CSV format: $expectedHeader',
                style: VeayosTypography.caption.copyWith(color: c.textAccent),
              ),
              const SizedBox(height: VeayosSpace.s2),
              TextField(
                controller: _csvCtrl,
                minLines: 6,
                maxLines: 12,
                style: VeayosTypography.dataDefault.copyWith(
                  color: c.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: _sampleForType(_presetType),
                  filled: true,
                  fillColor: c.surfaceDefault,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(VeayosRadius.md),
                    borderSide: BorderSide(color: c.borderDefault),
                  ),
                ),
              ),
              const SizedBox(height: VeayosSpace.s3),
              Wrap(
                spacing: VeayosSpace.s3,
                children: [
                  VeayosButton(
                    label: 'Validate CSV',
                    variant: VeayosButtonVariant.secondary,
                    onPressed: _validatePreview,
                  ),
                  VeayosButton(
                    label: _publishing ? 'Publishing...' : 'Publish Presets',
                    onPressed: (_publishing || widget.isOffline)
                        ? null
                        : _publish,
                  ),
                ],
              ),
              if (_previewRows.isNotEmpty) ...[
                const SizedBox(height: VeayosSpace.s3),
                Text(
                  'Validated Preview (${_previewRows.length} shown):',
                  style: VeayosTypography.caption.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: VeayosSpace.s1),
                for (final row in _previewRows)
                  Text(
                    row,
                    style: VeayosTypography.dataDefault.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
