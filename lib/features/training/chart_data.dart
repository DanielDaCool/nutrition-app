// Aggregation for the training charts in Progress. Pure Dart: no Flutter or
// database imports. Weeks start on Sunday, like the training plan.
import 'dart:convert';

import '../../core/day_key.dart';
import 'regular_week.dart' show weekStartOf;

/// A run, reduced to what the charts need.
class RunPoint {
  const RunPoint({
    required this.dayKey,
    required this.distanceKm,
    required this.movingSeconds,
    this.avgHeartRate,
    this.zoneSeconds,
  });

  final String dayKey;
  final double distanceKm;
  final int movingSeconds;
  final double? avgHeartRate;

  /// Seconds in zones 1..5, or null without a heart-rate stream.
  final List<double>? zoneSeconds;

  double get paceSecPerKm => movingSeconds / distanceKm;
}

/// One lifted set, reduced to what the charts need.
class SetPoint {
  const SetPoint({
    required this.dayKey,
    required this.exerciseName,
    required this.weightKg,
    required this.reps,
  });

  final String dayKey;
  final String exerciseName;
  final double weightKg;
  final int reps;
}

/// Parses `zoneSecondsJson`; null unless it is a list of 5 numbers.
List<double>? parseZoneSeconds(String? json) {
  if (json == null || json.isEmpty) return null;
  try {
    final v = jsonDecode(json);
    if (v is! List || v.length != 5) return null;
    return [for (final x in v) (x as num).toDouble()];
  } catch (_) {
    return null;
  }
}

/// Epley estimate; one rep is the weight itself.
double epley(double weightKg, int reps) =>
    reps <= 1 ? weightKg : weightKg * (1 + reps / 30);

/// A value for one key: a week's Sunday, or a day key for single events.
class WeekValue {
  const WeekValue(this.key, this.value);
  final String key;
  final double value;
}

/// The Sundays from the week of [fromDay] to the week of [toDay], inclusive.
List<String> weekStartsBetween(String fromDay, String toDay) {
  final out = <String>[];
  var w = weekStartOf(fromDay);
  final last = weekStartOf(toDay);
  while (w.compareTo(last) <= 0) {
    out.add(w);
    w = addDays(w, 7);
  }
  return out;
}

/// Km per week; weeks without runs are 0.
List<WeekValue> weeklyKm(List<RunPoint> runs, List<String> weeks) {
  final sums = {for (final w in weeks) w: 0.0};
  for (final r in runs) {
    final w = weekStartOf(r.dayKey);
    if (sums.containsKey(w)) sums[w] = sums[w]! + r.distanceKm;
  }
  return [for (final w in weeks) WeekValue(w, sums[w]!)];
}

/// An easy run is one that spent at least 80% of its heart-rate time in
/// zones 1 and 2 (and went at least 2 km). Runs without zone data aren't easy.
bool isEasyRun(RunPoint r) {
  final z = r.zoneSeconds;
  if (z == null || r.distanceKm < 2) return false;
  final total = z.fold(0.0, (a, b) => a + b);
  if (total <= 0) return false;
  return (z[0] + z[1]) / total >= 0.8;
}

/// One dot of the easy-run chart.
class PacePoint {
  const PacePoint(this.dayKey, this.paceSecPerKm, this.avgHeartRate);
  final String dayKey;
  final double paceSecPerKm;
  final double avgHeartRate;
}

/// Easy runs with a heart rate, oldest first.
List<PacePoint> easyRunPoints(List<RunPoint> runs) {
  final out = [
    for (final r in runs)
      if (isEasyRun(r) && r.avgHeartRate != null && r.distanceKm > 0)
        PacePoint(r.dayKey, r.paceSecPerKm, r.avgHeartRate!),
  ]..sort((a, b) => a.dayKey.compareTo(b.dayKey));
  return out;
}

/// Seconds per zone (1..5) for each week.
class WeekZones {
  const WeekZones(this.weekStart, this.seconds);
  final String weekStart;
  final List<double> seconds;
}

List<WeekZones> weeklyZones(List<RunPoint> runs, List<String> weeks) {
  final sums = {for (final w in weeks) w: List.filled(5, 0.0)};
  for (final r in runs) {
    final z = r.zoneSeconds;
    final w = weekStartOf(r.dayKey);
    if (z == null || !sums.containsKey(w)) continue;
    for (var i = 0; i < 5; i++) {
      sums[w]![i] += z[i];
    }
  }
  return [for (final w in weeks) WeekZones(w, sums[w]!)];
}

/// The [count] exercises with the most sets, most first (ties by name).
List<String> topExercises(List<SetPoint> sets, {int count = 3}) {
  final counts = <String, int>{};
  for (final s in sets) {
    counts[s.exerciseName] = (counts[s.exerciseName] ?? 0) + 1;
  }
  final names = counts.keys.toList()
    ..sort((a, b) {
      final c = counts[b]!.compareTo(counts[a]!);
      return c != 0 ? c : a.compareTo(b);
    });
  return names.take(count).toList();
}

/// Best Epley estimate per week for each exercise in [names]. Weeks without
/// that exercise are left out (the line connects the weeks it was done).
Map<String, List<WeekValue>> weeklyOneRepMax(
  List<SetPoint> sets,
  List<String> names,
) {
  final best = {for (final n in names) n: <String, double>{}};
  for (final s in sets) {
    final m = best[s.exerciseName];
    if (m == null || s.weightKg <= 0) continue;
    final w = weekStartOf(s.dayKey);
    final e = epley(s.weightKg, s.reps);
    if (e > (m[w] ?? 0)) m[w] = e;
  }
  return {
    for (final n in names)
      n: [
        for (final w in (best[n]!.keys.toList()..sort()))
          WeekValue(w, best[n]![w]!),
      ],
  };
}

/// Total weight x reps per week; weeks without lifting are 0.
List<WeekValue> weeklyVolume(List<SetPoint> sets, List<String> weeks) {
  final sums = {for (final w in weeks) w: 0.0};
  for (final s in sets) {
    final w = weekStartOf(s.dayKey);
    if (sums.containsKey(w)) sums[w] = sums[w]! + s.weightKg * s.reps;
  }
  return [for (final w in weeks) WeekValue(w, sums[w]!)];
}

/// A 3 km time trial, found by distance: a run of 2.9 to 3.3 km that is not
/// absurdly slow (under 6:30 per km). Good enough; the plan's trial day isn't
/// consulted, so a fast 3 km parkrun-style effort counts too.
bool isTimeTrial(RunPoint r) =>
    r.distanceKm >= 2.9 && r.distanceKm <= 3.3 && r.paceSecPerKm < 390;

/// Time trials (as seconds scaled to exactly 3 km), oldest first.
List<WeekValue> timeTrials(List<RunPoint> runs) {
  final out = [
    for (final r in runs)
      if (isTimeTrial(r)) WeekValue(r.dayKey, r.paceSecPerKm * 3),
  ]..sort((a, b) => a.key.compareTo(b.key));
  return out;
}

/// "5:30" for 330 seconds.
String formatMinSec(double seconds) {
  final s = seconds.round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
