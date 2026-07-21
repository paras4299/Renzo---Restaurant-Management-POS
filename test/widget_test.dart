// Basic smoke test for Renzo POS.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('App scaffolding renders', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('Renzo'))),
      ),
    );
    expect(find.text('Renzo'), findsOneWidget);
  });
}
