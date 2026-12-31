// File: lib/features/auth/presentation/auth_controller_actions.dart
// Purpose: Clean sign-out helper shared cleanly across auth welcome widgets.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auth_repository.dart';

/// Signs out the signed-in staff session cleanly.
Future<void> signOutFromWelcome(WidgetRef ref) =>
    ref.read(authControllerProvider.notifier).signOut();
