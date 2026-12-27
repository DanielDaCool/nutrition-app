import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/plan_providers.dart';

TrainingActivity act(int kind, double? km) => TrainingActivity(
  id: 1,
  dayKey: '2027-01-06',
  startTime: DateTime(2027, 1, 6, 7),
  kind: kind,
  name: 'x',
  movingSeconds: 1000,
  distanceKm: km,
  syncedAt: DateTime(2027, 1, 6, 8),
);

void main() {
  bool runDone(double? km) =>
      dayDoneFor('2027-01-06', [act(0, km)], const []).run;

  test('a 1.4 km hard effort does not count as the planned run', () {
    expect(runDone(1.40), isFalse);
  });
  test('4.07 km and 2.8 km runs count', () {
    expect(runDone(4.07), isTrue);
    expect(runDone(2.8), isTrue);
  });
  test('a run with no distance counts; a lift still marks the lift', () {
    expect(runDone(null), isTrue);
    final d = dayDoneFor('2027-01-06', [act(1, null)], const []);
    expect(d.lift, isTrue);
    expect(d.run, isFalse);
  });
}
