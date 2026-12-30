// File: lib/features/documents/presentation/document_templates_panel.dart
// Purpose: Doctor-editable template manager with placeholder helper chips for certificates and referrals.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/document_models.dart';

const _kPlaceholders = [
  '{{patientName}}',
  '{{ageSex}}',
  '{{uhid}}',
  '{{visitDate}}',
  '{{chiefComplaint}}',
  '{{diagnosis}}',
  '{{advice}}',
  '{{doctorName}}',
  '{{doctorRegNumber}}',
];

/// Displays and manages editable clinic templates for certificates and referrals.
class DocumentTemplatesPanel extends StatefulWidget {
  /// Creates a [DocumentTemplatesPanel].
  const DocumentTemplatesPanel({
    super.key,
    required this.templates,
    required this.isOffline,
    required this.isSubmitting,
    required this.hasVisitSelected,
    required this.onSaveTemplate,
    required this.onApplyTemplate,
  });

  final List<DocumentTemplateModel> templates;
  final bool isOffline;
  final bool isSubmitting;
  final bool hasVisitSelected;
  final Future<void> Function({
    String? templateId,
    required ClinicalDocType docType,
    required String name,
    required String titleText,
    required String bodyTemplate,
  })
  onSaveTemplate;
  final Future<void> Function(DocumentTemplateModel template) onApplyTemplate;

  @override
  State<DocumentTemplatesPanel> createState() => _DocumentTemplatesPanelState();
}

class _DocumentTemplatesPanelState extends State<DocumentTemplatesPanel> {
  String? _editingId;
  ClinicalDocType _docType = ClinicalDocType.medicalCertificate;
  final _nameCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  void _startEdit(DocumentTemplateModel? t) {
    setState(() {
      _err = null;
      if (t == null) {
        _editingId = null;
        _nameCtrl.clear();
        _titleCtrl.clear();
        _bodyCtrl.clear();
      } else {
        _editingId = t.id;
        _docType = t.docType;
        _nameCtrl.text = t.name;
        _titleCtrl.text = t.titleText;
        _bodyCtrl.text = t.bodyTemplate;
      }
    });
  }

  void _insertPlaceholder(String ph) {
    final text = _bodyCtrl.text;
    final spacer = text.isEmpty || text.endsWith(' ') || text.endsWith('\n')
        ? ''
        : ' ';
    _bodyCtrl.text = '$text$spacer$ph';
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (name.length < 2 || title.length < 2 || body.length < 5) {
      setState(
        () => _err =
            'Enter template name (min 2 chars), document header, and body text.',
      );
      return;
    }
    setState(() => _err = null);
    await widget.onSaveTemplate(
      templateId: _editingId,
      docType: _docType,
      name: name,
      titleText: title,
      bodyTemplate: body,
    );
    if (mounted) _startEdit(null);
  }

  double _capWidth(double available, double preferred) =>
      available < preferred ? available : preferred;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final disabled = widget.isOffline || widget.isSubmitting;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VeayosSectionCard(
          title: _editingId == null
              ? 'Create Clinic Template'
              : 'Edit Clinic Template',
          trailing: _editingId != null
              ? VeayosButton(
                  label: 'New Blank',
                  size: VeayosButtonSize.sm,
                  variant: VeayosButtonVariant.ghost,
                  onPressed: () => _startEdit(null),
                )
              : null,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxW = constraints.maxWidth;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_err != null) ...[
                    VeayosAlertBanner(
                      severity: VeayosAlertSeverity.critical,
                      title: 'Check template fields',
                      message: _err!,
                    ),
                    const SizedBox(height: VeayosSpace.s2),
                  ],
                  Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s2,
                    children: [
                      SizedBox(
                        width: _capWidth(maxW, 210),
                        child: DropdownButtonFormField<ClinicalDocType>(
                          value: _docType,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Document Type',
                          ),
                          items: ClinicalDocType.values
                              .map(
                                (e) => DropdownMenuItem(
                                  value: e,
                                  child: Text(e.label),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _docType = v);
                          },
                        ),
                      ),
                      SizedBox(
                        width: _capWidth(maxW, 240),
                        child: VeayosField(
                          label: 'Template Name',
                          hint: 'e.g. Clinic Leave Certificate',
                          controller: _nameCtrl,
                        ),
                      ),
                      SizedBox(
                        width: _capWidth(maxW, 260),
                        child: VeayosField(
                          label: 'Document Header Title',
                          hint: 'MEDICAL CERTIFICATE',
                          controller: _titleCtrl,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s2),
                  Text(
                    'Click to insert visit prefill placeholders (private notes never included):',
                    style: VeayosTypography.caption.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s1),
                  Wrap(
                    spacing: VeayosSpace.s1,
                    runSpacing: VeayosSpace.s1,
                    children: [
                      for (final ph in _kPlaceholders)
                        ActionChip(
                          label: Text(ph),
                          onPressed: () => _insertPlaceholder(ph),
                        ),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s2),
                  TextFormField(
                    controller: _bodyCtrl,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Template Body',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s3),
                  VeayosButton(
                    label: _editingId == null
                        ? 'Save Template'
                        : 'Update Template',
                    onPressed: disabled ? null : _submit,
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'Saved Clinic Templates (${widget.templates.length})',
          state: widget.templates.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage:
              'No custom clinic templates saved yet. Create one above or prefill directly from a visit.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final t in widget.templates)
                Padding(
                  padding: const EdgeInsets.only(bottom: VeayosSpace.s3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: VeayosSpace.s2,
                        runSpacing: VeayosSpace.s2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          VeayosChip(
                            label: t.docType.label,
                            tone: VeayosChipTone.brand,
                          ),
                          Text(
                            '${t.name} · ${t.titleText}',
                            style: VeayosTypography.bodySmall.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                          VeayosButton(
                            label: 'Edit',
                            size: VeayosButtonSize.sm,
                            variant: VeayosButtonVariant.ghost,
                            onPressed: () => _startEdit(t),
                          ),
                          VeayosButton(
                            label: 'Use Template',
                            size: VeayosButtonSize.sm,
                            variant: VeayosButtonVariant.secondary,
                            onPressed: (disabled || !widget.hasVisitSelected)
                                ? null
                                : () => widget.onApplyTemplate(t),
                          ),
                        ],
                      ),
                      const SizedBox(height: VeayosSpace.s1),
                      Text(
                        t.bodyTemplate.replaceAll('\n', ' '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: VeayosTypography.caption.copyWith(
                          color: c.textSecondary,
                        ),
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
