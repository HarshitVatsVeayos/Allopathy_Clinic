// File: lib/features/documents/presentation/document_editor_fields.dart
// Purpose: Type-specific fields and Save/Sign/Correct action row for the certificate/referral editor.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/document_models.dart';
import 'document_correction_dialog.dart';

/// Displays certificate/referral type-specific input fields within [maxWidth].
class DocumentTypeSpecificFields extends StatelessWidget {
  /// Creates a [DocumentTypeSpecificFields].
  const DocumentTypeSpecificFields({
    super.key,
    required this.docType,
    required this.maxWidth,
    required this.readOnly,
    required this.restCtrl,
    required this.unfitFromCtrl,
    required this.unfitToCtrl,
    required this.fitFromCtrl,
    required this.referredToCtrl,
    required this.refReasonCtrl,
  });

  final ClinicalDocType docType;
  final double maxWidth;
  final bool readOnly;
  final TextEditingController restCtrl;
  final TextEditingController unfitFromCtrl;
  final TextEditingController unfitToCtrl;
  final TextEditingController fitFromCtrl;
  final TextEditingController referredToCtrl;
  final TextEditingController refReasonCtrl;

  double _cap(double preferred) => maxWidth < preferred ? maxWidth : preferred;

  @override
  Widget build(BuildContext context) {
    if (docType == ClinicalDocType.medicalCertificate) {
      return Wrap(
        spacing: VeayosSpace.s2,
        runSpacing: VeayosSpace.s2,
        children: [
          SizedBox(
            width: _cap(110),
            child: TextFormField(
              controller: restCtrl,
              readOnly: readOnly,
              decoration: const InputDecoration(labelText: 'Rest Days'),
            ),
          ),
          SizedBox(
            width: _cap(165),
            child: TextFormField(
              controller: unfitFromCtrl,
              readOnly: readOnly,
              decoration: const InputDecoration(
                labelText: 'Unfit From (YYYY-MM-DD)',
              ),
            ),
          ),
          SizedBox(
            width: _cap(165),
            child: TextFormField(
              controller: unfitToCtrl,
              readOnly: readOnly,
              decoration: const InputDecoration(
                labelText: 'Unfit To (YYYY-MM-DD)',
              ),
            ),
          ),
        ],
      );
    }
    if (docType == ClinicalDocType.fitnessCertificate) {
      return SizedBox(
        width: _cap(220),
        child: TextFormField(
          controller: fitFromCtrl,
          readOnly: readOnly,
          decoration: const InputDecoration(labelText: 'Fit From (YYYY-MM-DD)'),
        ),
      );
    }
    return Column(
      children: [
        TextFormField(
          controller: referredToCtrl,
          readOnly: readOnly,
          decoration: const InputDecoration(
            labelText: 'Referred To (Specialist / Hospital)',
          ),
        ),
        const SizedBox(height: VeayosSpace.s2),
        TextFormField(
          controller: refReasonCtrl,
          readOnly: readOnly,
          decoration: const InputDecoration(labelText: 'Reason for Referral'),
        ),
      ],
    );
  }
}

/// Action buttons for saving drafts, signing/locking, and creating correction versions.
class DocumentEditorActionsRow extends StatelessWidget {
  /// Creates a [DocumentEditorActionsRow].
  const DocumentEditorActionsRow({
    super.key,
    required this.doc,
    required this.isLocked,
    required this.disabled,
    required this.signatureCtrl,
    required this.onSaveDraft,
    required this.onSignDocument,
    required this.onCreateCorrection,
  });

  final ClinicalDocumentModel? doc;
  final bool isLocked;
  final bool disabled;
  final TextEditingController signatureCtrl;
  final VoidCallback onSaveDraft;
  final Future<void> Function(String documentId, String signatureText)
  onSignDocument;
  final Future<void> Function(String documentId, String reason)
  onCreateCorrection;

  @override
  Widget build(BuildContext context) {
    final current = doc;
    return Wrap(
      spacing: VeayosSpace.s2,
      runSpacing: VeayosSpace.s2,
      children: [
        if (!isLocked)
          VeayosButton(
            label: 'Save Draft',
            variant: VeayosButtonVariant.secondary,
            onPressed: disabled ? null : onSaveDraft,
          ),
        if (current != null && current.isDraft)
          VeayosButton(
            label: 'Sign Document',
            onPressed: disabled
                ? null
                : () => onSignDocument(current.id, signatureCtrl.text.trim()),
          ),
        if (current != null && current.isSigned)
          VeayosButton(
            label: 'Create Correction (New Version)',
            onPressed: disabled
                ? null
                : () => showDocumentCorrectionDialog(
                    context,
                    currentVersion: current.version,
                    onConfirm: (reason) =>
                        onCreateCorrection(current.id, reason),
                  ),
          ),
      ],
    );
  }
}
