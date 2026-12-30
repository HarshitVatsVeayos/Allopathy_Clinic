// File: lib/features/documents/presentation/document_editor_panel.dart
// Purpose: Doctor editor wrapper coordinating keyed form initialization and patient version history.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_tokens.dart';
import '../domain/document_models.dart';
import 'document_editor_form.dart';
import 'document_history_card.dart';

/// Displays the Doctor document editor form alongside saved patient document versions.
class DocumentEditorPanel extends StatelessWidget {
  /// Creates a [DocumentEditorPanel].
  const DocumentEditorPanel({
    super.key,
    required this.formRevision,
    required this.patientId,
    required this.visitId,
    required this.templates,
    required this.documents,
    required this.activeDoc,
    required this.prefill,
    required this.isOffline,
    required this.isSubmitting,
    required this.onPrefill,
    required this.onSelectDocument,
    required this.onSaveDraft,
    required this.onSignDocument,
    required this.onCreateCorrection,
    required this.onPrintPdf,
  });

  final int formRevision;
  final String patientId;
  final String visitId;
  final List<DocumentTemplateModel> templates;
  final List<ClinicalDocumentModel> documents;
  final ClinicalDocumentModel? activeDoc;
  final DocumentPrefillModel? prefill;
  final bool isOffline;
  final bool isSubmitting;
  final Future<void> Function(ClinicalDocType docType, String? templateId)
  onPrefill;
  final ValueChanged<ClinicalDocumentModel> onSelectDocument;
  final Future<void> Function(DocumentDraftInput draft) onSaveDraft;
  final Future<void> Function(String documentId, String signatureText)
  onSignDocument;
  final Future<void> Function(String documentId, String reason)
  onCreateCorrection;
  final Future<void> Function(ClinicalDocumentModel doc) onPrintPdf;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DocumentEditorForm(
          key: ValueKey(
            'doc-form-$formRevision-${activeDoc?.id ?? 'new'}-${activeDoc?.status ?? ''}',
          ),
          patientId: patientId,
          visitId: visitId,
          templates: templates,
          activeDoc: activeDoc,
          prefill: prefill,
          isOffline: isOffline,
          isSubmitting: isSubmitting,
          onPrefill: onPrefill,
          onSaveDraft: onSaveDraft,
          onSignDocument: onSignDocument,
          onCreateCorrection: onCreateCorrection,
          onPrintPdf: onPrintPdf,
        ),
        const SizedBox(height: VeayosSpace.s4),
        DocumentVersionsSection(
          documents: documents,
          activeDocId: activeDoc?.id,
          onSelect: onSelectDocument,
        ),
      ],
    );
  }
}
