// One list of runs from every source, without counting a run twice. Plain
// Dart, no Flutter or DB imports.

/// Where a run was recorded. Order is the preference when two copies of the
/// same run overlap.
enum RunSource { strava, healthConnect }

/// One run, from Strava or Health Connect, reduced to what plans and charts
/// need.
class MergedRun {
  const MergedRun({
    required this.start,
    required this.movingSeconds,
    required this.source,
    this.end,
    this.distanceKm,
    this.avgHeartRate,
    this.zoneSeconds,
  });

  final DateTime start;

  /// Moving time. Health Connect has only start and end, so it is the whole
  /// session there.
  final int movingSeconds;

  /// When the run ended; [start] + [movingSeconds] when not given.
  final DateTime? end;

  /// Null when the source wrote no distance (a Health Connect run).
  final double? distanceKm;

  /// Null without a heart-rate stream. Health Connect runs never have one
  /// (heart rate is not read from there).
  final double? avgHeartRate;

  /// Seconds in zones 1..5, or null.
  final List<double>? zoneSeconds;

  final RunSource source;

  DateTime get endTime => end ?? start.add(Duration(seconds: movingSeconds));
}

/// Merges [strava] and [healthConnect] runs. When two runs overlap in time
/// (the overlap is at least half of the shorter run) they are the same run
/// seen twice: a watch run in both apps, or a watch and a phone app that both
/// recorded to Strava. One is kept: Strava over Health Connect, then the one
/// with heart rate, then the longer distance. Result is sorted by start.
List<MergedRun> mergeRuns(
  List<MergedRun> strava,
  List<MergedRun> healthConnect,
) {
  final candidates = [...strava, ...healthConnect]..sort(_preferred);
  final kept = <MergedRun>[];
  for (final run in candidates) {
    if (!kept.any((k) => _sameRun(k, run))) kept.add(run);
  }
  kept.sort((a, b) => a.start.compareTo(b.start));
  return kept;
}

/// Most preferred first.
int _preferred(MergedRun a, MergedRun b) {
  final bySource = a.source.index.compareTo(b.source.index);
  if (bySource != 0) return bySource;
  final aHr = a.avgHeartRate != null;
  final bHr = b.avgHeartRate != null;
  if (aHr != bHr) return aHr ? -1 : 1;
  final byKm = (b.distanceKm ?? 0).compareTo(a.distanceKm ?? 0);
  if (byKm != 0) return byKm;
  return a.start.compareTo(b.start);
}

bool _sameRun(MergedRun a, MergedRun b) {
  final start = a.start.isAfter(b.start) ? a.start : b.start;
  final end = a.endTime.isBefore(b.endTime) ? a.endTime : b.endTime;
  final overlapMs = end.difference(start).inMilliseconds;
  final shorterMs = [
    a.endTime.difference(a.start).inMilliseconds,
    b.endTime.difference(b.start).inMilliseconds,
  ].reduce((x, y) => x < y ? x : y);
  if (shorterMs <= 0) return overlapMs >= 0; // an instant inside the other
  return overlapMs >= shorterMs * 0.5;
}
