import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/domain/models.dart';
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

  WorkoutSummary hc(String title, int minutes) => WorkoutSummary(
    id: 'w',
    title: title,
    start: DateTime(2027, 1, 6, 7),
    end: DateTime(2027, 1, 6, 7).add(Duration(minutes: minutes)),
  );

  test('a 7 minute Health Connect run is not the planned run', () {
    expect(dayDoneFor('2027-01-06', const [], [hc('Running', 7)]).run, isFalse);
  });
  test('a 17 minute one is not, an 18 and a 30 minute one are', () {
    bool run(int m) => dayDoneFor('2027-01-06', const [], [hc('Run', m)]).run;
    expect(run(17), isFalse);
    expect(run(18), isTrue);
    expect(run(30), isTrue);
  });
  test('a short Health Connect non-run still marks the lift', () {
    final d = dayDoneFor('2027-01-06', const [], [hc('Strength', 5)]);
    expect(d.lift, isTrue);
    expect(d.run, isFalse);
  });
}
