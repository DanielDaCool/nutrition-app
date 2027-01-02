// The training plan rules (docs/training-plan.md section 6): weekly km, run
// types, sessions per day, one-week overrides and done matching. Plain Dart,
// no Flutter or DB imports.

import '../../core/day_key.dart';
import 'regular_week.dart';

export 'regular_week.dart';

/// Week 1 starts here (a Sunday).
const planStartDayKey = '2026-12-27';

/// Default plan end (a Saturday): 15 weeks.
const defaultPlanEndDayKey = '2027-04-10';

/// Weekly km never grows past this.
const maxWeeklyKm = 25.0;

/// Used when there is no running data before week 1.
const defaultStartKm = 6.0;

/// Shortest planned run. Applies only when the start km can hold two runs of
/// it (startKm >= 2 * minRunKm); smaller starts keep the plain 60/40 split.
const minRunKm = 3.0;

/// Lighter weeks: 75% of the previous week.
const lighterWeeks = {4, 8, 12};

/// Weeks that get the optional 3 km time trial instead of run 2.
const timeTrialWeeks = {3, 8, 13};

/// First week with a faster session in "Easy + one faster".
const firstFasterWeek = 7;

enum PlanStyle {
  easyOnly('Easy only'),
  easyPlusFaster('Easy + one faster');

  const PlanStyle(this.label);
  final String label;
}

/// Description of a plain easy run.
const easyRunDescription = 'Zone 2 (easy, you can talk)';

enum RunType { easy, strides, intervals, tempo, timeTrial }

/// What one planned run is.
class RunPlan {
  const RunPlan({
    required this.type,
    required this.distanceKm,
    required this.description,
    this.strides,
  });

  final RunType type;
  final double distanceKm;

  /// Short text for the session, e.g. "Easy, zone 2".
  final String description;

  /// Unused: strides are no longer planned.
  final int? strides;
}

/// The start km and end date that applied from one week on.
class PlanParams {
  const PlanParams(this.from, this.startKm, this.endDayKey);

  /// Sunday of the first week these values apply to ('0000-00-00' = always).
  final String from;
  final double startKm;
  final String endDayKey;

  Map<String, Object?> toJson() => {
    'from': from,
    'km': startKm,
    'end': endDayKey,
  };

  static PlanParams? fromJson(Object? j) {
    if (j is! Map) return null;
    final from = j['from'];
    final km = j['km'];
    final end = j['end'];
    if (from is! String || km is! num || end is! String) return null;
    return PlanParams(from, km.toDouble(), end);
  }
}

class PlanConfig {
  const PlanConfig({
    this.startKm = defaultStartKm,
    this.endDayKey = defaultPlanEndDayKey,
    this.style = PlanStyle.easyOnly,
    this.timeTrial = true,
    this.startDayKey = planStartDayKey,
    this.history = const [],
  });

  /// The current start km and end date.
  final double startKm;
  final String endDayKey;

  /// Earlier start km / end dates, oldest first: a week that started before a
  /// change keeps the values it was planned with. Empty = the current values
  /// apply to every week.
  final List<PlanParams> history;

  /// The start km and end date that apply to the week starting [weekStart].
  PlanParams paramsAt(String weekStart) {
    var found = PlanParams('0000-00-00', startKm, endDayKey);
    if (history.isEmpty) return found;
    found = history.first;
    for (final p in history) {
      if (p.from.compareTo(weekStart) <= 0) found = p;
    }
    return found;
  }

  final PlanStyle style;
  final bool timeTrial;
  final String startDayKey;

  int get numWeeks {
    final d = daysBetween(startDayKey, endDayKey);
    return d < 0 ? 1 : d ~/ 7 + 1;
  }

  /// 1 for the first plan week; zero or negative before it.
  int weekNumberOf(String dayKey) =>
      (daysBetween(startDayKey, dayKey) / 7).floor() + 1;

  bool inPlan(String dayKey) =>
      dayKey.compareTo(startDayKey) >= 0 && dayKey.compareTo(endDayKey) <= 0;
}

/// Round to the nearest 0.5.
double roundHalf(double x) => (x * 2).round() / 2;

/// Targets for one plan week.
class WeekTarget {
  const WeekTarget({
    required this.week,
    required this.km,
    required this.longRun,
    required this.run2,
    required this.lighter,
    required this.last,
  });

  final int week;

  /// Weekly km before rounding.
  final double km;
  final RunPlan longRun;

  /// What Friday's short run is: easy, faster or the time trial.
  final RunPlan run2;
  final bool lighter;
  final bool last;

  /// Sum of the two planned runs.
  double get plannedKm => longRun.distanceKm + run2.distanceKm;
}

const _intervalSets = ['6 x 400 m', '5 x 800 m', '4 x 1 km'];

/// Targets for every week of the plan, week 1 first.
List<WeekTarget> weekTargets(PlanConfig c) {
  final n = c.numWeeks;
  final out = <WeekTarget>[];
  var base = 0.0;
  double? prevStartKm;
  var fasterIndex = 0;
  for (var w = 1; w <= n; w++) {
    // A week that started before a change keeps the start km and end date it
    // was planned with; a changed start km starts a new base that week.
    final p = c.paramsAt(addDays(c.startDayKey, 7 * (w - 1)));
    final reset = prevStartKm != p.startKm;
    prevStartKm = p.startKm;
    if (reset) base = p.startKm.clamp(0, maxWeeklyKm).toDouble();
    final d = daysBetween(c.startDayKey, p.endDayKey);
    final last = w == (d < 0 ? 1 : d ~/ 7 + 1);
    final lighter = !last && lighterWeeks.contains(w);
    double km;
    if (last) {
      km = base * 0.6;
    } else if (lighter) {
      km = base * 0.75;
    } else {
      if (!reset) base = (base * 1.1).clamp(0, maxWeeklyKm).toDouble();
      km = base;
    }
    var longKm = roundHalf(km * 0.6);
    var run2Km = roundHalf(km * 0.4);
    if (p.startKm >= 2 * minRunKm) {
      if (longKm < minRunKm) longKm = minRunKm;
      if (run2Km < minRunKm) run2Km = minRunKm;
    }
    final trial = c.timeTrial && !last && timeTrialWeeks.contains(w);
    final allEasy = last || lighter;
    final RunPlan run2;
    if (trial) {
      run2 = const RunPlan(
        type: RunType.timeTrial,
        distanceKm: 3,
        description: '3 km time trial, easy warm-up and cool-down',
      );
    } else if (c.style == PlanStyle.easyPlusFaster &&
        w >= firstFasterWeek &&
        !allEasy) {
      final k = fasterIndex++;
      if (k.isEven) {
        final set = _intervalSets[(k ~/ 2) % _intervalSets.length];
        run2 = RunPlan(
          type: RunType.intervals,
          distanceKm: run2Km,
          description: 'Intervals $set, 10-15 min warm-up and cool-down',
        );
      } else {
        run2 = RunPlan(
          type: RunType.tempo,
          distanceKm: run2Km,
          description:
              'Tempo 15-20 min, comfortably hard, 10-15 min warm-up and '
              'cool-down',
        );
      }
    } else {
      run2 = RunPlan(
        type: RunType.easy,
        distanceKm: run2Km,
        description: easyRunDescription,
      );
    }
    out.add(
      WeekTarget(
        week: w,
        km: km,
        longRun: RunPlan(
          type: RunType.easy,
          distanceKm: longKm,
          description: easyRunDescription,
        ),
        run2: run2,
        lighter: lighter,
        last: last,
      ),
    );
  }
  return out;
}

enum OverrideKind { skip, move, swap }

/// A one-week change keyed by the planned day (mirrors TrainingOverrides).
class DayOverride {
  const DayOverride(this.dayKey, this.kind, [this.newDayKey]);
  final String dayKey;
  final OverrideKind kind;
  final String? newDayKey;
}

/// One planned session on a day.
class PlannedSession {
  const PlannedSession({
    required this.dayKey,
    required this.plannedDayKey,
    required this.item,
    this.run,
  });

  /// The day it happens on after overrides.
  final String dayKey;

  /// The day the regular week had it on.
  final String plannedDayKey;
  final WeekItem item;

  /// Set for runs.
  final RunPlan? run;

  bool get moved => dayKey != plannedDayKey;
  bool get isRun => item.isRun;

  String get title => item.label;

  /// "Long run 3.5 km zone 2", "Tempo 5 km", or the lift name.
  String get heading {
    final r = run;
    if (r == null) return item.label;
    final name = switch (r.type) {
      RunType.timeTrial => 'Time trial',
      RunType.intervals => 'Intervals',
      RunType.tempo => 'Tempo',
      _ => item.label,
    };
    final easy = r.type == RunType.easy || r.type == RunType.strides;
    return '$name ${formatKm(r.distanceKm)}${easy ? ' zone 2' : ''}';
  }

  String get id => '$plannedDayKey|${item.label}|${item.time ?? ''}';
}

class DayPlan {
  const DayPlan(this.dayKey, this.sessions, [this.skipped = const []]);
  final String dayKey;
  final List<PlannedSession> sessions;

  /// Sessions planned on this day that a skip override removed.
  final List<PlannedSession> skipped;
}

enum PlanPhase {
  notStarted('Not started'),
  base('Base'),
  build('Build'),
  lighter('Lighter week'),
  finalWeek('Final week'),
  finished('Finished');

  const PlanPhase(this.label);
  final String label;
}

class WeekPlan {
  const WeekPlan({
    required this.weekStart,
    required this.weekNumber,
    required this.numWeeks,
    required this.phase,
    required this.targetKm,
    required this.days,
    required this.warnings,
  });

  final String weekStart;

  /// Zero or negative before the plan starts, above [numWeeks] after it.
  final int weekNumber;
  final int numWeeks;
  final PlanPhase phase;

  /// Planned run km this week (0 outside the plan).
  final double targetKm;
  final List<DayPlan> days;
  final List<PlanWarning> warnings;

  bool get inPlan => weekNumber >= 1 && weekNumber <= numWeeks;

  Iterable<PlannedSession> get sessions => days.expand((d) => d.sessions);
}

/// The week starting on Sunday [weekStart]. [regularFor] gives the regular
/// week in force on a day. Sessions outside the plan dates are left out.
WeekPlan buildWeekPlan({
  required PlanConfig config,
  required String weekStart,
  required RegularWeek Function(String dayKey) regularFor,
  List<DayOverride> overrides = const [],
}) {
  final weekNumber = config.weekNumberOf(weekStart);
  final targets = weekTargets(config);
  WeekTarget? targetOf(int week) =>
      week >= 1 && week <= targets.length ? targets[week - 1] : null;
  final target = targetOf(weekNumber);
  final dayKeys = [for (var i = 0; i < 7; i++) addDays(weekStart, i)];

  // What the regular week has on any day (of this or another week).
  List<PlannedSession> plannedOn(String d) {
    final t = targetOf(config.weekNumberOf(d));
    if (t == null || !config.inPlan(d)) return const [];
    final list = <PlannedSession>[];
    for (final item in regularFor(d).itemsOn(startOfDay(d).weekday)) {
      RunPlan? run;
      if (item.kind == WeekItemKind.longRun) run = t.longRun;
      if (item.kind == WeekItemKind.run2) run = t.run2;
      list.add(
        PlannedSession(dayKey: d, plannedDayKey: d, item: item, run: run),
      );
    }
    return list;
  }

  final planned = {for (final d in dayKeys) d: plannedOn(d)};
  var targetKm = 0.0;
  for (final list in planned.values) {
    for (final s in list) {
      targetKm += s.run?.distanceKm ?? 0;
    }
  }

  PlannedSession movedTo(PlannedSession s, String to) => PlannedSession(
    dayKey: to,
    plannedDayKey: s.plannedDayKey,
    item: s.item,
    run: s.run,
  );

  final byDay = {for (final o in overrides) o.dayKey: o};
  final out = {for (final d in dayKeys) d: <PlannedSession>[]};
  final skipped = <String, List<PlannedSession>>{};
  for (final d in dayKeys) {
    final o = byDay[d];
    final to = o?.newDayKey;
    if (o == null || (o.kind == OverrideKind.swap && !out.containsKey(to))) {
      out[d]!.addAll(planned[d]!);
    } else if (o.kind == OverrideKind.skip) {
      skipped[d] = planned[d]!;
    } else if (to == null) {
      out[d]!.addAll(planned[d]!);
    } else if (out.containsKey(to)) {
      out[to]!.addAll([for (final s in planned[d]!) movedTo(s, to)]);
    }
    // A move to a day of another week shows in that week (see below).
  }
  // Sessions moved here from a day of another week.
  for (final o in overrides) {
    final to = o.newDayKey;
    if (o.kind != OverrideKind.move || to == null || !out.containsKey(to)) {
      continue;
    }
    if (out.containsKey(o.dayKey)) continue;
    out[to]!.addAll([for (final s in plannedOn(o.dayKey)) movedTo(s, to)]);
  }
  for (final d in dayKeys) {
    out[d]!.sort(
      (a, b) => (a.item.time ?? '99').compareTo(b.item.time ?? '99'),
    );
  }

  final PlanPhase phase;
  if (weekNumber < 1) {
    phase = PlanPhase.notStarted;
  } else if (target == null) {
    phase = PlanPhase.finished;
  } else if (target.last) {
    phase = PlanPhase.finalWeek;
  } else if (target.lighter) {
    phase = PlanPhase.lighter;
  } else if (weekNumber < firstFasterWeek) {
    phase = PlanPhase.base;
  } else {
    phase = PlanPhase.build;
  }

  return WeekPlan(
    weekStart: weekStart,
    weekNumber: weekNumber,
    numWeeks: config.numWeeks,
    phase: phase,
    targetKm: targetKm,
    days: [
      for (final d in dayKeys) DayPlan(d, out[d]!, skipped[d] ?? const []),
    ],
    warnings: target == null
        ? const []
        : weekWarnings([
            for (final d in dayKeys) [for (final s in out[d]!) s.item],
          ], wrap: false),
  );
}

/// What was recorded on one day.
class DayDone {
  const DayDone({this.run = false, this.lift = false});
  final bool run;
  final bool lift;
}

/// Run on that day => run done; lift activity or workout => lift done.
bool sessionDone(PlannedSession s, DayDone done) =>
    s.isRun ? done.run : done.lift;

/// The shortest planned run among [sessions] (null when none has one). A day
/// with two runs counts a run for the smaller one.
double? plannedRunKmOf(Iterable<PlannedSession> sessions) {
  double? best;
  for (final s in sessions) {
    final km = s.run?.distanceKm;
    if (km != null && (best == null || km < best)) best = km;
  }
  return best;
}

/// "7 km", "7.5 km".
String formatKm(double km) {
  final t = km == km.roundToDouble()
      ? km.toStringAsFixed(0)
      : km.toStringAsFixed(1);
  return '$t km';
}
