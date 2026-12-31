// Database glue for the training charts in Progress.
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/day_key.dart';
import '../../data/db/database.dart';
import 'chart_data.dart';
import 'plan_providers.dart';
import 'regular_week.dart' show weekStartOf;

/// How many weeks the training charts look back.
const trainingChartWeeks = 26;

/// What the training charts draw from.
class TrainingChartData {
  const TrainingChartData({
    required this.weeks,
    required this.runs,
    required this.sets,
  });

  /// Sundays of the shown weeks, oldest first, ending with this week.
  final List<String> weeks;
  final List<RunPoint> runs;
  final List<SetPoint> sets;

  bool get isEmpty => runs.isEmpty && sets.isEmpty;
}

/// The shown weeks. Computed from the clock when (re)built: invalidate it
/// when the day changes (the app does on resume).
final trainingChartWindowProvider =
    Provider<(List<String> weeks, String firstWeek)>((ref) {
      final today = dayKeyOf(ref.read(clockProvider)());
      final lastWeek = weekStartOf(today);
      final firstWeek = addDays(lastWeek, -7 * (trainingChartWeeks - 1));
      return (weekStartsBetween(firstWeek, lastWeek), firstWeek);
    });

/// Strava and Health Connect runs, each run once. Health Connect runs
/// without a distance are left out (no km, no pace); they have no zones.
final _runsProvider = Provider<AsyncValue<List<RunPoint>>>((ref) {
  final window = ref.watch(trainingChartWindowProvider);
  final range = (window.$2, addDays(window.$1.last, 6));
  final acts = ref.watch(trainingActivitiesRangeProvider(range));
  final hc = ref.watch(healthConnectRunsRangeProvider(range));
  if (acts.hasError) return AsyncError(acts.error!, acts.stackTrace!);
  final a = acts.value;
  if (a == null) return const AsyncLoading();
  // Health Connect is optional: while it loads or fails, rely on Strava.
  final merged = mergedRuns(a, hc.value ?? const <Workout>[]);
  return AsyncData([
    for (final r in merged)
      if ((r.distanceKm ?? 0) > 0)
        RunPoint(
          dayKey: dayKeyOf(r.start),
          distanceKm: r.distanceKm!,
          movingSeconds: r.movingSeconds,
          avgHeartRate: r.avgHeartRate,
          zoneSeconds: r.zoneSeconds,
        ),
  ]);
});

final _setsProvider = StreamProvider<List<SetPoint>>((ref) {
  final db = ref.watch(databaseProvider);
  final firstWeek = ref.watch(trainingChartWindowProvider).$2;
  final query = db.select(db.liftSets)
    ..where((t) => t.dayKey.isBiggerOrEqualValue(firstWeek));
  return query.watch().map(
    (rows) => [
      for (final s in rows)
        SetPoint(
          dayKey: s.dayKey,
          exerciseName: s.exerciseName,
          weightKg: s.weightKg,
          reps: s.reps,
        ),
    ],
  );
});

/// Runs and lift sets of the last [trainingChartWeeks] weeks. Updates when
/// either table changes (a Strava sync).
final trainingChartDataProvider = Provider<AsyncValue<TrainingChartData>>((
  ref,
) {
  final runs = ref.watch(_runsProvider);
  final sets = ref.watch(_setsProvider);
  if (runs.hasError) return AsyncError(runs.error!, runs.stackTrace!);
  if (sets.hasError) return AsyncError(sets.error!, sets.stackTrace!);
  final r = runs.value;
  final s = sets.value;
  if (r == null || s == null) return const AsyncLoading();
  return AsyncData(
    TrainingChartData(
      weeks: ref.watch(trainingChartWindowProvider).$1,
      runs: r,
      sets: s,
    ),
  );
});

/// Re-reads both tables (the Try again button).
void refreshTrainingCharts(WidgetRef ref) {
  ref.invalidate(trainingActivitiesRangeProvider);
  ref.invalidate(healthConnectRunsRangeProvider);
  ref.invalidate(_setsProvider);
}
