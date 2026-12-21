import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/plan_logic.dart';
import 'package:nutrition_app/features/training/plan_providers.dart';
import 'package:nutrition_app/features/training/plan_repository.dart';
import 'package:nutrition_app/features/training/training_kinds.dart';
import 'package:nutrition_app/features/training/training_repository.dart';

import '../../helpers/test_db.dart';

final _now = DateTime(2027, 1, 6, 9); // Wednesday, week 2

Future<void> addActivity(
  AppDatabase db,
  int id,
  String dayKey,
  TrainingActivityKind kind, {
  double? km,
}) => db
    .into(db.trainingActivities)
    .insert(
      TrainingActivitiesCompanion.insert(
        id: Value(id),
        dayKey: dayKey,
        startTime: DateTime.parse('${dayKey}T10:00:00'),
        kind: kind.index,
        name: kind.name,
        movingSeconds: 3000,
        distanceKm: Value(km),
        syncedAt: _now,
      ),
    );

ProviderContainer container(
  AppDatabase db, {
  List<TrainingPlanChangedCallback>? hooks,
}) {
  final c = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => _now),
      if (hooks != null) trainingPlanChangedProvider.overrideWithValue(hooks),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  test('defaults when nothing is stored', () async {
    final s = await readTrainingSettings(db);
    expect(s.style, PlanStyle.easyOnly);
    expect(s.endDayKey, '2027-04-10');
    expect(s.timeTrial, isTrue);
    expect(s.startKm, isNull);
    expect(s.notifyTime, '07:00');
    expect(s.week.weekFor('2027-01-06'), defaultRegularWeek);
    expect(s.week.lifts, defaultLiftNames);
  });

  test('settings round trip; bad values fall back', () async {
    await savePlanStyle(db, PlanStyle.easyPlusFaster);
    await saveEndDate(db, '2027-03-13');
    await saveTimeTrial(db, false);
    await saveStartKm(db, 12.5);
    await saveNotifyTime(db, '06:30');
    var s = await readTrainingSettings(db);
    expect(s.style, PlanStyle.easyPlusFaster);
    expect(s.endDayKey, '2027-03-13');
    expect(s.timeTrial, isFalse);
    expect(s.startKm, 12.5);
    expect(s.notifyTime, '06:30');
    await saveStartKm(db, null);
    await writeTrainingKey(db, TrainingKeys.endDate, 'nope');
    await writeTrainingKey(db, TrainingKeys.planStyle, 'bogus');
    s = await readTrainingSettings(db);
    expect(s.startKm, isNull);
    expect(s.endDayKey, defaultPlanEndDayKey);
    expect(s.style, PlanStyle.easyOnly);
  });

  test('saving the regular week applies from today, past stays', () async {
    const mine = RegularWeek({
      7: [WeekItem.lift('Push')],
      3: [WeekItem.longRun(time: '07:00')],
    });
    await writeRegularWeek(
      db,
      today: '2027-01-06',
      week: mine,
      lifts: ['Push'],
    );
    final s = await readTrainingSettings(db);
    expect(s.week.lifts, ['Push']);
    expect(s.week.weekFor('2027-01-05'), defaultRegularWeek);
    expect(s.week.weekFor('2027-01-06'), mine);
    expect((await readTrainingKey(db, TrainingKeys.week)), contains('"Push"'));
  });

  test(
    'saving drops one-week changes from today on, keeps older ones',
    () async {
      await skipDay(db, '2027-01-04', _now);
      await skipDay(db, '2027-01-08', _now);
      await writeRegularWeek(
        db,
        today: '2027-01-06',
        week: defaultRegularWeek,
        lifts: defaultLiftNames,
      );
      final o = await readOverrides(db);
      expect(o.map((x) => x.dayKey), ['2027-01-04']);
    },
  );

  test('skip, move, swap and undo', () async {
    await skipDay(db, '2027-01-08', _now);
    await moveDay(db, '2027-01-06', '2027-01-07', _now);
    var o = {for (final x in await readOverrides(db)) x.dayKey: x};
    expect(o['2027-01-08']!.kind, OverrideKind.skip);
    expect(o['2027-01-06']!.kind, OverrideKind.move);
    expect(o['2027-01-06']!.newDayKey, '2027-01-07');

    // re-doing a day replaces its row (one row per day)
    await skipDay(db, '2027-01-06', _now);
    expect(
      (await readOverrides(db)).where((x) => x.dayKey == '2027-01-06').length,
      1,
    );

    await swapDays(db, '2027-01-09', '2027-01-10', _now);
    o = {for (final x in await readOverrides(db)) x.dayKey: x};
    expect(o['2027-01-09']!.newDayKey, '2027-01-10');
    expect(o['2027-01-10']!.newDayKey, '2027-01-09');

    await clearOverride(db, '2027-01-09');
    o = {for (final x in await readOverrides(db)) x.dayKey: x};
    expect(o.containsKey('2027-01-09'), isFalse);
    expect(o.containsKey('2027-01-10'), isFalse, reason: 'partner row too');
    expect(o.containsKey('2027-01-08'), isTrue);
  });

  test('auto start km: last full week before week 1, else 10', () async {
    expect(await watchAutoStartKm(db).first, isNull);
    await addActivity(db, 1, '2026-12-21', TrainingActivityKind.run, km: 6);
    await addActivity(db, 2, '2026-12-26', TrainingActivityKind.run, km: 4.5);
    await addActivity(db, 3, '2026-12-27', TrainingActivityKind.run, km: 20);
    await addActivity(db, 4, '2026-12-23', TrainingActivityKind.lift);
    expect(await watchAutoStartKm(db).first, 10.5);
  });

  test(
    'actions run the changed hooks and a failing hook is harmless',
    () async {
      var calls = 0;
      final c = container(
        db,
        hooks: [
          () async => calls++,
          () async => throw StateError('boom'),
          () async => calls++,
        ],
      );
      final a = c.read(trainingPlanActionsProvider);
      await a.skip('2027-01-08');
      await a.move('2027-01-09', '2027-01-10');
      await a.swap('2027-01-06', '2027-01-07');
      await a.undo('2027-01-08');
      await a.setStyle(PlanStyle.easyPlusFaster);
      await a.setEndDate('2027-03-13');
      await a.setTimeTrial(false);
      await a.setStartKm(8);
      await a.setNotifyTime('06:45');
      await a.saveRegularWeek(defaultRegularWeek, defaultLiftNames);
      expect(calls, 20);
      expect((await readTrainingSettings(db)).startKm, 8);
    },
  );

  group('training view', () {
    Future<TrainingView> view(ProviderContainer c) async {
      final sub = c.listen(trainingViewProvider, (_, _) {});
      for (var i = 0; i < 50; i++) {
        final v = c.read(trainingViewProvider);
        if (v.hasValue) return v.value!;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      sub.close();
      throw StateError('view never loaded: ${c.read(trainingViewProvider)}');
    }

    test('week, targets and upcoming sessions', () async {
      final v = await view(container(db));
      expect(v.today, '2027-01-06');
      expect(v.week.weekNumber, 2);
      expect(v.week.weekStart, '2027-01-03');
      expect(v.nextWeek.weekNumber, 3);
      expect(v.upcoming.first.dayKey, '2027-01-06');
      expect(v.upcoming.first.title, 'Long run');
      expect(v.regularWarnings.map((w) => w.kind), [PlanWarningKind.noRestDay]);
      expect(v.newWarnings, isEmpty);
    });

    test('a run on the day marks the run done; km add up', () async {
      await addActivity(db, 1, '2027-01-06', TrainingActivityKind.run, km: 6.2);
      await addActivity(db, 2, '2027-01-03', TrainingActivityKind.lift);
      await addActivity(db, 3, '2027-01-02', TrainingActivityKind.run, km: 9);
      final v = await view(container(db));
      final wed = v.week.days[3].sessions.single;
      expect(v.isDone(wed), isTrue);
      expect(v.isDone(v.week.days[0].sessions.single), isTrue);
      expect(v.isDone(v.week.days[1].sessions.single), isFalse);
      expect(v.doneKm, closeTo(6.2, 1e-9), reason: 'last week not counted');
      expect(v.upcoming.first.dayKey, '2027-01-07');
    });

    test('a Health Connect workout marks a lift done, not a run', () async {
      await db
          .into(db.workouts)
          .insert(
            WorkoutsCompanion.insert(
              id: 'hc1',
              dayKey: '2027-01-04',
              title: 'Strength training',
              startTime: DateTime(2027, 1, 4, 18),
              endTime: DateTime(2027, 1, 4, 19),
              syncedAt: _now,
            ),
          );
      final v = await view(container(db));
      expect(v.isDone(v.week.days[1].sessions.single), isTrue);
      expect(v.isDone(v.week.days[3].sessions.single), isFalse);
    });

    test('overrides show up in the view', () async {
      await skipDay(db, '2027-01-06', _now);
      final v = await view(container(db));
      expect(v.week.days[3].sessions, isEmpty);
      expect(v.week.days[3].skipped.single.title, 'Long run');
      expect(v.upcoming.first.dayKey, '2027-01-07');
    });
  });
}
