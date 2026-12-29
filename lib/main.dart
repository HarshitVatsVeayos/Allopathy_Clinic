// File: lib/main.dart
// Purpose: Application entry point wiring Riverpod ProviderScope, go_router, and VEAYOS themes.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/router/app_shell.dart';
import 'core/theme/veayos_theme.dart';

void main() {
  runApp(const ProviderScope(child: VeayosApp()));
}

/// Root widget for VEAYOS Allopathy ClinicalOS.
class VeayosApp extends ConsumerWidget {
  /// Creates the root [VeayosApp].
  const VeayosApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final isDark = ref.watch(isDarkModeProvider);

    return MaterialApp.router(
      title: 'VEAYOS Allopathy ClinicalOS',
      debugShowCheckedModeBanner: false,
      theme: VeayosTheme.light(),
      darkTheme: VeayosTheme.dark(),
      themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      routerConfig: router,
    );
  }
}
