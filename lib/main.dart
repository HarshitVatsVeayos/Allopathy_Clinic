// File: lib/main.dart
// Purpose: Application entry point launching the VEAYOS design-system preview.

import 'package:flutter/material.dart';

import 'core/preview/component_preview_screen.dart';
import 'core/theme/veayos_theme.dart';

void main() {
  runApp(const VeayosApp());
}

/// Root widget for VEAYOS Allopathy ClinicalOS.
class VeayosApp extends StatefulWidget {
  /// Creates the root [VeayosApp].
  const VeayosApp({super.key});

  @override
  State<VeayosApp> createState() => _VeayosAppState();
}

class _VeayosAppState extends State<VeayosApp> {
  bool _isDarkMode = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VEAYOS Allopathy ClinicalOS',
      debugShowCheckedModeBanner: false,
      theme: VeayosTheme.light(),
      darkTheme: VeayosTheme.dark(),
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: ComponentPreviewScreen(
        isDarkMode: _isDarkMode,
        onToggleTheme: (value) => setState(() => _isDarkMode = value),
      ),
    );
  }
}
