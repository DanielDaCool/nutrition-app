import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/domain/models.dart';
import 'package:nutrition_app/features/food/food_providers.dart';
import 'package:nutrition_app/features/food/screens/add_food_screen.dart';
import 'package:nutrition_app/features/food/screens/describe_food_screen.dart';

import '../../../helpers/test_db.dart';
import '../meals_section_test.dart' show settle;

const _day = '2026-09-25';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  /// A home screen that opens AddFoodScreen for lunch.
  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => DateTime(2026, 9, 25, 12)),
          foodHttpClientProvider.overrideWithValue(
            MockClient((_) => throw StateError('no network in tests')),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const AddFoodScreen(dayKey: _day, meal: Meal.lunch),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('describe-button')));
    await settle(tester);
    expect(find.byType(DescribeFoodScreen), findsOneWidget);
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('describe-field')), text);
    await tester.pump(describeDebounce + const Duration(milliseconds: 50));
    await tester.pump();
  }

  Finder rich(String text) => find.textContaining(text, findRichText: true);

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  TextDirection fieldDirection(WidgetTester tester) => tester
      .widget<TextField>(find.byKey(const Key('describe-field')))
      .textDirection!;

  testWidgets('the field flows RTL for Hebrew and LTR for English', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(fieldDirection(tester), TextDirection.ltr);

    await tester.enterText(find.byKey(const Key('describe-field')), 'ב');
    await tester.pump();
    expect(fieldDirection(tester), TextDirection.rtl);
    await type(tester, '2 ביצים');
    expect(fieldDirection(tester), TextDirection.rtl);

    // First strong letter decides, not digits.
    await type(tester, '2 eggs ביצים');
    expect(fieldDirection(tester), TextDirection.ltr);
    await type(tester, 'ביצים and eggs');
    expect(fieldDirection(tester), TextDirection.rtl);

    await tester.tap(find.byTooltip('Clear'));
    await tester.pump();
    expect(fieldDirection(tester), TextDirection.ltr);
    await finish(tester);
  });

  testWidgets('Hebrew input shows the Hebrew food name and units', (
    tester,
  ) async {
    await pumpApp(tester);
    await type(tester, '2 כף חומוס ושתי ביצים');
    expect(rich('חומוס'), findsWidgets);
    expect(rich('ביצה'), findsOneWidget);
    expect(rich('Egg'), findsNothing);
    expect(rich('Hummus'), findsNothing);
    expect(find.textContaining('2 כפות'), findsWidgets);
    expect(rich('"2 כפות חומוס"'), findsOneWidget);

    // What gets saved is still the built-in (English) name.
    await tester.tap(find.byKey(const Key('describe-add')));
    await settle(tester);
    final foods = (await tester.runAsync(() => db.select(db.foods).get()))!;
    expect(foods.map((f) => f.name), containsAll(['Egg', 'Hummus (spread)']));
  });

  testWidgets('English input keeps the English names', (tester) async {
    await pumpApp(tester);
    await type(tester, '2 eggs');
    expect(rich('Egg'), findsOneWidget);
    expect(rich('ביצה'), findsNothing);
    await finish(tester);
  });

  testWidgets('a Hebrew typo is shown as a best guess', (tester) async {
    await pumpApp(tester);
    await type(tester, '2 חומוז');
    expect(rich('חומוס'), findsWidgets);
    expect(
      find.text('Best guess for the food. Tap it to change.'),
      findsOneWidget,
    );
    await finish(tester);
  });

  testWidgets('"או" lists both foods and asks which to remove', (tester) async {
    await pumpApp(tester);
    await type(tester, 'אורז או עוף');
    expect(
      find.text('You wrote "or". Remove the one you did not eat.'),
      findsNWidgets(2),
    );
    await finish(tester);
  });

  testWidgets('a stray ו does not add a phantom row', (tester) async {
    await pumpApp(tester);
    await type(tester, 'גבינה ורודה');
    // One row to remove, not a cheese row plus a phantom "Didn't catch".
    expect(find.byTooltip('Remove'), findsOneWidget);
    await type(tester, 'ביצה וסשימי');
    expect(find.byTooltip('Remove'), findsNWidgets(2));
    await finish(tester);
  });

  testWidgets('the explanation line is Hebrew for Hebrew input only', (
    tester,
  ) async {
    await pumpApp(tester);
    await type(tester, '5 כפות חומוס');
    expect(find.textContaining('ערכים טיפוסיים'), findsOneWidget);
    expect(find.textContaining('typical values'), findsNothing);
    expect(find.textContaining('כפות ×'), findsOneWidget);

    await type(tester, '5 tbsp hummus');
    expect(find.textContaining('typical values'), findsOneWidget);
    expect(find.textContaining('ערכים טיפוסיים'), findsNothing);
    await finish(tester);
  });
}
