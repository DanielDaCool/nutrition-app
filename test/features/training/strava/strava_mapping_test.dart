import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/training/strava/strava_mapping.dart';
import 'package:nutrition_app/features/training/training_kinds.dart';

void main() {
  const zones = [
    HrZone(0, 120),
    HrZone(120, 140),
    HrZone(140, 160),
    HrZone(160, 180),
    HrZone(180, -1),
  ];

  test('parses the zones response', () {
    final z = parseHrZones({
      'heart_rate': {
        'custom_zones': false,
        'zones': [
          {'min': 0, 'max': 120},
          {'min': 120, 'max': -1},
        ],
      },
    });
    expect(z.length, 2);
    expect(z[1].maxBpm, -1);
    expect(parseHrZones({'nope': 1}), isEmpty);
    expect(parseHrZones(null), isEmpty);
  });

  test('zone lookup: boundaries and the open top zone', () {
    expect(zoneIndexFor(119, zones), 0);
    expect(zoneIndexFor(120, zones), 1);
    expect(zoneIndexFor(199, zones), 4);
  });

  test('seconds in zones counts each sample until the next', () {
    final s = secondsInZones(
      timeSeconds: [0, 10, 20, 30, 40],
      heartRates: [110, 130, 130, 150, 150],
      zones: zones,
    );
    expect(s, [10, 20, 10, 0, 0]);
  });

  test('a pause longer than the max gap is not counted', () {
    final s = secondsInZones(
      timeSeconds: [0, 10, 300, 310],
      heartRates: [130, 130, 130, 130],
      zones: zones,
    );
    expect(s[1], 20);
  });

  test('activity kinds', () {
    expect(
      kindOfStravaActivity({'sport_type': 'Run'}),
      TrainingActivityKind.run,
    );
    expect(
      kindOfStravaActivity({'type': 'WeightTraining'}),
      TrainingActivityKind.lift,
    );
    expect(kindOfStravaActivity({'sport_type': 'Ride'}), isNull);
  });
}
