import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/core/app_features.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/training_chart_providers.dart';
import 'package:nutrition_app/features/training/widgets/training_charts.dart';

import '../../helpers/test_db.dart';

final now = DateTime(2027, 2, 10, 12); // Wednesday

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}

Widget app(AppDatabase db, {bool enabled = true}) => ProviderScope(
  overrides: [
    databaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(() => now),
    featureEnabledProvider.overrideWith(
      (ref, f) => f == AppFeature.training ? enabled : true,
    ),
  ],
  child: const MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: TrainingCharts())),
  ),
);

Future<void> addRun(
  AppDatabase db,
  int id,
  String day,
  double km,
  int secs, {
  double? hr,
  String? zones,
}) => db
    .into(db.trainingActivities)
    .insert(
      TrainingActivitiesCompanion.insert(
        id: Value(id),
        dayKey: day,
        startTime: DateTime.parse(day),
        kind: 0,
        name: 'Run',
        movingSeconds: secs,
        distanceKm: Value(km),
        avgHeartRate: Value(hr),
        zoneSecondsJson: Value(zones),
        syncedAt: now,
      ),
    );

Future<void> addLift(AppDatabase db) async {
  await db
      .into(db.trainingActivities)
      .insert(
        TrainingActivitiesCompanion.insert(
          id: const Value(100),
          dayKey: '2027-02-02',
          startTime: DateTime(2027, 2, 2),
          kind: 1,
          name: 'Lift',
          movingSeconds: 3600,
          syncedAt: now,
        ),
      );
  await db
      .into(db.liftSets)
      .insert(
        LiftSetsCompanion.insert(
          activityId: 100,
          dayKey: '2027-02-02',
          exerciseName: 'Squat',
          setNumber: 1,
          weightKg: 100,
          reps: 5,
        ),
      );
}

void main() {
  windowTests();
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, {bool enabled = true}) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(db, enabled: enabled));
    await settle(tester);
  }

  testWidgets('draws every chart when there is data', (tester) async {
    const easy = '[100,800,100,0,0]';
    await addRun(db, 1, '2027-01-20', 6, 2100, hr: 140, zones: easy);
    await addRun(db, 2, '2027-01-27', 8, 2800, hr: 142, zones: easy);
    await addRun(db, 3, '2027-02-03', 3.0, 840, hr: 175);
    await addLift(db);
    await pump(tester);
    for (final k in [
      'kmChart',
      'paceChart',
      'zonesChart',
      'ormChart',
      'volumeChart',
      'trialChart',
    ]) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
    expect(find.text('14:00'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('runs without zones or lifts only show km', (tester) async {
    await addRun(db, 1, '2027-02-03', 6, 2100);
    await pump(tester);
    expect(find.byKey(const Key('kmChart')), findsOneWidget);
    expect(find.byKey(const Key('paceChart')), findsNothing);
    expect(find.byKey(const Key('zonesChart')), findsNothing);
    expect(find.byKey(const Key('ormChart')), findsNothing);
    expect(find.byKey(const Key('volumeChart')), findsNothing);
    expect(find.byKey(const Key('trialChart')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('no training data shows nothing', (tester) async {
    await pump(tester);
    expect(find.text('Training'), findsNothing);
    expect(find.byType(Card), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('feature off hides everything even with data', (tester) async {
    await addRun(db, 1, '2027-02-03', 6, 2100);
    await addLift(db);
    await pump(tester, enabled: false);
    expect(find.byType(Card), findsNothing);
    expect(find.text('Training'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}

void windowTests() {
  test('the chart window follows the clock after it is invalidated', () async {
    var now = DateTime(2027, 1, 9, 12); // Saturday, week of Sun 2027-01-03
    final container = ProviderContainer(
      overrides: [clockProvider.overrideWithValue(() => now)],
    );
    addTearDown(container.dispose);
    expect(container.read(trainingChartWindowProvider).$1.last, '2027-01-03');
    now = DateTime(2027, 1, 12, 12); // next week
    expect(container.read(trainingChartWindowProvider).$1.last, '2027-01-03');
    container.invalidate(trainingChartWindowProvider);
    expect(container.read(trainingChartWindowProvider).$1.last, '2027-01-10');
  });
}
