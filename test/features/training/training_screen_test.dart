import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/training/training_screen.dart';

void main() {
  testWidgets('shows the placeholder', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: TrainingScreen()));
    expect(find.text('Training'), findsOneWidget);
    expect(find.text('Training plan coming soon'), findsOneWidget);
  });
}
