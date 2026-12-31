import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/training/run_merge.dart';

MergedRun run(
  RunSource source,
  DateTime start, {
  int minutes = 30,
  double? km,
  double? hr,
}) => MergedRun(
  start: start,
  movingSeconds: minutes * 60,
  distanceKm: km,
  avgHeartRate: hr,
  source: source,
);

void main() {
  final seven = DateTime(2027, 1, 6, 7);

  test('the same run in Strava and Health Connect counts once', () {
    final merged = mergeRuns(
      [run(RunSource.strava, seven, km: 5.2, hr: 142)],
      [
        run(
          RunSource.healthConnect,
          seven.add(const Duration(seconds: 20)),
          km: 5.1,
        ),
      ],
    );
    expect(merged, hasLength(1));
    expect(merged.single.source, RunSource.strava);
    expect(merged.single.distanceKm, 5.2);
  });

  test('the same run twice in Strava (watch and phone app) counts once', () {
    final merged = mergeRuns([
      run(RunSource.strava, seven, km: 5.0),
      run(RunSource.strava, seven.add(const Duration(minutes: 1)), km: 5.2),
    ], const []);
    expect(merged, hasLength(1));
    expect(merged.single.distanceKm, 5.2, reason: 'longer distance wins');
  });

  test('two different runs on the same day are both kept, in order', () {
    final evening = DateTime(2027, 1, 6, 18);
    final merged = mergeRuns(
      [run(RunSource.strava, evening, km: 3)],
      [run(RunSource.healthConnect, seven, km: 4)],
    );
    expect(merged.map((r) => r.start), [seven, evening]);
  });

  test('runs that only touch end to start are different runs', () {
    final merged = mergeRuns([
      run(RunSource.strava, seven, km: 3),
      run(RunSource.strava, seven.add(const Duration(minutes: 30)), km: 3),
    ], const []);
    expect(merged, hasLength(2));
  });

  test('a short overlap (under half of the shorter run) keeps both', () {
    final merged = mergeRuns([
      run(RunSource.strava, seven, km: 3),
      run(RunSource.strava, seven.add(const Duration(minutes: 20)), km: 3),
    ], const []);
    expect(merged, hasLength(2));
  });

  group('preference', () {
    test('Strava over Health Connect even when HC has the longer distance', () {
      final merged = mergeRuns(
        [run(RunSource.strava, seven, km: 3)],
        [run(RunSource.healthConnect, seven, km: 9)],
      );
      expect(merged.single.source, RunSource.strava);
    });

    test('then the one with heart rate', () {
      final merged = mergeRuns([
        run(RunSource.strava, seven, km: 6),
        run(RunSource.strava, seven, km: 5, hr: 140),
      ], const []);
      expect(merged.single.avgHeartRate, 140);
    });

    test('then the longer distance; unknown distance loses', () {
      final merged = mergeRuns(const [], [
        run(RunSource.healthConnect, seven),
        run(RunSource.healthConnect, seven, km: 4),
        run(RunSource.healthConnect, seven, km: 3),
      ]);
      expect(merged.single.distanceKm, 4);
    });

    test('the input order does not matter', () {
      final a = run(RunSource.strava, seven, km: 5, hr: 140);
      final b = run(RunSource.healthConnect, seven, km: 5);
      expect(mergeRuns([a], [b]).single, same(a));
    });
  });

  test('nothing in, nothing out', () {
    expect(mergeRuns(const [], const []), isEmpty);
  });
}
