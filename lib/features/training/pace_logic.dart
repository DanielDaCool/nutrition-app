// Suggested easy pace from past runs. Plain Dart, no Flutter or DB imports.

import 'plan_logic.dart';

/// Runs shorter than this say little about easy pace (and are often hard
/// efforts or warm-ups).
const minPaceRunKm = 2.5;

/// At or above this average heart rate a run is not an easy run.
const easyHeartRateLimit = 160;

/// Used until there are enough easy runs.
const defaultPaceLowSecPerKm = 8 * 60;
const defaultPaceHighSecPerKm = 8 * 60 + 45;

/// How far each side of the median the suggested band reaches.
const _bandSec = 15;

/// One past run, as far as the pace needs it.
class RunSample {
  const RunSample({
    required this.distanceKm,
    required this.movingSeconds,
    this.avgHeartRate,
  });

  final double distanceKm;
  final int movingSeconds;
  final double? avgHeartRate;
}

/// A pace band in seconds per km; [lowSecPerKm] is the faster end.
class EasyPace {
  const EasyPace({
    required this.lowSecPerKm,
    required this.highSecPerKm,
    required this.fromRuns,
  });

  final int lowSecPerKm;
  final int highSecPerKm;

  /// False for the starting guess.
  final bool fromRuns;

  String get text =>
      'Pace about ${formatPace(lowSecPerKm)}-${formatPace(highSecPerKm)} /km '
      '(${fromRuns ? 'from your runs' : 'starting guess'})';
}

/// 485 -> "8:05".
String formatPace(int secPerKm) =>
    '${secPerKm ~/ 60}:${(secPerKm % 60).toString().padLeft(2, '0')}';

/// Median pace of the easy-looking runs, rounded to 5 s, +/- 15 s. A hard
/// short effort never counts; with no usable run, the starting guess.
EasyPace suggestEasyPace(List<RunSample> runs) {
  final paces = <double>[
    for (final r in runs)
      if (r.distanceKm >= minPaceRunKm &&
          r.movingSeconds > 0 &&
          (r.avgHeartRate == null || r.avgHeartRate! < easyHeartRateLimit))
        r.movingSeconds / r.distanceKm,
  ]..sort();
  if (paces.isEmpty) {
    return const EasyPace(
      lowSecPerKm: defaultPaceLowSecPerKm,
      highSecPerKm: defaultPaceHighSecPerKm,
      fromRuns: false,
    );
  }
  final mid = paces.length ~/ 2;
  final median = paces.length.isOdd
      ? paces[mid]
      : (paces[mid - 1] + paces[mid]) / 2;
  final centre = (median / 5).round() * 5;
  return EasyPace(
    lowSecPerKm: centre - _bandSec,
    highSecPerKm: centre + _bandSec,
    fromRuns: true,
  );
}

/// The pace line for an easy run, else null (other runs and lifts).
String? paceLineFor(PlannedSession s, EasyPace pace) {
  final r = s.run;
  if (r == null) return null;
  return r.type == RunType.easy || r.type == RunType.strides ? pace.text : null;
}
