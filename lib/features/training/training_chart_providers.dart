// Database glue for the training charts in Progress.
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/day_key.dart';
import 'chart_data.dart';
import 'regular_week.dart' show weekStartOf;
import 'training_kinds.dart';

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

final _runsProvider = StreamProvider<List<RunPoint>>((ref) {
  final db = ref.watch(databaseProvider);
  final firstWeek = ref.watch(trainingChartWindowProvider).$2;
  final query = db.select(db.trainingActivities)
    ..where(
      (t) =>
          t.kind.equals(TrainingActivityKind.run.index) &
          t.dayKey.isBiggerOrEqualValue(firstWeek) &
          t.distanceKm.isNotNull(),
    );
  return query.watch().map(
    (rows) => [
      for (final r in rows)
        if ((r.distanceKm ?? 0) > 0)
          RunPoint(
            dayKey: r.dayKey,
            distanceKm: r.distanceKm!,
            movingSeconds: r.movingSeconds,
            avgHeartRate: r.avgHeartRate,
            zoneSeconds: parseZoneSeconds(r.zoneSecondsJson),
          ),
    ],
  );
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
  ref.invalidate(_runsProvider);
  ref.invalidate(_setsProvider);
}
