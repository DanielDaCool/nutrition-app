// Builds the planned sessions straight from the database, for code that runs
// without Riverpod (the background task, notification and calendar writers).

import '../../core/day_key.dart';
import '../../data/db/database.dart';
import 'plan_logic.dart';
import 'plan_repository.dart';

/// All planned sessions from the week of [fromDayKey] for [weeks] weeks,
/// with one-week changes applied, in date order. Start km is the typed value,
/// else the last full week of Strava runs before week 1, else 10.
Future<List<PlannedSession>> loadPlannedSessions(
  AppDatabase db, {
  required String fromDayKey,
  int weeks = 9,
}) async {
  final settings = await readTrainingSettings(db);
  final overrides = await readOverrides(db);
  final auto = await watchAutoStartKm(db).first;
  final config = settings.config(settings.startKm ?? auto ?? defaultStartKm);
  final first = weekStartOf(fromDayKey);
  final out = <PlannedSession>[];
  for (var w = 0; w < weeks; w++) {
    final plan = buildWeekPlan(
      config: config,
      weekStart: addDays(first, 7 * w),
      regularFor: settings.week.weekFor,
      overrides: overrides,
    );
    for (final d in plan.days) {
      out.addAll(d.sessions);
    }
  }
  return out;
}
