import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/plan_repository.dart';
import 'package:nutrition_app/features/training/training_repository.dart';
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

  group('session checkbox', () {
    const id = '2027-01-06|Long run|';
    final box = find.byKey(const Key('sessionCheck|$id'));

    Future<void> logRun() => db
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

    bool checked(WidgetTester t) => t.widget<Checkbox>(box).value!;

    testWidgets('is unchecked with no workout', (tester) async {
      await tester.pumpWidget(app(db, wed));
      await settle(tester);
      expect(box, findsOneWidget);
      expect(checked(tester), isFalse);
    });

    testWidgets('checks itself when the workout exists', (tester) async {
      await logRun();
      await tester.pumpWidget(app(db, wed));
      await settle(tester);
      expect(checked(tester), isTrue);
      expect(find.byKey(const Key('sessionDone')), findsOneWidget);
    });

    testWidgets('tap unchecks an auto-checked session and persists', (
      tester,
    ) async {
      await logRun();
      await tester.pumpWidget(app(db, wed));
      await settle(tester);
      await tester.tap(box);
      await settle(tester);
      expect(checked(tester), isFalse);
      expect(find.byKey(const Key('sessionTodo')), findsOneWidget);
      expect(await readSessionOverrides(db), {id: false});
      // Still unchecked after a rebuild from the database.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(db, wed));
      await settle(tester);
      expect(checked(tester), isFalse);
    });

    testWidgets('tap checks an unchecked session, and tapping again clears '
        'the override', (tester) async {
      await tester.pumpWidget(app(db, wed));
      await settle(tester);
      await tester.tap(box);
      await settle(tester);
      expect(checked(tester), isTrue);
      expect(await readSessionOverrides(db), {id: true});
      await tester.tap(box);
      await settle(tester);
      expect(checked(tester), isFalse);
      expect(await readSessionOverrides(db), isEmpty);
    });

    testWidgets('back to the automatic value removes the key', (tester) async {
      await logRun();
      await tester.pumpWidget(app(db, wed));
      await settle(tester);
      await tester.tap(box); // manual false
      await settle(tester);
      await tester.tap(box); // equals automatic (true)
      await settle(tester);
      expect(checked(tester), isTrue);
      expect(await readSessionOverrides(db), isEmpty);
    });

    testWidgets('a manual check survives with no workout', (tester) async {
      await writeTrainingKey(db, '$sessionDonePrefix$id', '1');
      await tester.pumpWidget(app(db, wed));
      await settle(tester);
      expect(checked(tester), isTrue);
      expect(find.byKey(const Key('sessionDone')), findsOneWidget);
    });

    testWidgets('a stale key for a gone session is ignored', (tester) async {
      await writeTrainingKey(db, '${sessionDonePrefix}2020-01-01|Old|', '1');
      await tester.pumpWidget(app(db, wed));
      await settle(tester);
      expect(checked(tester), isFalse);
    });

    testWidgets('no overflow on a narrow screen', (tester) async {
      tester.view.physicalSize = const Size(260, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(db, wed));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(box, findsOneWidget);
    });

    testWidgets('nothing when there are no sessions', (tester) async {
      await skipDay(db, '2027-01-06', wed);
      await tester.pumpWidget(app(db, wed));
      await settle(tester);
      expect(find.byType(Checkbox), findsNothing);
    });
  });
}
