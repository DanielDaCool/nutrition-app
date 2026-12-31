import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/training/pace_logic.dart';

void main() {
  // Real runs: 13 Dec 2.46 km at 7:12 /km, 21 Dec 3.00 km in 24:15,
  // 25 Dec 4.07 km in 35:45 (HR 149), 27 Dec 1.40 km at 4:58 /km (HR 173).
  const dec13 = RunSample(distanceKm: 2.46, movingSeconds: 1063);
  const dec21 = RunSample(distanceKm: 3.00, movingSeconds: 24 * 60 + 15);
  const dec25 = RunSample(
    distanceKm: 4.07,
    movingSeconds: 35 * 60 + 45,
    avgHeartRate: 149,
  );
  const dec27 = RunSample(
    distanceKm: 1.40,
    movingSeconds: 417,
    avgHeartRate: 173,
  );

  test('real data: short and hard runs are ignored', () {
    final p = suggestEasyPace([dec13, dec21, dec25, dec27]);
    expect(p.fromRuns, isTrue);
    expect(formatPace(p.lowSecPerKm), '8:10');
    expect(formatPace(p.highSecPerKm), '8:40');
    expect(p.text, 'Pace about 8:10-8:40 /km (from your runs)');
  });

  test('no runs: the starting guess', () {
    final p = suggestEasyPace(const []);
    expect(p.fromRuns, isFalse);
    expect(p.text, 'Pace about 8:00-8:45 /km (starting guess)');
  });

  test('only short or hard runs: the starting guess', () {
    final p = suggestEasyPace([
      dec13,
      dec27,
      const RunSample(distanceKm: 5, movingSeconds: 1500, avgHeartRate: 165),
    ]);
    expect(p.fromRuns, isFalse);
    expect(p.lowSecPerKm, 480);
    expect(p.highSecPerKm, 525);
  });

  test('a hard effort never pulls the pace faster', () {
    expect(
      suggestEasyPace([dec21, dec27]).lowSecPerKm,
      suggestEasyPace([dec21]).lowSecPerKm,
    );
  });

  test('median of an odd count, rounded to 5 s', () {
    final p = suggestEasyPace(const [
      RunSample(distanceKm: 3, movingSeconds: 1440), // 8:00
      RunSample(distanceKm: 3, movingSeconds: 1500), // 8:20
      RunSample(distanceKm: 3, movingSeconds: 1620), // 9:00
    ]);
    expect(formatPace(p.lowSecPerKm), '8:05');
    expect(formatPace(p.highSecPerKm), '8:35');
  });

  test('Health Connect runs (no heart rate) count like any other run', () {
    // 4 km in 28:00 = 7:00 /km, three times.
    final p = suggestEasyPace(
      List.filled(3, const RunSample(distanceKm: 4, movingSeconds: 28 * 60)),
    );
    expect(p.fromRuns, isTrue);
    expect(formatPace(p.lowSecPerKm), '6:45');
    expect(formatPace(p.highSecPerKm), '7:15');
  });
}
