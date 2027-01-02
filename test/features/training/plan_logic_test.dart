import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/core/day_key.dart';
import 'package:nutrition_app/features/training/plan_logic.dart';

List<double> kms(PlanConfig c) => [for (final t in weekTargets(c)) t.km];

WeekPlan plan(
  String weekStart, {
  PlanConfig config = const PlanConfig(startKm: 10),
  RegularWeek week = defaultRegularWeek,
  List<DayOverride> overrides = const [],
}) => buildWeekPlan(
  config: config,
  weekStart: weekStart,
  regularFor: (_) => week,
  overrides: overrides,
);

void main() {
  group('weekly km', () {
    test('15 weeks by default, week numbers count from the start date', () {
      const c = PlanConfig();
      expect(c.numWeeks, 15);
      expect(c.weekNumberOf('2026-12-27'), 1);
      expect(c.weekNumberOf('2027-01-02'), 1);
      expect(c.weekNumberOf('2027-01-03'), 2);
      expect(c.weekNumberOf('2027-04-04'), 15);
      expect(c.weekNumberOf('2026-12-26'), 0);
    });

    test(
      '+10% a week, lighter 4/8/12, continues from the pre-lighter value',
      () {
        final k = kms(const PlanConfig(startKm: 10));
        expect(k[0], closeTo(10, 1e-9));
        expect(k[1], closeTo(11, 1e-9));
        expect(k[2], closeTo(12.1, 1e-9));
        expect(k[3], closeTo(12.1 * 0.75, 1e-9));
        expect(k[4], closeTo(12.1 * 1.1, 1e-9));
        expect(k[7], closeTo(k[6] * 0.75, 1e-9));
        expect(k[8], closeTo(k[6] * 1.1, 1e-9));
        expect(k[11], closeTo(k[10] * 0.75, 1e-9));
      },
    );

    test('capped at 25 km and the last week is 60%', () {
      final k = kms(const PlanConfig(startKm: 24));
      expect(k.take(14).where((x) => x > 25), isEmpty);
      expect(k[1], 25);
      expect(k.last, closeTo(15, 1e-9));
      final targets = weekTargets(const PlanConfig(startKm: 10));
      expect(targets.last.last, isTrue);
      expect(targets.last.km, closeTo(25 * 0.6, 1e-9));
    });

    test('start km above the cap is capped', () {
      expect(kms(const PlanConfig(startKm: 40)).first, 25);
    });

    test('split is 60/40 rounded to 0.5 km', () {
      final t = weekTargets(const PlanConfig(startKm: 10))[4]; // 13.31 km
      expect(t.longRun.distanceKm, 8.0);
      expect(t.run2.distanceKm, 5.5);
      for (final x in weekTargets(const PlanConfig(startKm: 10))) {
        expect((x.longRun.distanceKm * 2) % 1, 0);
        expect((x.run2.distanceKm * 2) % 1, 0);
      }
    });

    test('with a 6 km start no run is under 3 km; the week total follows', () {
      final t = weekTargets(const PlanConfig(startKm: 6));
      for (final x in t) {
        expect(x.longRun.distanceKm, greaterThanOrEqualTo(minRunKm));
        expect(x.run2.distanceKm, greaterThanOrEqualTo(minRunKm));
      }
      expect([for (final x in t.take(4)) x.run2.distanceKm], [3, 3, 3, 3]);
      expect(
        [for (final x in t.take(4)) x.longRun.distanceKm],
        [3.5, 4.0, 4.5, 3.5],
      );
      // unaffected weeks keep the plain split
      expect(t[8].longRun.distanceKm, 6.5);
      expect(t[8].run2.distanceKm, 4.5);
    });

    test('a start below 6 km keeps the plain split (no minimum)', () {
      final t = weekTargets(const PlanConfig(startKm: 3));
      expect(t.first.longRun.distanceKm, 2.0);
      expect(t.first.run2.distanceKm, 1.0);
      expect(
        weekTargets(const PlanConfig(startKm: 5.5)).first.run2.distanceKm,
        2.0,
      );
    });

    test(
      'a changed end date keeps numbering; the last week is lighter + easy',
      () {
        const c = PlanConfig(endDayKey: '2027-03-13'); // 11 weeks
        expect(c.numWeeks, 11);
        final t = weekTargets(c);
        expect(t.last.week, 11);
        expect(t.last.last, isTrue);
        expect(t.last.run2.type, isNot(RunType.intervals));
        // week 12 would be lighter, but it no longer exists
        expect(t.length, 11);
        // last week is 60% even if it is a normally lighter week
        final t12 = weekTargets(const PlanConfig(endDayKey: '2027-03-20'));
        expect(t12.last.week, 12);
        expect(t12.last.lighter, isFalse);
        expect(t12.last.km, closeTo(t12[10].km * 0.6, 1e-9));
      },
    );
  });

  group('run types', () {
    test('easy only: plain easy short runs, no strides, never faster', () {
      final t = weekTargets(const PlanConfig(startKm: 10));
      expect(t[0].run2.type, RunType.easy);
      expect(t[1].run2.type, RunType.easy);
      expect(t[1].run2.strides, isNull);
      expect(t[1].run2.description, 'Zone 2 (easy, you can talk)');
      expect(t[10].run2.type, RunType.easy);
      expect(
        t.any(
          (x) =>
              x.run2.type == RunType.intervals || x.run2.type == RunType.tempo,
        ),
        isFalse,
      );
    });

    test(
      'easy + one faster: from week 7, alternating, not lighter or last',
      () {
        const c = PlanConfig(style: PlanStyle.easyPlusFaster, timeTrial: false);
        final t = weekTargets(c);
        for (var i = 0; i < 6; i++) {
          expect(
            t[i].run2.type,
            anyOf(RunType.easy, RunType.strides),
            reason: 'week ${i + 1}',
          );
        }
        expect(t[6].run2.type, RunType.intervals);
        expect(t[6].run2.description, contains('6 x 400 m'));
        expect(t[7].run2.type, RunType.easy); // lighter week 8
        expect(t[8].run2.type, RunType.tempo);
        expect(t[9].run2.type, RunType.intervals);
        expect(t[9].run2.description, contains('5 x 800 m'));
        expect(t[10].run2.type, RunType.tempo);
        expect(
          t[11].run2.type,
          anyOf(RunType.easy, RunType.strides),
        ); // lighter
        expect(t[12].run2.type, RunType.intervals);
        expect(t[12].run2.description, contains('4 x 1 km'));
        expect(t[13].run2.type, RunType.tempo);
        expect(t[14].run2.type, anyOf(RunType.easy, RunType.strides)); // last
        expect(t[6].run2.description, contains('warm-up'));
      },
    );

    test('time trial in weeks 3, 8, 13 when on; off turns it off', () {
      final on = weekTargets(const PlanConfig(startKm: 10));
      for (final w in [3, 8, 13]) {
        expect(on[w - 1].run2.type, RunType.timeTrial);
        expect(on[w - 1].run2.distanceKm, 3);
      }
      expect(on[2].plannedKm, on[2].longRun.distanceKm + 3);
      final off = weekTargets(const PlanConfig(timeTrial: false));
      expect(off.any((t) => t.run2.type == RunType.timeTrial), isFalse);
    });

    test('no time trial in the last week', () {
      // 13 weeks: week 13 is last
      final t = weekTargets(const PlanConfig(endDayKey: '2027-03-27'));
      expect(t.last.week, 13);
      expect(t.last.run2.type, isNot(RunType.timeTrial));
    });
  });

  group('week plan', () {
    test('default week, week 1', () {
      final p = plan('2026-12-27');
      expect(p.weekNumber, 1);
      expect(p.phase, PlanPhase.base);
      expect(p.days.map((d) => d.dayKey).first, '2026-12-27');
      expect(p.days[0].sessions.single.title, 'Legs');
      expect(p.days[3].sessions.single.title, 'Long run');
      expect(p.days[3].sessions.single.item.time, isNull);
      expect(p.days[3].sessions.single.heading, 'Long run 6 km zone 2');
      expect(p.days[5].sessions.single.heading, 'Short run 4 km zone 2');
      expect(p.days[5].sessions.single.title, 'Short run');
      expect(p.days[5].sessions.single.run!.type, RunType.easy);
      expect(p.targetKm, 6 + 4);
      // the default week really has something on all seven days
      expect(p.warnings.map((x) => x.kind), [PlanWarningKind.noRestDay]);
    });

    test('phases', () {
      expect(plan('2027-01-17').phase, PlanPhase.lighter); // week 4
      expect(plan('2027-02-07').phase, PlanPhase.build); // week 7
      expect(plan('2027-04-04').phase, PlanPhase.finalWeek);
      expect(plan('2027-04-11').phase, PlanPhase.finished);
      expect(plan('2026-12-20').phase, PlanPhase.notStarted);
    });

    test('nothing is planned outside the plan dates', () {
      expect(plan('2026-12-20').sessions, isEmpty);
      expect(plan('2027-04-11').sessions, isEmpty);
      expect(plan('2026-12-20').targetKm, 0);
    });

    test('days after a mid-week end date are empty', () {
      const c = PlanConfig(endDayKey: '2027-01-12');
      final p = plan('2027-01-10', config: c);
      expect(p.days[0].sessions, isNotEmpty); // Sun 10th
      expect(p.days[3].sessions, isEmpty); // Wed 13th
    });

    test('skip removes the day', () {
      final p = plan(
        '2026-12-27',
        overrides: const [DayOverride('2026-12-30', OverrideKind.skip)],
      );
      expect(p.days[3].sessions, isEmpty);
      expect(p.targetKm, 10, reason: 'target stays, so the shortfall shows');
    });

    test(
      'move puts the session on another day, keeping the old day planned',
      () {
        final p = plan(
          '2026-12-27',
          overrides: const [
            DayOverride('2026-12-30', OverrideKind.move, '2026-12-31'),
          ],
        );
        expect(p.days[3].sessions, isEmpty);
        final thu = p.days[4].sessions;
        expect(thu.length, 2);
        expect(thu.any((s) => s.item.kind == WeekItemKind.longRun), isTrue);
        expect(thu.firstWhere((s) => s.isRun).moved, isTrue);
        expect(thu.firstWhere((s) => s.isRun).plannedDayKey, '2026-12-30');
      },
    );

    test('swap exchanges two days', () {
      final p = plan(
        '2026-12-27',
        overrides: const [
          DayOverride('2026-12-27', OverrideKind.swap, '2026-12-28'),
          DayOverride('2026-12-28', OverrideKind.swap, '2026-12-27'),
        ],
      );
      expect(p.days[0].sessions.single.title, 'Shoulders + arms');
      expect(p.days[1].sessions.single.title, 'Legs');
    });

    test('a move to a day of the next week shows there, not here', () {
      const o = [DayOverride('2026-12-30', OverrideKind.move, '2027-01-04')];
      final here = plan('2026-12-27', overrides: o);
      expect(here.days[3].sessions, isEmpty);
      final next = plan('2027-01-03', overrides: o);
      final mon = next.days[1].sessions;
      final run = mon.firstWhere((s) => s.isRun);
      expect(run.moved, isTrue);
      expect(run.plannedDayKey, '2026-12-30');
      expect(run.run!.distanceKm, 6, reason: 'keeps its own week target');
    });

    test('a past session can be moved onto today', () {
      const o = [DayOverride('2026-12-30', OverrideKind.move, '2027-01-05')];
      final p = plan('2027-01-03', overrides: o);
      expect(p.days[2].sessions.any((s) => s.isRun && s.moved), isTrue);
    });

    test('warnings: a run the day before legs', () {
      const week = RegularWeek({
        7: [WeekItem.lift('Legs')],
        6: [WeekItem.run2()],
      });
      final w = regularWeekWarnings(week);
      expect(w.map((x) => x.kind), contains(PlanWarningKind.hardRunBeforeLegs));
    });

    test('warnings: consecutive long run and run 2, rest day missing', () {
      final days = {
        for (final d in weekdaysSunFirst) d: [const WeekItem.lift('Push')],
      };
      days[3] = [const WeekItem.longRun()];
      days[4] = [const WeekItem.run2()];
      final w = regularWeekWarnings(RegularWeek(days));
      expect(
        w.map((x) => x.kind),
        containsAll([
          PlanWarningKind.consecutiveRuns,
          PlanWarningKind.noRestDay,
        ]),
      );
    });

    test(
      'default week only warns about the missing rest day; a move adds one',
      () {
        expect(regularWeekWarnings(defaultRegularWeek).map((x) => x.kind), [
          PlanWarningKind.noRestDay,
        ]);
        final p = plan(
          '2026-12-27',
          overrides: const [
            // move Friday's run 2 to Thursday: Wed long run + Thu run 2
            DayOverride('2027-01-01', OverrideKind.move, '2026-12-31'),
          ],
        );
        expect(p.warnings.map((x) => x.kind), [
          PlanWarningKind.consecutiveRuns,
        ]);
      },
    );

    test('a day can hold a lift and a run', () {
      const week = RegularWeek({
        3: [WeekItem.longRun(), WeekItem.lift('Legs', time: '08:00')],
      });
      final p = plan('2026-12-27', week: week);
      expect(p.days[3].sessions.map((s) => s.item.time), ['08:00', null]);
    });
  });

  group('regular week history', () {
    test('json round trip and defaults', () {
      final h = RegularWeekHistory.initial;
      final back = RegularWeekHistory.parse(h.toJsonString());
      expect(back.lifts, defaultLiftNames);
      expect(back.weekFor('2027-01-01'), defaultRegularWeek);
      expect(RegularWeekHistory.parse('garbage').lifts, defaultLiftNames);
      expect(
        RegularWeekHistory.parse(null).weekFor('2027-01-01'),
        defaultRegularWeek,
      );
    });

    test('a save applies from its day; earlier days keep the old week', () {
      const mine = RegularWeek({
        7: [WeekItem.lift('Push')],
      });
      final h = RegularWeekHistory.initial.saved(
        from: '2027-01-10',
        week: mine,
        lifts: ['Push'],
      );
      expect(h.weekFor('2027-01-09'), defaultRegularWeek);
      expect(h.weekFor('2027-01-10'), mine);
      expect(h.weekFor('2027-02-01'), mine);
      expect(
        RegularWeekHistory.parse(h.toJsonString()).weekFor('2027-01-12'),
        mine,
      );
      // saving again the same day replaces, later day stacks
      const other = RegularWeek({
        1: [WeekItem.run2()],
      });
      final h2 = h.saved(from: '2027-01-10', week: other, lifts: ['Push']);
      expect(h2.versions.length, 2);
      expect(h2.weekFor('2027-01-10'), other);
      final h3 = h2.saved(from: '2027-01-20', week: mine, lifts: ['Push']);
      expect(h3.weekFor('2027-01-15'), other);
      expect(h3.weekFor('2027-01-20'), mine);
    });
  });

  group('changing the plan keeps weeks that already started', () {
    const start = '2026-12-27';
    // Sundays of weeks 1..4
    String wk(int n) => addDays(start, 7 * (n - 1));

    test('start km changed in week 3: weeks 1-2 keep the old base', () {
      final before = kms(const PlanConfig(startKm: 10));
      final c = PlanConfig(
        startKm: 20,
        history: [
          PlanParams('0000-00-00', 10, defaultPlanEndDayKey),
          PlanParams(wk(3), 20, defaultPlanEndDayKey),
        ],
      );
      final after = kms(c);
      expect(after[0], before[0]);
      expect(after[1], before[1]);
      expect(after[2], closeTo(20, 1e-9), reason: 'new base from week 3');
      expect(after[3], closeTo(20 * 0.75, 1e-9), reason: 'lighter week 4');
      expect(after[4], closeTo(20 * 1.1, 1e-9));
    });

    test('end date moved later in week 14: finished weeks are unchanged', () {
      final old = weekTargets(const PlanConfig());
      final c = PlanConfig(
        endDayKey: '2027-04-24',
        history: [
          PlanParams('0000-00-00', 6, defaultPlanEndDayKey),
          PlanParams(wk(14), 6, '2027-04-24'),
        ],
      );
      final t = weekTargets(c);
      expect(t.length, 17);
      for (var i = 0; i < 13; i++) {
        expect(t[i].km, old[i].km);
        expect(t[i].last, old[i].last);
      }
      expect(t[16].last, isTrue);
      expect(t[14].last, isFalse, reason: 'old final week is a normal week');
    });

    test(
      'without history the new value rewrites every week (old behaviour)',
      () {
        expect(kms(const PlanConfig(startKm: 20)).first, 20);
      },
    );
  });

  group('done bar for short planned runs', () {
    // lives in day_done_test.dart; here only the plan side
    test('the smallest planned run of a day sets the bar', () {
      final p = plan('2026-12-27', config: const PlanConfig(startKm: 4));
      final km = plannedRunKmOf(p.sessions);
      expect(km, 1.5);
    });
  });

  test('sessionDone and formatKm', () {
    final p = plan('2026-12-27');
    final run = p.days[3].sessions.single;
    final lift = p.days[0].sessions.single;
    expect(sessionDone(run, const DayDone(run: true)), isTrue);
    expect(sessionDone(run, const DayDone(lift: true)), isFalse);
    expect(sessionDone(lift, const DayDone(lift: true)), isTrue);
    expect(sessionDone(lift, const DayDone(run: true)), isFalse);
    expect(formatKm(7), '7 km');
    expect(formatKm(7.5), '7.5 km');
  });

  group('runs have no time', () {
    test('6 km start: Long run 3.5 km zone 2, Short run 3 km zone 2', () {
      final t = weekTargets(const PlanConfig()).first;
      final long = PlannedSession(
        dayKey: 'a',
        plannedDayKey: 'a',
        item: const WeekItem.longRun(),
        run: t.longRun,
      );
      final short = PlannedSession(
        dayKey: 'b',
        plannedDayKey: 'b',
        item: const WeekItem.run2(),
        run: t.run2,
      );
      expect(long.heading, 'Long run 3.5 km zone 2');
      expect(short.heading, 'Short run 3 km zone 2');
    });

    test('default week has no run times', () {
      for (final d in weekdaysSunFirst) {
        for (final i in defaultRegularWeek.itemsOn(d)) {
          if (i.isRun) expect(i.time, isNull);
        }
      }
      expect(const WeekItem.run2().label, 'Short run');
    });

    test('an old stored week with a time on a run loads without it', () {
      const old =
          '{"v":1,"lifts":["Legs"],"versions":[{"from":"0000-00-00","days":'
          '{"3":[{"k":"long","t":"18:30"}],"5":[{"k":"run2","t":"17:30"}],'
          '"7":[{"k":"lift","n":"Legs","t":"08:00"}]}}]}';
      final week = RegularWeekHistory.parse(old).weekFor('2027-01-06');
      expect(week.rowsOn(3).single, const WeekItem.longRun());
      expect(week.rowsOn(5).single, const WeekItem.run2());
      expect(week.rowsOn(3).single.time, isNull);
      expect(week.rowsOn(7).single.time, '08:00');
    });

    test('toJson never writes a time for a run', () {
      const week = RegularWeek({
        3: [WeekItem(WeekItemKind.longRun, time: '18:30')],
      });
      expect(week.toJson()['3'], [
        {'k': 'long'},
      ]);
    });
  });
}
