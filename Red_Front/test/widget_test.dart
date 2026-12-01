import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:red_drones/main.dart';

void main() {
  testWidgets('shows the redesigned Xpert Community login',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const XpertCommunityApp(testHome: LoginPage()),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(find.textContaining('Google'), findsNothing);
    expect(find.textContaining('Apple'), findsNothing);
  });
}
