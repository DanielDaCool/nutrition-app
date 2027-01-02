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

  group('short planned runs', () {
    bool run(double km, double? planned) => dayDoneFor(
      '2027-01-06',
      [act(0, km)],
      const [],
      plannedRunKm: planned,
    ).run;

    test('a 2.5 km plan counts from 2.25 km, a 1.5 km plan from 1.35 km', () {
      expect(run(2.3, 2.5), isTrue);
      expect(run(2.2, 2.5), isFalse);
      expect(run(1.4, 1.5), isTrue);
      expect(run(1.3, 1.5), isFalse);
    });
    test('a 3 km plan (or none) still needs 2.7 km', () {
      expect(run(1.4, 3), isFalse);
      expect(run(2.6, 3), isFalse);
      expect(run(2.7, 3), isTrue);
      expect(run(2.6, null), isFalse);
      expect(run(2.7, null), isTrue);
    });
    test('a longer plan does not raise the bar', () {
      expect(run(2.7, 6.5), isTrue);
    });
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

  group('which Health Connect workouts count as the lift', () {
    bool lift(String title, [String? type, bool manual = false]) =>
        dayDoneFor('2027-01-06', const [], [
          WorkoutSummary(
            id: 'w',
            title: title,
            start: DateTime(2027, 1, 6, 7),
            end: DateTime(2027, 1, 6, 8),
            activityType: type,
            isManual: manual,
          ),
        ]).lift;

    test('a walk, yoga and a bike ride do not', () {
      expect(lift('Walking', 'WALKING'), isFalse);
      expect(lift('Yoga', 'YOGA'), isFalse);
      expect(lift('Biking', 'BIKING'), isFalse);
      expect(lift('Exercise', 'HIGH_INTENSITY_INTERVAL_TRAINING'), isFalse);
    });
    test('strength exercise types do', () {
      expect(lift('Workout', 'STRENGTH_TRAINING'), isTrue);
      expect(lift('Workout', 'WEIGHTLIFTING'), isTrue);
      expect(lift('Workout', 'CALISTHENICS'), isTrue);
    });
    test('a title that says so does', () {
      expect(lift('Hevy workout', 'OTHER'), isTrue);
      expect(lift('Gym session'), isTrue);
    });
    test('a manually logged exercise never does', () {
      expect(lift('Strength', null, true), isFalse);
    });
  });

  group('Health Connect runs with a distance rule', () {
    WorkoutSummary hcRun(int minutes, {double? km, int hour = 7}) =>
        WorkoutSummary(
          id: 'w$hour',
          title: 'Running',
          start: DateTime(2027, 1, 6, hour),
          end: DateTime(2027, 1, 6, hour).add(Duration(minutes: minutes)),
          distanceKm: km,
        );
    bool done(List<WorkoutSummary> w, [List<TrainingActivity> a = const []]) =>
        dayDoneFor('2027-01-06', a, w).run;

    test('3 km with a known distance counts', () {
      expect(done([hcRun(25, km: 3)]), isTrue);
    });
    test('2.7 km counts, 2.6 km does not', () {
      expect(done([hcRun(25, km: 2.7)]), isTrue);
      expect(done([hcRun(25, km: 2.6)]), isFalse);
    });
    test('1.4 km known distance does not count even after 20 minutes', () {
      expect(done([hcRun(20, km: 1.4)]), isFalse);
    });
    test('no distance: 20 minutes counts, 10 minutes does not', () {
      expect(done([hcRun(20)]), isTrue);
      expect(done([hcRun(10)]), isFalse);
    });
    test('a zero distance is the same as unknown', () {
      expect(done([hcRun(20, km: 0)]), isTrue);
    });
    test('a short Strava run is not rescued by its distance-less HC copy', () {
      expect(done([hcRun(25)], [act(0, 1.4)]), isFalse);
    });
    test('a Strava run and a different HC run later: the HC one counts', () {
      expect(done([hcRun(25, km: 3.2, hour: 18)], [act(0, 1.4)]), isTrue);
    });
    test('a Health Connect run does not mark the lift', () {
      expect(
        dayDoneFor('2027-01-06', const [], [hcRun(25, km: 3)]).lift,
        isFalse,
      );
    });
  });
}
