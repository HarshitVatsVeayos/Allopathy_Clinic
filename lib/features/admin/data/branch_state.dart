// File: lib/features/admin/data/branch_state.dart
// Purpose: Active clinic branch selection state shared across repositories without circular dependencies.

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds the active branch ID for the signed-in user (null falls back to server default branch).
final activeBranchIdProvider = StateProvider<String?>((ref) => null);
