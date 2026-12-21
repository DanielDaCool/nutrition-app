import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/training/chart_data.dart';

RunPoint run(
  String day,
  double km,
  int secs, {
  double? hr,
  List<double>? zones,
}) => RunPoint(
  dayKey: day,
  distanceKm: km,
  movingSeconds: secs,
  avgHeartRate: hr,
  zoneSeconds: zones,
);

SetPoint set(String day, String name, double kg, int reps) =>
    SetPoint(dayKey: day, exerciseName: name, weightKg: kg, reps: reps);

void main() {
  // 2027-01-03 is a Sunday.
  final weeks = weekStartsBetween('2027-01-03', '2027-01-17');

  test('weekStartsBetween lists Sundays', () {
    expect(weeks, ['2027-01-03', '2027-01-10', '2027-01-17']);
    expect(weekStartsBetween('2027-01-06', '2027-01-06'), ['2027-01-03']);
  });

  test('weeklyKm sums per week, zero for empty weeks', () {
    final km = weeklyKm([
      run('2027-01-04', 5, 1800),
      run('2027-01-09', 10, 3600),
      run('2027-01-17', 4, 1200),
      run('2026-12-01', 99, 1),
    ], weeks);
    expect([for (final w in km) w.value], [15, 0, 4]);
  });

  test('parseZoneSeconds', () {
    expect(parseZoneSeconds('[1,2,3,4,5]'), [1, 2, 3, 4, 5]);
    expect(parseZoneSeconds('[1,2]'), isNull);
    expect(parseZoneSeconds('nope'), isNull);
    expect(parseZoneSeconds(null), isNull);
  });

  test('easy runs are mostly zones 1 and 2 and need heart rate', () {
    final easy = run(
      '2027-01-05',
      6,
      2100,
      hr: 140,
      zones: [100, 800, 100, 0, 0],
    );
    final hard = run(
      '2027-01-06',
      6,
      1800,
      hr: 170,
      zones: [0, 100, 300, 400, 200],
    );
    final noZones = run('2027-01-07', 6, 2100, hr: 140);
    final noHr = run('2027-01-08', 6, 2100, zones: [100, 800, 100, 0, 0]);
    final pts = easyRunPoints([hard, noZones, noHr, easy]);
    expect(pts, hasLength(1));
    expect(pts.single.paceSecPerKm, 350);
    expect(pts.single.avgHeartRate, 140);
  });

  test('weeklyZones sums zone seconds', () {
    final z = weeklyZones([
      run('2027-01-04', 5, 100, zones: [1, 2, 3, 4, 5]),
      run('2027-01-05', 5, 100, zones: [1, 1, 1, 1, 1]),
      run('2027-01-06', 5, 100),
    ], weeks);
    expect(z.first.seconds, [2, 3, 4, 5, 6]);
    expect(z[1].seconds, [0, 0, 0, 0, 0]);
  });

  test('topExercises by set count', () {
    final s = [
      set('2027-01-04', 'Squat', 100, 5),
      set('2027-01-04', 'Squat', 100, 5),
      set('2027-01-04', 'Bench', 60, 5),
      set('2027-01-04', 'Curl', 20, 10),
      set('2027-01-04', 'Row', 50, 8),
      set('2027-01-04', 'Row', 50, 8),
    ];
    expect(topExercises(s, count: 3), ['Row', 'Squat', 'Bench']);
  });

  test('weeklyOneRepMax takes the best Epley set per week', () {
    final s = [
      set('2027-01-04', 'Squat', 100, 1),
      set('2027-01-05', 'Squat', 100, 6), // 120
      set('2027-01-12', 'Squat', 110, 3), // 121
      set('2027-01-12', 'Bench', 60, 5),
    ];
    final m = weeklyOneRepMax(s, ['Squat']);
    expect(m.keys, ['Squat']);
    expect([for (final w in m['Squat']!) w.key], ['2027-01-03', '2027-01-10']);
    expect(m['Squat']![0].value, closeTo(120, 1e-9));
    expect(m['Squat']![1].value, closeTo(121, 1e-9));
  });

  test('weeklyVolume is weight x reps', () {
    final v = weeklyVolume([
      set('2027-01-04', 'Squat', 100, 5),
      set('2027-01-05', 'Bench', 50, 10),
      set('2027-01-12', 'Squat', 100, 3),
    ], weeks);
    expect([for (final w in v) w.value], [1000, 300, 0]);
  });

  test('time trials: about 3 km and not slow', () {
    final t = timeTrials([
      run('2027-01-25', 3.02, 840),
      run('2027-01-04', 3.0, 900),
      run('2027-01-10', 5.0, 1500),
      run('2027-01-11', 3.0, 1500), // 8:20/km, a walk-jog, not a trial
    ]);
    expect([for (final w in t) w.key], ['2027-01-04', '2027-01-25']);
    expect(t.first.value, closeTo(900, 1e-9));
  });

  test('formatMinSec', () {
    expect(formatMinSec(330), '5:30');
    expect(formatMinSec(605), '10:05');
  });
}
