// File: test/widget_test.dart
// Purpose: Widget tests verifying the component preview renders in light and dark modes.

import 'package:allopathy_veayos/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('ComponentPreviewScreen renders all sections and toggles theme', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const VeayosApp());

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
}
