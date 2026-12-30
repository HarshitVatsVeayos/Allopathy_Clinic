// File: lib/features/documents/presentation/document_history_card.dart
// Purpose: Reusable responsive patient/visit selector bar and patient document version list cards.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../patients/domain/patient_models.dart';
import '../domain/document_models.dart';

/// Displays responsive Patient and Visit dropdowns for prefilling certificates and referrals.
class DocumentPatientVisitBar extends StatelessWidget {
  /// Creates a [DocumentPatientVisitBar].
  const DocumentPatientVisitBar({
    super.key,
    required this.patients,
    required this.visits,
    required this.patientId,
    required this.visitId,
    required this.isOffline,
    required this.onPatientChanged,
    required this.onVisitChanged,
    required this.onNewBlankDraft,
    required this.onRefresh,
  });

  final List<PatientModel> patients;
  final List<VisitTimelineItem> visits;
  final String patientId;
  final String visitId;
  final bool isOffline;
  final ValueChanged<String> onPatientChanged;
  final ValueChanged<String> onVisitChanged;
  final VoidCallback onNewBlankDraft;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return VeayosSectionCard(
      title: 'Patient & Visit Source (No Private Notes)',
      trailing: VeayosButton(
        label: 'Refresh',
        size: VeayosButtonSize.sm,
        variant: VeayosButtonVariant.ghost,
        onPressed: isOffline ? null : onRefresh,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth;
          final patW = maxW < 300 ? maxW : 300.0;
          final visW = maxW < 320 ? maxW : 320.0;
          return Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s2,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              SizedBox(
                width: patW,
                child: DropdownButtonFormField<String>(
                  value: patients.any((p) => p.id == patientId)
                      ? patientId
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Patient'),
                  items: patients
                      .map(
                        (p) => DropdownMenuItem(
                          value: p.id,
                          child: Text(
                            '${p.uhid} · ${p.name}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => onPatientChanged(v ?? ''),
                ),
              ),
              SizedBox(
                width: visW,
                child: DropdownButtonFormField<String>(
                  value: visits.any((v) => v.id == visitId) ? visitId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Visit (for prefill)',
                  ),
                  items: visits
                      .map(
                        (v) => DropdownMenuItem(
                          value: v.id,
                          child: Text(
                            'v${v.version} (${v.status}) · ${v.chiefComplaint.isEmpty ? v.id : v.chiefComplaint}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => onVisitChanged(v ?? ''),
                ),
              ),
              VeayosButton(
                label: 'New Blank Draft',
                size: VeayosButtonSize.sm,
                variant: VeayosButtonVariant.secondary,
                onPressed: onNewBlankDraft,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Lists all saved/signed/superseded certificate and referral versions for the patient.
class DocumentVersionsSection extends StatelessWidget {
  /// Creates a [DocumentVersionsSection].
  const DocumentVersionsSection({
    super.key,
    required this.documents,
    required this.activeDocId,
    required this.onSelect,
  });

  final List<ClinicalDocumentModel> documents;
  final String? activeDocId;
  final ValueChanged<ClinicalDocumentModel> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return VeayosSectionCard(
      title: 'Patient Document Versions (${documents.length})',
      state: documents.isEmpty
          ? VeayosSectionState.empty
          : VeayosSectionState.normal,
      emptyMessage:
          'No certificates or referral letters saved for this patient yet.',
      child: Column(
        children: [
          for (final d in documents)
            ListTile(
              selected: activeDocId == d.id,
              leading: VeayosChip(
                label: '${d.status} v${d.version}',
                tone: d.isSigned
                    ? VeayosChipTone.success
                    : (d.isDraft
                          ? VeayosChipTone.warning
                          : VeayosChipTone.neutral),
              ),
              title: Text(
                '${d.docType.label} · ${d.title}',
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textPrimary,
                ),
              ),
              subtitle: Text(
                [
                  if ((d.doctorRegNumber ?? '').isNotEmpty)
                    'Reg: ${d.doctorRegNumber}',
                  if ((d.correctionReason ?? '').isNotEmpty)
                    'Correction: ${d.correctionReason}',
                ].join(' · '),
                style: VeayosTypography.caption.copyWith(
                  color: c.textSecondary,
                ),
              ),
              onTap: () => onSelect(d),
            ),
        ],
      ),
    );
  }
}
