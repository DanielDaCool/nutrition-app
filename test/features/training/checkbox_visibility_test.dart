// The per-session checkbox must show on a real install: one upgraded from an
// older build (saved regular week with run times, saved settings), with the
// real feature gate, at large text, on a narrow screen and in the dark theme.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/app/theme.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/plan_repository.dart';
import 'package:nutrition_app/features/training/training_kinds.dart';
import 'package:nutrition_app/features/training/training_repository.dart';
import 'package:nutrition_app/features/training/training_screen.dart';
import 'package:nutrition_app/features/training/widgets/today_workout_card.dart';

import '../../helpers/test_db.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}

/// What v0.3.1 saved: runs with a clock time ('t'), lifts with times, an old
/// label-free shape, plus saved settings, end date and a one-week override.
const _oldWeek =
    '{"v":1,"lifts":["Legs","Shoulders + arms","Chest + back"],"versions":['
    '{"from":"0000-00-00","days":{'
    '"7":[{"k":"lift","n":"Legs","t":"07:00"}],'
    '"1":[{"k":"lift","n":"Shoulders + arms"}],'
    '"2":[{"k":"lift","n":"Chest + back"}],'
    '"3":[{"k":"long","t":"18:30"}],'
    '"4":[{"k":"lift","n":"Shoulders + arms"}],'
    '"5":[{"k":"run2","t":"17:30"}],'
    '"6":[{"k":"lift","n":"Chest + back"}]}}]}';

Future<void> oldInstall(AppDatabase db) async {
  await writeTrainingKey(db, TrainingKeys.week, _oldWeek);
  await writeTrainingKey(db, TrainingKeys.planStyle, 'easyOnly');
  await writeTrainingKey(db, TrainingKeys.endDate, '2027-04-10');
  await writeTrainingKey(db, TrainingKeys.timeTrial, '1');
  await writeTrainingKey(db, TrainingKeys.startKm, '6.0');
  await writeTrainingKey(db, TrainingKeys.notifyTime, '07:00');
  await skipDay(db, '2027-01-08', DateTime(2027, 1, 6));
}

/// The real feature gate (nothing overridden but db and clock).
Widget realGateApp(
  AppDatabase db,
  DateTime now,
  Widget home, {
  double textScale = 1,
  ThemeData? theme,
}) => ProviderScope(
  overrides: [
    databaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(() => now),
  ],
  child: MaterialApp(
    theme: theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: home,
  ),
);

Widget todayHome(DateTime now) => Scaffold(
  body: ListView(children: [TodayWorkoutCard(dayKey: dayKeyOf(now))]),
);

String dayKeyOf(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

Finder boxes() => find.byWidgetPredicate(
  (w) => w is Checkbox && w.key.toString().contains('sessionCheck|'),
);

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  void size(WidgetTester t, double w, double h) {
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
  }

  group('upgraded install, real feature gate', () {
    testWidgets('Today card on a long-run day has a visible checkbox', (
      tester,
    ) async {
      await oldInstall(db);
      final wed = DateTime(2027, 1, 6, 9);
      await tester.pumpWidget(realGateApp(db, wed, todayHome(wed)));
      await settle(tester);
      expect(find.byKey(const Key('todayWorkoutCard')), findsOneWidget);
      expect(boxes(), findsOneWidget);
      expect(find.textContaining('18:30'), findsNothing);
    });

    testWidgets('Training week: a box per session, runs and lifts', (
      tester,
    ) async {
      await oldInstall(db);
      size(tester, 800, 3200);
      final wed = DateTime(2027, 1, 6, 9);
      await tester.pumpWidget(realGateApp(db, wed, const TrainingScreen()));
      await settle(tester);
      // Week 2 has 7 sessions, one skipped (Fri run) + next sessions list.
      final inWeek = find.descendant(
        of: find.byKey(const Key('weekView')),
        matching: boxes(),
      );
      expect(inWeek, findsNWidgets(6));
      final upcoming = find.descendant(
        of: find.byKey(const Key('nextSessions')),
        matching: boxes(),
      );
      expect(upcoming, findsWidgets);
    });

    testWidgets('Today card in the last plan week and on plan days', (
      tester,
    ) async {
      await oldInstall(db);
      for (final d in [
        DateTime(2027, 1, 2, 9), // Sat, week 1 (chest + back)
        DateTime(2027, 1, 3, 9), // Sun, week 2 start (legs)
        DateTime(2027, 4, 7, 9), // Wed, last week (long run)
      ]) {
        await tester.pumpWidget(realGateApp(db, d, todayHome(d)));
        await settle(tester);
        expect(boxes(), findsOneWidget, reason: dayKeyOf(d));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('no card on rest day, after the end and before the start', (
      tester,
    ) async {
      await oldInstall(db);
      for (final d in [
        DateTime(2027, 1, 8, 9), // skipped Fri
        DateTime(2027, 4, 11, 9), // after the end
        DateTime(2026, 12, 20, 9), // before the start
      ]) {
        await tester.pumpWidget(realGateApp(db, d, todayHome(d)));
        await settle(tester);
        expect(find.byKey(const Key('todayWorkoutCard')), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('layout', () {
    for (final (name, w, scale) in [
      ('320 px wide', 320.0, 1.0),
      ('text scale 2.0', 800.0, 2.0),
      ('320 px and text scale 2.0', 320.0, 2.0),
    ]) {
      testWidgets('box is on screen and full size at $name', (tester) async {
        await oldInstall(db);
        size(tester, w, 6000);
        final wed = DateTime(2027, 1, 6, 9);
        await tester.pumpWidget(
          realGateApp(
            db,
            wed,
            const TrainingScreen(),
            textScale: scale,
            theme: buildAppTheme(),
          ),
        );
        await settle(tester);
        expect(tester.takeException(), isNull);
        final week = find.descendant(
          of: find.byKey(const Key('weekView')),
          matching: boxes(),
        );
        expect(week, findsNWidgets(6));
        for (final e in week.evaluate()) {
          final r = tester.getRect(find.byWidget(e.widget));
          expect(r.width, greaterThanOrEqualTo(18));
          expect(r.height, greaterThanOrEqualTo(18));
          expect(r.right, lessThanOrEqualTo(w));
          expect(r.left, greaterThanOrEqualTo(0));
        }
      });
    }
  });

  testWidgets('unchecked box has a visible outline in the dark theme', (
    tester,
  ) async {
    final wed = DateTime(2027, 1, 6, 9);
    await tester.pumpWidget(
      realGateApp(db, wed, todayHome(wed), theme: buildAppTheme()),
    );
    await settle(tester);
    final box = tester.widget<Checkbox>(boxes());
    final theme = buildAppTheme();
    final border =
        box.side?.color ??
        theme.checkboxTheme.side?.color ??
        theme.colorScheme.onSurfaceVariant;
    // Against the card color, at least 3:1 (WCAG non-text contrast).
    double lum(Color c) => c.computeLuminance();
    final card = theme.cardTheme.color!;
    final ratio = (lum(border) + 0.05) / (lum(card) + 0.05);
    expect(ratio, greaterThanOrEqualTo(3));
  });
}
