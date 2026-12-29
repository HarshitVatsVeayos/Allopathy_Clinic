// File: lib/core/network/connectivity_provider.dart
// Purpose: Riverpod connectivity state provider driving ConnectionBar and offline UI states.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/veayos_connection_bar.dart';

/// Holds the current network/sync state for the app shell and screens.
class ConnectivityController extends StateNotifier<VeayosConnectionState> {
  /// Creates a [ConnectivityController] defaulting to online.
  ConnectivityController() : super(VeayosConnectionState.online);

  /// Updates the connectivity state (used by network listeners or offline testing).
  void setStateValue(VeayosConnectionState next) => state = next;
}

/// Global Riverpod provider for [VeayosConnectionState].
final connectivityProvider =
    StateNotifierProvider<ConnectivityController, VeayosConnectionState>(
      (ref) => ConnectivityController(),
    );
