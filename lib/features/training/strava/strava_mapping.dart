// Turns Strava JSON into plain values. Pure Dart: no Flutter or DB imports.

import '../training_kinds.dart';

/// A heart-rate zone: [minBpm] inclusive up to [maxBpm] exclusive.
/// [maxBpm] of -1 means "no upper limit" (Strava's convention).
class HrZone {
  const HrZone(this.minBpm, this.maxBpm);

  final int minBpm;
  final int maxBpm;

  Map<String, Object?> toJson() => {'min': minBpm, 'max': maxBpm};

  static HrZone fromJson(Map<String, dynamic> j) =>
      HrZone((j['min'] as num).toInt(), (j['max'] as num).toInt());
}

/// Reads the zones out of a `/athlete/zones` response. Empty when the shape
/// is not what we expect.
List<HrZone> parseHrZones(Object? json) {
  if (json is! Map) return const [];
  final hr = json['heart_rate'];
  if (hr is! Map) return const [];
  final zones = hr['zones'];
  if (zones is! List) return const [];
  return [
    for (final z in zones)
      if (z is Map<String, dynamic> && z['min'] is num && z['max'] is num)
        HrZone.fromJson(z),
  ];
}

/// Seconds spent in each of [zones], from parallel [timeSeconds] and
/// [heartRates] stream arrays. Each sample counts until the next one. A gap
/// longer than [maxGapSeconds] (a pause) is not counted.
List<double> secondsInZones({
  required List<num> timeSeconds,
  required List<num> heartRates,
  required List<HrZone> zones,
  int maxGapSeconds = 30,
}) {
  final out = List<double>.filled(zones.length, 0);
  final n = timeSeconds.length < heartRates.length
      ? timeSeconds.length
      : heartRates.length;
  for (var i = 0; i < n - 1; i++) {
    final dt = (timeSeconds[i + 1] - timeSeconds[i]).toDouble();
    if (dt <= 0 || dt > maxGapSeconds) continue;
    final z = zoneIndexFor(heartRates[i], zones);
    if (z != null) out[z] += dt;
  }
  return out;
}

/// Index of the zone holding [bpm], or null when there are no zones or it is
/// below the first one.
int? zoneIndexFor(num bpm, List<HrZone> zones) {
  for (var i = 0; i < zones.length; i++) {
    final z = zones[i];
    if (bpm >= z.minBpm && (z.maxBpm < 0 || bpm < z.maxBpm)) return i;
  }
  return null;
}

/// The kind of training a Strava activity is, or null for anything we skip.
TrainingActivityKind? kindOfStravaActivity(Map<String, dynamic> a) {
  final type = (a['sport_type'] ?? a['type']) as String?;
  switch (type) {
    case 'Run':
    case 'TrailRun':
    case 'VirtualRun':
      return TrainingActivityKind.run;
    case 'WeightTraining':
      return TrainingActivityKind.lift;
  }
  return null;
}
