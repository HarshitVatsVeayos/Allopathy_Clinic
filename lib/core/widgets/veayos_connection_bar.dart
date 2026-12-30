// File: lib/core/widgets/veayos_connection_bar.dart
// Purpose: Connectivity status indicator for online, syncing, and offline states.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';

/// Connectivity states for [VeayosConnectionBar].
enum VeayosConnectionState {
  /// Connected and all features live.
  online,

  /// Syncing queued local changes.
  syncing,

  /// Offline; paused network capabilities are named explicitly.
  offline,
}

/// Persistent connectivity indicator showing sync status and paused capabilities.
class VeayosConnectionBar extends StatelessWidget {
  /// Creates a [VeayosConnectionBar].
  const VeayosConnectionBar({
    super.key,
    required this.state,
    this.queuedCount = 0,
    this.pausedCapabilities = const [
      'Cloud AI',
      'WhatsApp & SMS',
      'Partner sync',
    ],
  });

  final VeayosConnectionState state;
  final int queuedCount;
  final List<String> pausedCapabilities;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;

    final (Color bg, Color fg, IconData icon, String text) = switch (state) {
      VeayosConnectionState.online => (
        c.statusSuccessBg,
        c.textSuccess,
        Icons.cloud_done_outlined,
        'Synced · all features live',
      ),
      VeayosConnectionState.syncing => (
        c.stateSyncBg,
        c.stateSyncFg,
        Icons.sync,
        'Syncing $queuedCount queued record(s)...',
      ),
      VeayosConnectionState.offline => (
        c.stateOfflineBg,
        c.stateOfflineFg,
        Icons.cloud_off_outlined,
        'Offline · $queuedCount queued · Paused: ${pausedCapabilities.join(', ')}',
      ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: VeayosSpace.s4,
        vertical: VeayosSpace.s2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(VeayosRadius.md),
      ),
      child: Row(
        children: [
          Icon(icon, size: VeayosSize.iconSm, color: fg),
          const SizedBox(width: VeayosSpace.s2),
          Expanded(
            child: Text(
              text,
              style: VeayosTypography.label.copyWith(color: fg),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
