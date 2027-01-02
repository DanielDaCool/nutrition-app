import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/chart_data.dart';
import 'package:nutrition_app/features/training/pace_logic.dart';
import 'package:nutrition_app/features/training/plan_providers.dart';
import 'package:nutrition_app/features/training/training_chart_providers.dart';

import '../../helpers/test_db.dart';

final _now = DateTime(2027, 1, 6, 12); // Wednesday, week of Sun 2027-01-03

Future<void> stravaRun(
  AppDatabase db,
  int id,
  DateTime start, {
  double km = 5,
  int seconds = 1800,
  double? hr = 140,
}) => db
    .into(db.trainingActivities)
    .insert(
      TrainingActivitiesCompanion.insert(
        id: Value(id),
        dayKey:
            '${start.year}-${start.month.toString().padLeft(2, '0')}-${start.day.toString().padLeft(2, '0')}',
        startTime: start,
        kind: 0,
        name: 'Run',
        movingSeconds: seconds,
        distanceKm: Value(km),
        avgHeartRate: Value(hr),
        syncedAt: _now,
      ),
    );

Future<void> hcRun(
  AppDatabase db,
  String id,
  DateTime start, {
  double? km,
  int minutes = 30,
  String type = 'RUNNING',
}) => db
    .into(db.workouts)
    .insert(
      WorkoutsCompanion.insert(
        id: id,
        dayKey:
            '${start.year}-${start.month.toString().padLeft(2, '0')}-${start.day.toString().padLeft(2, '0')}',
        title: 'Running',
        startTime: start,
        endTime: start.add(Duration(minutes: minutes)),
        activityType: Value(type),
        distanceKm: Value(km),
        syncedAt: _now,
      ),
    );

void main() {
  late AppDatabase db;
  late ProviderContainer c;
  setUp(() {
    db = openTestDatabase();
    c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(c.dispose);
  });
  tearDown(() => db.close());

  Future<T> settled<T extends Object>(
    ProviderListenable<T> p,
    bool Function(T) ready,
  ) async {
    final sub = c.listen(p, (_, _) {});
    addTearDown(sub.close);
    for (var i = 0; i < 100; i++) {
      final v = c.read(p);
      if (ready(v)) return v;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    throw StateError('never settled');
  }

  Future<List<RunPoint>> chartRuns() async {
    final d = await settled<AsyncValue<TrainingChartData>>(
      trainingChartDataProvider,
      (v) => v.hasValue,
    );
    return d.value!.runs;
  }

  test(
    'weekly km counts a run in both Strava and Health Connect once',
    () async {
      await stravaRun(db, 1, DateTime(2027, 1, 5, 7), km: 5.2);
      await hcRun(db, 'hc1', DateTime(2027, 1, 5, 7, 0, 30), km: 5.1);
      final d = await settled<AsyncValue<TrainingChartData>>(
        trainingChartDataProvider,
        (v) => v.hasValue,
      );
      final km = weeklyKm(d.value!.runs, d.value!.weeks);
      expect(km.last.value, closeTo(5.2, 1e-9));
    },
  );

  test('a Health Connect run with a distance adds to the weekly km', () async {
    await stravaRun(db, 1, DateTime(2027, 1, 4, 7), km: 5);
    await hcRun(db, 'hc1', DateTime(2027, 1, 5, 18), km: 3.5);
    final d = await settled<AsyncValue<TrainingChartData>>(
      trainingChartDataProvider,
      (v) => v.hasValue,
    );
    expect(
      weeklyKm(d.value!.runs, d.value!.weeks).last.value,
      closeTo(8.5, 1e-9),
    );
  });

  test(
    'a Health Connect run without distance is left out of km and pace',
    () async {
      await hcRun(db, 'hc1', DateTime(2027, 1, 5, 18));
      expect(await chartRuns(), isEmpty);
    },
  );

  test('a non-run Health Connect workout is not a run', () async {
    await db
        .into(db.workouts)
        .insert(
          WorkoutsCompanion.insert(
            id: 'lift',
            dayKey: '2027-01-05',
            title: 'Strength training',
            startTime: DateTime(2027, 1, 5, 18),
            endTime: DateTime(2027, 1, 5, 19),
            activityType: const Value('STRENGTH_TRAINING'),
            distanceKm: const Value(4),
            syncedAt: _now,
          ),
        );
    expect(await chartRuns(), isEmpty);
  });

  test('a Health Connect run has no zones and no heart rate', () async {
    await hcRun(db, 'hc1', DateTime(2027, 1, 5, 18), km: 4);
    final r = (await chartRuns()).single;
    expect(r.zoneSeconds, isNull);
    expect(r.avgHeartRate, isNull);
    expect(r.dayKey, '2027-01-05');
  });

  test('the suggested pace uses Health Connect runs with a distance', () async {
    // 4 km in 28:00 = 7:00 /km, three times, only in Health Connect; a fourth
    // with no distance is ignored.
    for (var i = 0; i < 3; i++) {
      await hcRun(
        db,
        'hc$i',
        DateTime(2026, 12, 20 + i * 2, 7),
        km: 4,
        minutes: 28,
      );
    }
    await hcRun(db, 'nodist', DateTime(2026, 12, 29, 7), minutes: 60);
    final pace = await settled<EasyPace>(easyPaceProvider, (v) => v.fromRuns);
    expect(pace.lowSecPerKm, 7 * 60 - 15);
    expect(pace.highSecPerKm, 7 * 60 + 15);
  });

  test('the suggested pace counts a run in both apps once', () async {
    // Strava 5 km in 40:00 (8:00/km) plus a HC copy of it, and a separate
    // HC run 4 km in 24:00 (6:00/km). Counted once each: median 7:00.
    await stravaRun(db, 1, DateTime(2026, 12, 28, 7), km: 5, seconds: 2400);
    await hcRun(db, 'dup', DateTime(2026, 12, 28, 7), km: 5, minutes: 40);
    await hcRun(db, 'other', DateTime(2026, 12, 30, 7), km: 4, minutes: 24);
    final pace = await settled<EasyPace>(easyPaceProvider, (v) => v.fromRuns);
    // two samples (8:00, 6:00) -> median 7:00; three would give 8:00.
    expect(pace.lowSecPerKm, 7 * 60 - 15);
  });

  test('this week\'s done km counts a merged run once', () async {
    await stravaRun(db, 1, DateTime(2027, 1, 5, 7), km: 5.2);
    await hcRun(db, 'hc1', DateTime(2027, 1, 5, 7), km: 5.2);
    await hcRun(db, 'hc2', DateTime(2027, 1, 4, 7), km: 3);
    final v = await settled<AsyncValue<TrainingView>>(
      trainingViewProvider,
      // Wait for both run streams: the view can emit once with only one
      // source loaded.
      (v) => v.hasValue && (v.value!.doneKm - 8.2).abs() < 1e-9,
    );
    expect(v.value!.doneKm, closeTo(8.2, 1e-9));
  });
}
