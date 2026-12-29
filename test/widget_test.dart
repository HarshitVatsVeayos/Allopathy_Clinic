// File: test/widget_test.dart
// Purpose: Widget tests for ComponentPreviewScreen and A4 routing/auth shell using fake repositories.

import 'package:allopathy_veayos/core/preview/component_preview_screen.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.session);
  final AuthSession? session;

  @override
  Future<AuthSession?> getCurrentSession() async => session;

  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async =>
      session ??
      const AuthSession(
        userId: 'u1',
        email: 'doc@clinic.test',
        clinicId: 'clinic-a',
        role: ClinicRole.doctor,
      );

  @override
  Future<void> signOut() async {}
}

void main() {
  testWidgets('ComponentPreviewScreen renders all sections and toggles theme', (
    WidgetTester tester,
  ) async {
    var dark = false;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => MaterialApp(
          theme: VeayosTheme.light(),
          darkTheme: VeayosTheme.dark(),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: ComponentPreviewScreen(
            isDarkMode: dark,
            onToggleTheme: (v) => setState(() => dark = v),
          ),
        ),
      ),
    );

    expect(
      find.text('VEAYOS Allopathy ClinicalOS · Component Preview'),
      findsOneWidget,
    );
    expect(find.text('Sign & print'), findsOneWidget);
    expect(find.text('Complete consultation'), findsOneWidget);
    expect(find.text('Light theme'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.text('Dark theme'), findsOneWidget);
  });

  testWidgets('Signed-out VeayosApp routes to LoginScreen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(null)),
        ],
        child: const VeayosApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Staff Sign In'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
  });
}
