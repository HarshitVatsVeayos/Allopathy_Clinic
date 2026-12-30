// File: lib/features/documents/presentation/document_editor_form.dart
// Purpose: Keyed certificate/referral editor form initialized cleanly from draft, signed doc, or prefill.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/document_models.dart';
import 'document_editor_fields.dart';

/// Inner keyed form for drafting, prefilling, signing, and correcting a clinical document.
/// Keyed by revision in [DocumentEditorPanel] so controllers always initialize before first build.
class DocumentEditorForm extends StatefulWidget {
  /// Creates a [DocumentEditorForm].
  const DocumentEditorForm({
    super.key,
    required this.patientId,
    required this.visitId,
    required this.templates,
    required this.activeDoc,
    required this.prefill,
    required this.isOffline,
    required this.isSubmitting,
    required this.onPrefill,
    required this.onSaveDraft,
    required this.onSignDocument,
    required this.onCreateCorrection,
    required this.onPrintPdf,
  });

  final String patientId;
  final String visitId;
  final List<DocumentTemplateModel> templates;
  final ClinicalDocumentModel? activeDoc;
  final DocumentPrefillModel? prefill;
  final bool isOffline;
  final bool isSubmitting;
  final Future<void> Function(ClinicalDocType docType, String? templateId)
  onPrefill;
  final Future<void> Function(DocumentDraftInput draft) onSaveDraft;
  final Future<void> Function(String documentId, String signatureText)
  onSignDocument;
  final Future<void> Function(String documentId, String reason)
  onCreateCorrection;
  final Future<void> Function(ClinicalDocumentModel doc) onPrintPdf;

  @override
  State<DocumentEditorForm> createState() => _DocumentEditorFormState();
}

class _DocumentEditorFormState extends State<DocumentEditorForm> {
  late ClinicalDocType _docType;
  String? _templateId;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _diagCtrl;
  late final TextEditingController _bodyCtrl;
  late final TextEditingController _restCtrl;
  late final TextEditingController _unfitFromCtrl;
  late final TextEditingController _unfitToCtrl;
  late final TextEditingController _fitFromCtrl;
  late final TextEditingController _referredToCtrl;
  late final TextEditingController _refReasonCtrl;
  late final TextEditingController _sigCtrl;
  String? _err;

  @override
  void initState() {
    super.initState();
    final doc = widget.activeDoc;
    final pre = widget.prefill;
    _docType =
        pre?.docType ?? doc?.docType ?? ClinicalDocType.medicalCertificate;
    _templateId = pre?.templateId ?? doc?.templateId;
    _titleCtrl = TextEditingController(text: pre?.title ?? doc?.title ?? '');
    _diagCtrl = TextEditingController(
      text: pre?.diagnosisSummary ?? doc?.diagnosisSummary ?? '',
    );
    _bodyCtrl = TextEditingController(
      text: pre?.bodyText ?? doc?.bodyText ?? '',
    );
    _restCtrl = TextEditingController(text: doc?.restDays?.toString() ?? '');
    _unfitFromCtrl = TextEditingController(text: doc?.unfitFrom ?? '');
    _unfitToCtrl = TextEditingController(text: doc?.unfitTo ?? '');
    _fitFromCtrl = TextEditingController(text: doc?.fitFrom ?? '');
    _referredToCtrl = TextEditingController(text: doc?.referredTo ?? '');
    _refReasonCtrl = TextEditingController(text: doc?.referralReason ?? '');
    final defaultSig = (doc?.signatureLabel?.isNotEmpty == true)
        ? doc!.signatureLabel!
        : (pre != null && pre.doctorName.isNotEmpty
              ? 'Digitally signed by ${pre.doctorName}'
              : '');
    _sigCtrl = TextEditingController(text: defaultSig);
  }

  @override
  void dispose() {
    for (final c in [
      _titleCtrl,
      _diagCtrl,
      _bodyCtrl,
      _restCtrl,
      _unfitFromCtrl,
      _unfitToCtrl,
      _fitFromCtrl,
      _referredToCtrl,
      _refReasonCtrl,
      _sigCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _saveDraft() async {
    if (widget.patientId.isEmpty || widget.visitId.isEmpty) {
      setState(() => _err = 'Select both a patient and a visit first.');
      return;
    }
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.length < 2 || body.length < 5) {
      setState(() => _err = 'Enter document title and body text.');
      return;
    }
    setState(() => _err = null);
    await widget.onSaveDraft(
      DocumentDraftInput(
        documentId: widget.activeDoc?.id,
        patientId: widget.patientId,
        visitId: widget.visitId,
        templateId: _templateId,
        docType: _docType,
        title: title,
        bodyText: body,
        diagnosisSummary: _diagCtrl.text.trim(),
        restDays: int.tryParse(_restCtrl.text.trim()),
        unfitFrom: _unfitFromCtrl.text.trim(),
        unfitTo: _unfitToCtrl.text.trim(),
        fitFrom: _fitFromCtrl.text.trim(),
        referredTo: _referredToCtrl.text.trim(),
        referralReason: _refReasonCtrl.text.trim(),
      ),
    );
  }

  double _capWidth(double available, double preferred) =>
      available < preferred ? available : preferred;

  @override
  Widget build(BuildContext context) {
    final doc = widget.activeDoc;
    final isLocked = doc != null && !doc.isDraft;
    final disabled = widget.isOffline || widget.isSubmitting;
    final typeTemplates = widget.templates
        .where((t) => t.docType == _docType && t.isActive)
        .toList();

    return VeayosSectionCard(
      title: doc == null
          ? 'New ${_docType.label} (Prefill from Visit)'
          : '${doc.docType.label} · v${doc.version} (${doc.status})',
      trailing: doc == null
          ? null
          : VeayosButton(
              label: doc.status == 'Superseded'
                  ? 'Print A4 PDF (Superseded)'
                  : 'Print A4 PDF',
              size: VeayosButtonSize.sm,
              variant: VeayosButtonVariant.secondary,
              onPressed: disabled ? null : () => widget.onPrintPdf(doc),
            ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isLocked) ...[
                VeayosAlertBanner(
                  severity: doc.isSigned
                      ? VeayosAlertSeverity.success
                      : VeayosAlertSeverity.warning,
                  title: doc.isSigned
                      ? 'Signed & Locked (v${doc.version})'
                      : 'Superseded Version (v${doc.version})',
                  message: doc.isSigned
                      ? 'Signed documents cannot be edited directly. Use "Create Correction" to start v${doc.version + 1}. Reg. No: ${doc.doctorRegNumber ?? 'Pending'}'
                      : 'Replaced by a newer version and preserved read-only for audit history.',
                ),
                const SizedBox(height: VeayosSpace.s3),
              ],
              if (_err != null) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.critical,
                  title: 'Validation',
                  message: _err!,
                ),
                const SizedBox(height: VeayosSpace.s2),
              ],
              if (!isLocked) ...[
                Wrap(
                  spacing: VeayosSpace.s3,
                  runSpacing: VeayosSpace.s2,
                  crossAxisAlignment: WrapCrossAlignment.end,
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
                        onChanged: doc != null
                            ? null
                            : (v) {
                                if (v != null) {
                                  setState(() {
                                    _docType = v;
                                    _templateId = null;
                                  });
                                }
                              },
                      ),
                    ),
                    SizedBox(
                      width: _capWidth(maxW, 230),
                      child: DropdownButtonFormField<String?>(
                        value: typeTemplates.any((t) => t.id == _templateId)
                            ? _templateId
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Template',
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Default Visit Prefill'),
                          ),
                          for (final t in typeTemplates)
                            DropdownMenuItem<String?>(
                              value: t.id,
                              child: Text(t.name),
                            ),
                        ],
                        onChanged: (v) => setState(() => _templateId = v),
                      ),
                    ),
                    VeayosButton(
                      label: 'Prefill from Visit',
                      size: VeayosButtonSize.sm,
                      variant: VeayosButtonVariant.secondary,
                      onPressed: (disabled || widget.visitId.isEmpty)
                          ? null
                          : () => widget.onPrefill(_docType, _templateId),
                    ),
                  ],
                ),
                const SizedBox(height: VeayosSpace.s3),
              ],
              TextFormField(
                controller: _titleCtrl,
                readOnly: isLocked,
                decoration: const InputDecoration(labelText: 'Document Title'),
              ),
              const SizedBox(height: VeayosSpace.s2),
              TextFormField(
                controller: _diagCtrl,
                readOnly: isLocked,
                decoration: const InputDecoration(
                  labelText: 'Diagnosis Summary (Non-Private)',
                ),
              ),
              const SizedBox(height: VeayosSpace.s2),
              DocumentTypeSpecificFields(
                docType: _docType,
                maxWidth: maxW,
                readOnly: isLocked,
                restCtrl: _restCtrl,
                unfitFromCtrl: _unfitFromCtrl,
                unfitToCtrl: _unfitToCtrl,
                fitFromCtrl: _fitFromCtrl,
                referredToCtrl: _referredToCtrl,
                refReasonCtrl: _refReasonCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              TextFormField(
                controller: _bodyCtrl,
                readOnly: isLocked,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Certificate / Referral Body',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: VeayosSpace.s2),
              TextFormField(
                controller: _sigCtrl,
                readOnly: isLocked,
                decoration: const InputDecoration(
                  labelText: 'Doctor Signature Line',
                ),
              ),
              const SizedBox(height: VeayosSpace.s3),
              DocumentEditorActionsRow(
                doc: doc,
                isLocked: isLocked,
                disabled: disabled,
                signatureCtrl: _sigCtrl,
                onSaveDraft: _saveDraft,
                onSignDocument: widget.onSignDocument,
                onCreateCorrection: widget.onCreateCorrection,
              ),
            ],
          );
        },
      ),
    );
  }
}
