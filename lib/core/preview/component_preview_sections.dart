// File: lib/core/preview/component_preview_sections.dart
// Purpose: Preview sections showing every state of the 11 VEAYOS components using fake data.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';
import '../widgets/veayos_widgets.dart';

/// Builds the Buttons, Fields, Chips, and ConnectionBar preview sections.
Widget buildControlsPreviewSection(BuildContext context) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      VeayosSectionCard(
        title: 'Button (Teal accent ONLY for Sign & print / Complete)',
        child: Wrap(
          spacing: VeayosSpace.s3,
          runSpacing: VeayosSpace.s3,
          children: [
            VeayosButton(
              label: 'Primary',
              variant: VeayosButtonVariant.primary,
              onPressed: () {},
            ),
            VeayosButton(
              label: 'Secondary',
              variant: VeayosButtonVariant.secondary,
              onPressed: () {},
            ),
            VeayosButton(
              label: 'Ghost',
              variant: VeayosButtonVariant.ghost,
              onPressed: () {},
            ),
            VeayosButton(
              label: 'Critical',
              variant: VeayosButtonVariant.critical,
              onPressed: () {},
            ),
            VeayosButton(
              label: 'Sign & print',
              variant: VeayosButtonVariant.accent,
              shortcutHint: '⏎',
              onPressed: () {},
            ),
            VeayosButton(
              label: 'Complete consultation',
              variant: VeayosButtonVariant.accent,
              onPressed: () {},
            ),
            const VeayosButton(label: 'Disabled', onPressed: null),
            VeayosButton(
              label: 'Small',
              size: VeayosButtonSize.sm,
              onPressed: () {},
            ),
            VeayosButton(
              label: 'Large',
              size: VeayosButtonSize.lg,
              onPressed: () {},
            ),
          ],
        ),
      ),
      const SizedBox(height: VeayosSpace.s4),
      const VeayosSectionCard(
        title: 'Field (5 states + numeric mono)',
        child: Wrap(
          spacing: VeayosSpace.s3,
          runSpacing: VeayosSpace.s3,
          children: [
            SizedBox(
              width: 220,
              child: VeayosField(
                label: 'Normal',
                value: 'Fever with dry cough',
              ),
            ),
            SizedBox(
              width: 220,
              child: VeayosField(
                label: 'Focused',
                value: '128/84',
                unit: 'mmHg',
                isNumeric: true,
                state: VeayosFieldState.focused,
              ),
            ),
            SizedBox(
              width: 220,
              child: VeayosField(
                label: 'Error',
                value: '999',
                state: VeayosFieldState.error,
                errorText: 'Value out of valid range',
              ),
            ),
            SizedBox(
              width: 220,
              child: VeayosField(
                label: 'Readonly (ABHA)',
                value: '99-0000-0000-0001',
                isNumeric: true,
                state: VeayosFieldState.readonly,
              ),
            ),
            SizedBox(
              width: 220,
              child: VeayosField(
                label: 'Disabled',
                hint: 'Not editable',
                state: VeayosFieldState.disabled,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: VeayosSpace.s4),
      const VeayosSectionCard(
        title: 'Chip (7 tones) & ConnectionBar (3 states)',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: VeayosSpace.s2,
              runSpacing: VeayosSpace.s2,
              children: [
                VeayosChip(label: 'Neutral', tone: VeayosChipTone.neutral),
                VeayosChip(label: 'Doctor', tone: VeayosChipTone.brand),
                VeayosChip(label: 'Accent', tone: VeayosChipTone.accent),
                VeayosChip(
                  label: 'Allergy · Penicillin',
                  tone: VeayosChipTone.critical,
                  showDot: true,
                ),
                VeayosChip(label: 'Expiring', tone: VeayosChipTone.warning),
                VeayosChip(label: 'Synced', tone: VeayosChipTone.success),
                VeayosChip(label: 'AI reference', tone: VeayosChipTone.ai),
              ],
            ),
            SizedBox(height: VeayosSpace.s4),
            VeayosConnectionBar(state: VeayosConnectionState.online),
            SizedBox(height: VeayosSpace.s2),
            VeayosConnectionBar(
              state: VeayosConnectionState.syncing,
              queuedCount: 2,
            ),
            SizedBox(height: VeayosSpace.s2),
            VeayosConnectionBar(
              state: VeayosConnectionState.offline,
              queuedCount: 3,
            ),
          ],
        ),
      ),
      const SizedBox(height: VeayosSpace.s4),
      _buildDevanagariSample(context),
    ],
  );
}

Widget _buildDevanagariSample(BuildContext context) {
  final c = context.veayosColors;
  return VeayosSectionCard(
    title: 'Bundled Offline Typography (Devanagari & Data)',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'दिन में दो बार, भोजन के बाद एक गोली लें। (Hindi / Marathi)',
          style: VeayosTypography.rxDevanagariStrong.copyWith(
            color: c.textPrimary,
          ),
        ),
        const SizedBox(height: VeayosSpace.s2),
        Text(
          'T-001 · 128/84 mmHg · 98.4 °F · ₹500',
          style: VeayosTypography.dataDefault.copyWith(color: c.textSecondary),
        ),
      ],
    ),
  );
}

/// Builds the PatientHeader, TokenCard, AlertBanner, AiReferenceCard, SectionCard,
/// VitalsRow, and MedicineLine preview sections using fake data.
Widget buildClinicalPreviewSection(BuildContext context) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const VeayosSectionCard(
        title: 'PatientHeader (Default + DPDP Masked)',
        child: Column(
          children: [
            VeayosPatientHeader(
              initials: 'TD',
              name: 'Test Patient One',
              ageSex: '34 · Female',
              uhid: 'TEST-0001',
              phone: '9000000001',
              abhaNumber: '99-0000-0000-0001',
              lastVisitText: 'Last visit 10 Dec 2026',
              allergies: ['Penicillin'],
              vitals: [
                VeayosHeaderVital(label: 'BP', value: '128/84', unit: 'mmHg'),
                VeayosHeaderVital(label: 'Pulse', value: '82', unit: 'bpm'),
                VeayosHeaderVital(label: 'Temp', value: '98.4', unit: '°F'),
              ],
            ),
            SizedBox(height: VeayosSpace.s3),
            VeayosPatientHeader(
              initials: 'TD',
              name: 'Test Patient One',
              ageSex: '34 · Female',
              uhid: 'TEST-0001',
              phone: '9000000001',
              abhaNumber: '99-0000-0000-0001',
              maskedByRole: 'Pharmacist',
              allergies: ['Penicillin'],
            ),
          ],
        ),
      ),
      const SizedBox(height: VeayosSpace.s4),
      const VeayosSectionCard(
        title: 'TokenCard (4 queue states)',
        child: Column(
          children: [
            VeayosTokenCard(
              tokenNumber: 'T-001',
              patientName: 'Test Patient A',
              uhid: 'TEST-0001',
              status: VeayosTokenStatus.waiting,
              subtitle: '10:15 IST',
            ),
            SizedBox(height: VeayosSpace.s2),
            VeayosTokenCard(
              tokenNumber: 'T-002',
              patientName: 'Test Patient B',
              uhid: 'TEST-0002',
              status: VeayosTokenStatus.inConsult,
            ),
            SizedBox(height: VeayosSpace.s2),
            VeayosTokenCard(
              tokenNumber: 'T-003',
              patientName: 'Test Patient C',
              uhid: 'TEST-0003',
              status: VeayosTokenStatus.done,
            ),
            SizedBox(height: VeayosSpace.s2),
            VeayosTokenCard(
              tokenNumber: 'T-004',
              patientName: 'Test Patient D',
              uhid: 'TEST-0004',
              status: VeayosTokenStatus.noshow,
            ),
          ],
        ),
      ),
      const SizedBox(height: VeayosSpace.s4),
      const VeayosSectionCard(
        title: 'AlertBanner (4 severities)',
        child: Column(
          children: [
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Penicillin allergy on record (TEST)',
              message: 'Amoxicillin is in the same class. Confirm override.',
            ),
            SizedBox(height: VeayosSpace.s2),
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.warning,
              title: 'Batch expiring soon',
              message: 'Batch B-101 expires within 30 days.',
            ),
            SizedBox(height: VeayosSpace.s2),
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.success,
              title: 'Visit signed',
              message: 'Prescription locked and ready for print.',
            ),
            SizedBox(height: VeayosSpace.s2),
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.info,
              title: 'Private note excluded',
              message: 'Doctor private notes never appear on printed sheets.',
            ),
          ],
        ),
      ),
      const SizedBox(height: VeayosSpace.s4),
      VeayosSectionCard(
        title: 'AiReferenceCard (5 types — Later feature)',
        child: Column(
          children: [
            VeayosAiReferenceCard(
              type: VeayosAiCardType.interaction,
              title: 'Sample Interaction Check',
              body: 'Illustrative placeholder for AI reference layout.',
              onInsert: () {},
              onDismiss: () {},
            ),
            const SizedBox(height: VeayosSpace.s2),
            const VeayosAiReferenceCard(
              type: VeayosAiCardType.renal,
              title: 'Sample Renal Check',
              body: 'Illustrative placeholder for renal dose reference.',
            ),
          ],
        ),
      ),
      const SizedBox(height: VeayosSpace.s4),
      const VeayosSectionCard(
        title: 'VitalsRow (3 states) & MedicineLine (4 states)',
        child: Column(
          children: [
            VeayosVitalsRow(
              label: 'Blood Pressure',
              value: '120/80',
              unit: 'mmHg',
            ),
            VeayosVitalsRow(
              label: 'Temperature',
              value: '101.6',
              unit: '°F',
              state: VeayosVitalsState.outOfRange,
              flagText: 'Fever',
            ),
            VeayosVitalsRow(
              label: 'Blood Sugar',
              state: VeayosVitalsState.notRecorded,
            ),
            SizedBox(height: VeayosSpace.s3),
            VeayosMedicineLine(
              medicineName: 'Test Medicine A 500 mg',
              dosageSummary: '1-0-1 · After food · 5 days',
              quantityText: '10 tabs',
            ),
            SizedBox(height: VeayosSpace.s2),
            VeayosMedicineLine(
              medicineName: 'Test Medicine B 250 mg',
              dosageSummary: '1-0-0 · Before food · 3 days',
              quantityText: '3 tabs',
              state: VeayosMedicineLineState.editing,
            ),
            SizedBox(height: VeayosSpace.s2),
            VeayosMedicineLine(
              medicineName: 'Test Amoxicillin 500 mg',
              dosageSummary: '1-1-1 · After food · 5 days',
              quantityText: '15 caps',
              state: VeayosMedicineLineState.flagged,
              flagReason: 'Allergy: Penicillin class',
            ),
            SizedBox(height: VeayosSpace.s2),
            VeayosMedicineLine(
              medicineName: 'Test Medicine C 500 mg',
              dosageSummary: '0-0-1 · After food · 3 days',
              quantityText: '3 tabs',
              state: VeayosMedicineLineState.insertedFromAi,
            ),
          ],
        ),
      ),
      const SizedBox(height: VeayosSpace.s4),
      const VeayosSectionCard(
        title: 'SectionCard: Collapsed',
        state: VeayosSectionState.collapsed,
      ),
      const SizedBox(height: VeayosSpace.s3),
      const VeayosSectionCard(
        title: 'SectionCard: Empty',
        state: VeayosSectionState.empty,
      ),
      const SizedBox(height: VeayosSpace.s3),
      const VeayosSectionCard(
        title: 'SectionCard: Offline Disabled',
        state: VeayosSectionState.offlineDisabled,
      ),
    ],
  );
}
