import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/plan_repository.dart';
import 'package:nutrition_app/features/training/widgets/today_workout_card.dart';

import '../../helpers/test_db.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}

Widget app(AppDatabase db, DateTime now, {bool enabled = true}) =>
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        featureEnabledProvider.overrideWith((ref, f) => enabled),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: ListView(children: [TodayWorkoutCard(dayKey: dayKeyFor(now))]),
        ),
      ),
    );

String dayKeyFor(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  final wed = DateTime(2027, 1, 6, 9); // long run day, week 2

  testWidgets('shows the long run, pace and no time', (tester) async {
    await tester.pumpWidget(app(db, wed));
    await settle(tester);
    expect(find.byKey(const Key('todayWorkoutCard')), findsOneWidget);
    expect(find.textContaining('Long run'), findsOneWidget);
    expect(find.textContaining('km zone 2'), findsOneWidget);
    expect(find.textContaining('18:30'), findsNothing);
    expect(find.textContaining('null'), findsNothing);
    expect(find.textContaining('(starting guess)'), findsOneWidget);
    expect(find.byKey(const Key('sessionTodo')), findsOneWidget);
  });

  testWidgets('shows a check once a run is logged', (tester) async {
    await db
        .into(db.trainingActivities)
        .insert(
          TrainingActivitiesCompanion.insert(
            id: const Value(1),
            dayKey: '2027-01-06',
            startTime: DateTime(2027, 1, 6, 8),
            kind: 0,
            name: 'Morning run',
            movingSeconds: 1800,
            distanceKm: const Value(5),
            syncedAt: wed,
          ),
        );
    await tester.pumpWidget(app(db, wed));
    await settle(tester);
    expect(find.byKey(const Key('sessionDone')), findsOneWidget);
    expect(find.byKey(const Key('sessionTodo')), findsNothing);
  });

  testWidgets('hidden on a rest day (session skipped)', (tester) async {
    await skipDay(db, '2027-01-06', wed);
    await tester.pumpWidget(app(db, wed));
    await settle(tester);
    expect(find.byKey(const Key('todayWorkoutCard')), findsNothing);
  });

  testWidgets('hidden before the plan starts', (tester) async {
    await tester.pumpWidget(app(db, DateTime(2026, 12, 23, 9)));
    await settle(tester);
    expect(find.byKey(const Key('todayWorkoutCard')), findsNothing);
  });

  testWidgets('hidden when the feature is off', (tester) async {
    await tester.pumpWidget(app(db, wed, enabled: false));
    await settle(tester);
    expect(find.byKey(const Key('todayWorkoutCard')), findsNothing);
    expect(find.textContaining('Long run'), findsNothing);
  });
}
