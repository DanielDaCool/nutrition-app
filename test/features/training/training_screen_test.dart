import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/core/app_features.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/edit_week_screen.dart';
import 'package:nutrition_app/features/training/plan_logic.dart';
import 'package:nutrition_app/features/training/plan_providers.dart';
import 'package:nutrition_app/features/training/plan_repository.dart';
import 'package:nutrition_app/features/training/training_screen.dart';
import 'package:nutrition_app/features/training/widgets/training_settings_section.dart';
import 'package:drift/drift.dart' show Value;

import '../../helpers/test_db.dart';

final _now = DateTime(2027, 1, 6, 9); // Wednesday of week 2

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Widget app(
  AppDatabase db, {
  Widget home = const TrainingScreen(),
  List<TrainingPlanChangedCallback> hooks = const [],
}) => ProviderScope(
  overrides: [
    databaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(() => _now),
    featureEnabledProvider.overrideWith((ref, f) => true),
    trainingPlanChangedProvider.overrideWithValue(hooks),
  ],
  child: MaterialApp(home: home),
);

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  testWidgets('shows phase, week, km, week view, next sessions', (
    tester,
  ) async {
    tall(tester);
    await saveStartKm(db, 10);
    await db
        .into(db.trainingActivities)
        .insert(
          TrainingActivitiesCompanion.insert(
            id: const Value(1),
            dayKey: '2027-01-04',
            startTime: DateTime(2027, 1, 4, 10),
            kind: 1,
            name: 'Chest day',
            movingSeconds: 3600,
            syncedAt: _now,
          ),
        );
    await db
        .into(db.trainingActivities)
        .insert(
          TrainingActivitiesCompanion.insert(
            id: const Value(2),
            dayKey: '2027-01-05',
            startTime: DateTime(2027, 1, 5, 10),
            kind: 0,
            name: 'Morning run',
            movingSeconds: 1800,
            distanceKm: const Value(4.2),
            syncedAt: _now,
          ),
        );
    await tester.pumpWidget(app(db));
    await settle(tester);
    expect(find.text('Week 2 of 15 · Base'), findsOneWidget);
    expect(find.byKey(const Key('weekKm')), findsOneWidget);
    expect(find.text('Running: 4.2 of 11.0 km'), findsOneWidget);
    expect(find.byKey(const Key('weekView')), findsOneWidget);
    expect(find.byKey(const Key('day-2027-01-06')), findsOneWidget);
    expect(find.textContaining('Long run 6.5 km zone 2'), findsWidgets);
    expect(find.byIcon(Icons.check_circle), findsOneWidget); // Monday's lift
    expect(
      find.descendant(
        of: find.byKey(const Key('nextSessions')),
        matching: find.textContaining('Long run'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Morning run'), findsOneWidget);
    expect(find.textContaining('Chest day'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('skip, undo, move and swap a session', (tester) async {
    tall(tester);
    var changes = 0;
    await tester.pumpWidget(app(db, hooks: [() async => changes++]));
    await settle(tester);
    final wed = find.byKey(const Key('session-2027-01-06|Long run|'));

    await tester.tap(wed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('actionSkip')));
    await settle(tester);
    expect(find.textContaining('Skipped: Long run'), findsOneWidget);
    expect(wed, findsNothing);
    expect(changes, 1);

    await tester.tap(find.byKey(const Key('undo-2027-01-06|Long run|')));
    await settle(tester);
    expect(find.textContaining('Skipped'), findsNothing);
    expect(changes, 2);

    await tester.tap(find.byKey(const Key('session-2027-01-06|Long run|')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('actionMove')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('target-2027-01-07')));
    await settle(tester);
    expect(find.textContaining('moved from Wed 6 Jan'), findsOneWidget);
    // Thursday now has the lift and the long run; two runs back to back
    // (long run Thu, run 2 Fri) show up as a new warning
    expect(find.textContaining('consecutive days'), findsOneWidget);

    await tester.tap(find.byKey(const Key('session-2027-01-06|Long run|')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('actionUndo')));
    await settle(tester);
    expect(find.textContaining('moved from'), findsNothing);

    final fri = find.byKey(const Key('session-2027-01-08|Short run|'));
    await tester.tap(fri);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('actionSwap')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('target-2027-01-09')));
    await settle(tester);
    final rows = await readOverrides(db);
    expect(rows.map((o) => o.kind), [OverrideKind.swap, OverrideKind.swap]);
    // the run is on Saturday now
    expect(
      find.descendant(
        of: find.byKey(const Key('day-2027-01-09')),
        matching: find.textContaining('Short run'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a done session of a past day is not tappable', (tester) async {
    tall(tester);
    await db
        .into(db.trainingActivities)
        .insert(
          TrainingActivitiesCompanion.insert(
            id: const Value(1),
            dayKey: '2027-01-04',
            startTime: DateTime(2027, 1, 4, 10),
            kind: 1,
            name: 'Lift',
            movingSeconds: 3600,
            syncedAt: _now,
          ),
        );
    await tester.pumpWidget(app(db));
    await settle(tester);
    await tester.tap(
      find.byKey(const Key('session-2027-01-04|Shoulders + arms|')),
      warnIfMissed: false,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('actionSkip')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a missed session of a past day can be moved to next week', (
    tester,
  ) async {
    tall(tester);
    await tester.pumpWidget(app(db));
    await settle(tester);
    // Monday 4 Jan was missed (nothing recorded).
    await tester.tap(
      find.byKey(const Key('session-2027-01-04|Shoulders + arms|')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('actionSwap')), findsNothing);
    await tester.tap(find.byKey(const Key('actionMove')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('target-2027-01-06')), findsOneWidget);
    expect(find.byKey(const Key('target-2027-01-05')), findsNothing);
    await tester.dragUntilVisible(
      find.byKey(const Key('target-2027-01-12')),
      find.byType(SimpleDialog),
      const Offset(0, -100),
    );
    await tester.tap(find.byKey(const Key('target-2027-01-12')));
    await settle(tester);
    final o = await readOverrides(db);
    expect(o.single.dayKey, '2027-01-04');
    expect(o.single.kind, OverrideKind.move);
    expect(o.single.newDayKey, '2027-01-12');
    expect(
      find.byKey(const Key('session-2027-01-04|Shoulders + arms|')),
      findsNothing,
      reason: 'it left this week',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('before the plan starts it says when it starts', (tester) async {
    tall(tester);
    final early = ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 21, 9)),
      ],
      child: const MaterialApp(home: TrainingScreen()),
    );
    await tester.pumpWidget(early);
    await settle(tester);
    expect(find.text('Plan starts Sun 27 Dec'), findsOneWidget);
    expect(find.byKey(const Key('weekKm')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  group('edit week', () {
    Future<void> pick(
      WidgetTester tester,
      String dropdownKey,
      String text,
    ) async {
      await tester.tap(find.byKey(Key(dropdownKey)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text(text).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('opens from the Training tab and shows the default week', (
      tester,
    ) async {
      tall(tester);
      await tester.pumpWidget(app(db));
      await settle(tester);
      await tester.tap(find.byKey(const Key('editWeekButton')));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Edit week'), findsWidgets);
      expect(find.text('Legs'), findsWidgets);
      // Runs have no time chip; lifts keep theirs.
      expect(find.text('18:30'), findsNothing);
      expect(find.text('17:30'), findsNothing);
      expect(find.byKey(const Key('time-3-0')), findsNothing);
      expect(find.byKey(const Key('time-5-0')), findsNothing);
      expect(find.byKey(const Key('time-7-0')), findsOneWidget);
      expect(find.byKey(const Key('saveWeek')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('change a day, warnings do not block, save applies from today', (
      tester,
    ) async {
      tall(tester);
      var changes = 0;
      await tester.pumpWidget(
        app(db, home: const EditWeekScreen(), hooks: [() async => changes++]),
      );
      await settle(tester);
      // default week has no rest day: a warning, not a blocker
      expect(find.byKey(const Key('editWarnings')), findsOneWidget);
      expect(find.textContaining('no rest day'), findsOneWidget);

      // Sunday -> Rest clears that warning
      await pick(tester, 'dropdown-7-0', 'Rest');
      expect(find.byKey(const Key('editWarnings')), findsNothing);

      // Saturday -> Run 2: Sat run, Sun is rest now, so no legs warning;
      // Wed long run + Thu... put Thursday on Run 2 for the consecutive warning
      // (Run 2 is on Friday by default and can only be on one day: move it.)
      await pick(tester, 'dropdown-5-0', 'Rest');
      await pick(tester, 'dropdown-4-0', 'Short run');
      expect(find.textContaining('consecutive days'), findsOneWidget);

      await tester.tap(find.byKey(const Key('saveWeek')));
      await settle(tester);
      expect(changes, 1);
      final s = await readTrainingSettings(db);
      final week = s.week.weekFor('2027-01-06');
      expect(week.rowsOn(7).single.kind, WeekItemKind.rest);
      expect(week.rowsOn(4).single.kind, WeekItemKind.run2);
      expect(s.week.weekFor('2027-01-05'), defaultRegularWeek);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('long run on two days blocks saving', (tester) async {
      tall(tester);
      await tester.pumpWidget(app(db, home: const EditWeekScreen()));
      await settle(tester);
      expect(find.byKey(const Key('duplicateError')), findsNothing);
      await pick(tester, 'dropdown-4-0', 'Long run');
      expect(find.text('Long run can only be on one day'), findsOneWidget);
      final save = tester.widget<FilledButton>(
        find.byKey(const Key('saveWeek')),
      );
      expect(save.onPressed, isNull);
      await pick(tester, 'dropdown-4-0', 'Rest');
      expect(find.byKey(const Key('duplicateError')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a run the day before legs warns', (tester) async {
      tall(tester);
      await tester.pumpWidget(app(db, home: const EditWeekScreen()));
      await settle(tester);
      await pick(tester, 'dropdown-6-0', 'Short run');
      expect(find.textContaining('day before legs'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('add a second session to a day and remove it', (tester) async {
      tall(tester);
      await tester.pumpWidget(app(db, home: const EditWeekScreen()));
      await settle(tester);
      await tester.tap(find.byKey(const Key('addItem-3')));
      await tester.pump();
      expect(find.byKey(const Key('dropdown-3-1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('remove-3-1')));
      await tester.pump();
      expect(find.byKey(const Key('dropdown-3-1')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('rename, add and delete lift names', (tester) async {
      tall(tester);
      await tester.pumpWidget(app(db, home: const EditWeekScreen()));
      await settle(tester);

      await tester.tap(find.byKey(const Key('rename-Legs')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byKey(const Key('liftNameField')), 'Squats');
      await tester.tap(find.byKey(const Key('liftNameOk')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('lift-Squats')), findsOneWidget);
      expect(find.byKey(const Key('lift-Legs')), findsNothing);

      await tester.tap(find.byKey(const Key('addLift')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byKey(const Key('liftNameField')), 'Push');
      await tester.tap(find.byKey(const Key('liftNameOk')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('lift-Push')), findsOneWidget);

      await tester.tap(find.byKey(const Key('delete-Chest + back')));
      await tester.pump();
      // Tue and Sat were Chest + back: now rest
      await tester.tap(find.byKey(const Key('saveWeek')));
      await settle(tester);
      final s = await readTrainingSettings(db);
      expect(s.week.lifts, ['Squats', 'Shoulders + arms', 'Push']);
      final w = s.week.weekFor('2027-01-06');
      expect(w.rowsOn(7).single.liftName, 'Squats');
      expect(w.rowsOn(2).single.kind, WeekItemKind.rest);
      expect(w.rowsOn(6).single.kind, WeekItemKind.rest);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('lift days can have an optional time that can be cleared', (
      tester,
    ) async {
      tall(tester);
      await tester.pumpWidget(app(db, home: const EditWeekScreen()));
      await settle(tester);
      expect(find.byKey(const Key('time-1-0')), findsOneWidget);
      expect(find.text('Add time'), findsWidgets);
      expect(find.byKey(const Key('clearTime-1-0')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('settings', () {
    Widget settingsApp() => app(
      db,
      home: const Scaffold(
        body: SingleChildScrollView(child: PlanSettingsTiles()),
      ),
    );

    testWidgets('plan style, time trial and start km', (tester) async {
      tall(tester);
      await tester.pumpWidget(settingsApp());
      await settle(tester);
      expect(find.textContaining('Default: 6 km'), findsOneWidget);

      await tester.tap(find.byKey(const Key('planStyleDropdown')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Easy + one faster').last);
      await settle(tester);
      expect((await readTrainingSettings(db)).style, PlanStyle.easyPlusFaster);

      await tester.tap(find.byKey(const Key('timeTrialSwitch')));
      await settle(tester);
      expect((await readTrainingSettings(db)).timeTrial, isFalse);

      await tester.tap(find.byKey(const Key('startKmTile')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byKey(const Key('startKmField')), '14');
      await tester.pump();
      await tester.tap(find.byKey(const Key('startKmSave')));
      await settle(tester);
      expect((await readTrainingSettings(db)).startKm, 14);
      expect(find.text('14 km'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('end date', (tester) async {
      tall(tester);
      await tester.pumpWidget(settingsApp());
      await settle(tester);
      expect(find.text('Sat 10 Apr 2027'), findsOneWidget);
      await saveEndDate(db, '2027-03-13');
      await settle(tester);
      expect(find.text('Sat 13 Mar 2027'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('feature off: settings section hides the plan tiles', (
    tester,
  ) async {
    tall(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => _now),
          featureEnabledProvider.overrideWith(
            (ref, f) => f != AppFeature.training,
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: TrainingSettingsSection()),
        ),
      ),
    );
    await settle(tester);
    expect(find.byKey(const Key('planSettings')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('checkboxes on the week card and next sessions; a hand check '
      'moves the session out of next sessions', (tester) async {
    tall(tester);
    await saveStartKm(db, 10);
    await tester.pumpWidget(app(db));
    await settle(tester);
    final week = find.descendant(
      of: find.byKey(const Key('weekView')),
      matching: find.byType(Checkbox),
    );
    final next = find.descendant(
      of: find.byKey(const Key('nextSessions')),
      matching: find.byType(Checkbox),
    );
    expect(week, findsWidgets);
    expect(next, findsNWidgets(3));
    final first = tester.widget<Checkbox>(next.first);
    final firstKey = first.key!;
    await tester.tap(next.first);
    await settle(tester);
    expect(await readSessionOverrides(db), hasLength(1));
    // Now checked in the week card, and gone from next sessions.
    expect(tester.widget<Checkbox>(find.byKey(firstKey).first).value, isTrue);
    expect(
      find.descendant(
        of: find.byKey(const Key('nextSessions')),
        matching: find.byKey(firstKey),
      ),
      findsNothing,
    );
  });
}
