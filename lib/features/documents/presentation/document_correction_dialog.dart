// File: lib/features/documents/presentation/document_correction_dialog.dart
// Purpose: Modal dialog capturing mandatory reason before creating a corrected clinical document version.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_widgets.dart';

/// Prompts Doctor for a mandatory reason to supersede a Signed document and create v(n+1).
Future<void> showDocumentCorrectionDialog(
  BuildContext context, {
  required int currentVersion,
  required Future<void> Function(String reason) onConfirm,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) =>
        _CorrectionDialog(currentVersion: currentVersion, onConfirm: onConfirm),
  );
}

class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog({
    required this.currentVersion,
    required this.onConfirm,
  });

  final int currentVersion;
  final Future<void> Function(String reason) onConfirm;

  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  final _reasonCtrl = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reasonCtrl.text.trim();
    if (reason.length < 3) {
      setState(() => _err = 'Enter a correction reason (at least 3 chars).');
      return;
    }
    Navigator.of(context).pop();
    await widget.onConfirm(reason);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Correct Signed v${widget.currentVersion}'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const VeayosAlertBanner(
              severity: VeayosAlertSeverity.info,
              title: 'New Version Created',
              message:
                  'Signed documents remain read-only. This supersedes the current signed version and creates an editable Draft of the next version.',
            ),
            const SizedBox(height: VeayosSpace.s2),
            if (_err != null) ...[
              VeayosAlertBanner(
                severity: VeayosAlertSeverity.critical,
                title: 'Required',
                message: _err!,
              ),
              const SizedBox(height: VeayosSpace.s2),
            ],
            VeayosField(
              label: 'Correction Reason',
              hint: 'e.g. Updated leave dates / diagnosis clarification',
              controller: _reasonCtrl,
            ),
          ],
        ),
      ),
      actions: [
        VeayosButton(
          label: 'Cancel',
          variant: VeayosButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        VeayosButton(label: 'Create New Version', onPressed: _submit),
      ],
    );
  }
}
