// File: lib/core/widgets/veayos_patient_header.dart
// Purpose: PatientHeader with allergy badge, vitals summary, and DPDP role-based masking.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';
import 'veayos_chip.dart';

/// Vital sign summary item displayed inside [VeayosPatientHeader].
class VeayosHeaderVital {
  /// Creates a [VeayosHeaderVital].
  const VeayosHeaderVital({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final String value;
  final String unit;
}

/// Patient header bar enforcing DPDP identity masking while keeping clinical safety visible.
/// Nurse and Pharmacist roles see full name, age, and UHID; phone, address, and ABHA are masked.
class VeayosPatientHeader extends StatelessWidget {
  /// Creates a [VeayosPatientHeader].
  const VeayosPatientHeader({
    super.key,
    required this.initials,
    required this.name,
    required this.ageSex,
    required this.uhid,
    required this.phone,
    this.abhaNumber,
    this.lastVisitText,
    this.allergies = const [],
    this.vitals = const [],
    this.maskedByRole,
  });

  final String initials;
  final String name;
  final String ageSex;
  final String uhid;
  final String phone;
  final String? abhaNumber;
  final String? lastVisitText;
  final List<String> allergies;
  final List<VeayosHeaderVital> vitals;

  /// When non-null, phone and ABHA are masked and a chip names the role causing the mask.
  final String? maskedByRole;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final isMasked = maskedByRole != null;

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceDefault,
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        border: Border.all(
          color: c.borderDefault,
          width: VeayosStroke.hairline,
        ),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: VeayosSpace.s5,
        vertical: VeayosSpace.s4,
      ),
      child: Wrap(
        spacing: VeayosSpace.s4,
        runSpacing: VeayosSpace.s3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          CircleAvatar(
            radius: VeayosSize.iconLg,
            backgroundColor: c.surfaceBrandSubtle,
            child: Text(
              initials,
              style: VeayosTypography.headingH4.copyWith(color: c.textBrand),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s1,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    name,
                    style: VeayosTypography.headingH4.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    ageSex,
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  for (final allergy in allergies)
                    VeayosChip(
                      label: 'Allergy · $allergy',
                      tone: VeayosChipTone.critical,
                      showDot: true,
                    ),
                  if (isMasked)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: VeayosSpace.s2,
                        vertical: VeayosSpace.s1,
                      ),
                      decoration: BoxDecoration(
                        color: c.stateMaskedBg,
                        borderRadius: BorderRadius.circular(VeayosRadius.pill),
                      ),
                      child: Text(
                        'Masked · $maskedByRole',
                        style: VeayosTypography.caption.copyWith(
                          color: c.stateMaskedFg,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s1),
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s1,
                children: [
                  _metaItem(context, 'UHID', uhid, masked: false),
                  _metaItem(
                    context,
                    'Phone',
                    isMasked ? _maskValue(phone) : phone,
                    masked: isMasked,
                  ),
                  if (abhaNumber != null)
                    _metaItem(
                      context,
                      'ABHA',
                      isMasked ? _maskValue(abhaNumber!) : abhaNumber!,
                      masked: isMasked,
                    ),
                  if (lastVisitText != null)
                    Text(
                      lastVisitText!,
                      style: VeayosTypography.caption.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                ],
              ),
            ],
          ),
          if (vitals.isNotEmpty)
            Wrap(
              spacing: VeayosSpace.s4,
              runSpacing: VeayosSpace.s2,
              children: [
                for (final v in vitals)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        v.label.toUpperCase(),
                        style: VeayosTypography.caption.copyWith(
                          color: c.textTertiary,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            v.value,
                            style: VeayosTypography.dataDefault.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(width: VeayosSpace.s1),
                          Text(
                            v.unit,
                            style: VeayosTypography.caption.copyWith(
                              color: c.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _metaItem(
    BuildContext context,
    String key,
    String value, {
    required bool masked,
  }) {
    final c = context.veayosColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$key ',
          style: VeayosTypography.caption.copyWith(color: c.textTertiary),
        ),
        Container(
          padding: masked
              ? const EdgeInsets.symmetric(horizontal: VeayosSpace.s1)
              : EdgeInsets.zero,
          decoration: masked
              ? BoxDecoration(
                  color: c.stateMaskedBg,
                  borderRadius: BorderRadius.circular(VeayosRadius.sm),
                )
              : null,
          child: Text(
            value,
            style: VeayosTypography.dataSmall.copyWith(
              color: masked ? c.stateMaskedFg : c.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  /// Why: Masks sensitive contact/ID digits for roles restricted under DPDP rules.
  String _maskValue(String raw) {
    final clean = raw.trim();
    if (clean.length <= 4) return '••••';
    return '••••••${clean.substring(clean.length - 4)}';
  }
}
