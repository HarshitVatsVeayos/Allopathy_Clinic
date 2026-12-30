// File: lib/features/admin/presentation/admin_audit_panel.dart
// Purpose: Read-only zero-PII Audit Log viewer with Allowed/Denied filter chips.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/admin_models.dart';

/// Displays server-written audit log entries filtered by outcome.
class AdminAuditPanel extends StatefulWidget {
  /// Creates an [AdminAuditPanel].
  const AdminAuditPanel({super.key, required this.audits});

  final List<AuditLogModel> audits;

  @override
  State<AdminAuditPanel> createState() => _AdminAuditPanelState();
}

class _AdminAuditPanelState extends State<AdminAuditPanel> {
  String _outcomeFilter = 'All';

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final filtered = widget.audits
        .where((e) => _outcomeFilter == 'All' || e.outcome == _outcomeFilter)
        .take(25)
        .toList();

    return VeayosSectionCard(
      title: 'Audit Log (${widget.audits.length} — Read-only, No PII/PHI)',
      trailing: Wrap(
        spacing: VeayosSpace.s2,
        children: [
          for (final f in ['All', 'Allowed', 'Denied'])
            ChoiceChip(
              label: Text(f),
              selected: _outcomeFilter == f,
              onSelected: (_) => setState(() => _outcomeFilter = f),
            ),
        ],
      ),
      child: Column(
        children: [
          for (final a in filtered)
            ListTile(
              leading: VeayosChip(
                label: a.outcome,
                tone: a.outcome == 'Denied'
                    ? VeayosChipTone.critical
                    : VeayosChipTone.success,
              ),
              title: Text(
                '[${a.clinicId}${a.branchId != null ? ' · ${a.branchId}' : ''}] ${a.actorRole} · ${a.action} · ${a.resourceType}',
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textPrimary,
                ),
              ),
              subtitle: Text(
                '${a.timestamp} · ${a.summary}',
                style: VeayosTypography.caption.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
