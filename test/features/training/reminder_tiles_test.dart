import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/core/app_features.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/calendar_sync.dart';
import 'package:nutrition_app/features/training/plan_logic.dart';
import 'package:nutrition_app/features/training/plan_providers.dart';
import 'package:nutrition_app/features/training/plan_repository.dart';
import 'package:nutrition_app/features/training/training_kinds.dart';
import 'package:nutrition_app/features/training/training_repository.dart';
import 'package:nutrition_app/features/training/widgets/training_settings_section.dart';

import '../../helpers/test_db.dart';
import 'reminders_test.dart' show FakeCalendar, FakeNotifier;

final _now = DateTime(2027, 1, 6, 5); // before 07:00: nothing posts

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}

Widget app(
  AppDatabase db, {
  bool trainingOn = true,
  FakeNotifier? notifier,
  CalendarGateway? calendar,
}) => ProviderScope(
  overrides: [
    databaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(() => _now),
    featureEnabledProvider.overrideWith(
      (ref, f) => f != AppFeature.training || trainingOn,
    ),
    sessionNotifierProvider.overrideWithValue(notifier ?? FakeNotifier()),
    calendarGatewayProvider.overrideWithValue(calendar),
  ],
  child: const MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(child: TrainingSettingsSection()),
    ),
  ),
);

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  testWidgets('switch turns the reminder on and shows its time', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(db));
    await settle(tester);
    expect(find.byKey(const Key('notifyTimeTile')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('notifySwitch')));
    await tester.tap(find.byKey(const Key('notifySwitch')));
    await settle(tester);
    expect(await readTrainingKey(db, TrainingKeys.notifyEnabled), '1');
    expect(find.byKey(const Key('notifyTimeTile')), findsOneWidget);
    expect(find.text('07:00'), findsOneWidget);
  });

  testWidgets('refused permission keeps it off', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(db, notifier: FakeNotifier()..allow = false));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('notifySwitch')));
    await tester.tap(find.byKey(const Key('notifySwitch')));
    await settle(tester);
    expect(await readTrainingKey(db, TrainingKeys.notifyEnabled), isNull);
    expect(find.textContaining('Allow notifications'), findsOneWidget);
  });

  testWidgets('calendar row is hidden without a calendar API', (tester) async {
    await tester.pumpWidget(app(db));
    await settle(tester);
    expect(find.byKey(const Key('calendarTile')), findsNothing);
  });

  testWidgets('calendar row picks a calendar and writes events', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final cal = FakeCalendar();
    // Runs have no time, so events come from a timed lift.
    await writeRegularWeek(
      db,
      today: '2000-01-01',
      week: const RegularWeek({
        3: [WeekItem.lift('Legs', time: '18:30')],
      }),
      lifts: ['Legs'],
    );
    await tester.pumpWidget(app(db, calendar: cal));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('calendarTile')));
    await tester.tap(find.byKey(const Key('calendarTile')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('calendar-c1')));
    await settle(tester);
    expect(await readTrainingKey(db, TrainingKeys.calendarId), 'c1');
    expect(cal.events, isNotEmpty);
  });

  testWidgets('with the feature off no reminder or calendar rows show', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(db, trainingOn: false, calendar: FakeCalendar()),
    );
    await settle(tester);
    expect(find.byKey(const Key('notifySwitch')), findsNothing);
    expect(find.byKey(const Key('calendarTile')), findsNothing);
  });
}
