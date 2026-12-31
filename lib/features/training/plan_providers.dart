// Riverpod glue for the training plan: settings, the current and next week,
// done status and the actions the screens call.

import 'dart:io' show Platform;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_features.dart';
import '../../core/day_key.dart';
import '../../data/db/database.dart';
import '../../domain/models.dart';
import '../activity/activity_providers.dart';
import 'calendar_channel_gateway.dart';
import 'calendar_sync.dart';
import 'pace_logic.dart';
import 'plan_logic.dart';
import 'plan_repository.dart';
import 'training_kinds.dart';
import 'training_notifications.dart';
import 'training_repository.dart';

/// Callbacks run after the plan changed (regular week saved, a session moved,
/// skipped or swapped, plan style, end date, time trial or start km changed).
/// By default: post the session notification if a change made it due, and
/// rewrite the calendar events.
typedef TrainingPlanChangedCallback = Future<void> Function();

/// Posts the session notification. Replaced in tests.
final sessionNotifierProvider = Provider<SessionNotifier>(
  (ref) => LocalSessionNotifier(),
);

/// The device calendar API; null where it isn't available (no calendar row,
/// no events). Android only, and only while Training is on. Replaced in tests.
final calendarGatewayProvider = Provider<CalendarGateway?>((ref) {
  if (kIsWeb || !Platform.isAndroid) return null;
  if (!ref.watch(featureEnabledProvider(AppFeature.training))) return null;
  return ChannelCalendarGateway();
});

final trainingPlanChangedProvider = Provider<List<TrainingPlanChangedCallback>>(
  (ref) => [
    () async {
      await runNotifyCheck(
        ref.read(databaseProvider),
        ref.read(clockProvider)(),
        ref.read(sessionNotifierProvider),
      );
    },
    () async {
      final gateway = ref.read(calendarGatewayProvider);
      if (gateway == null) return;
      await syncCalendar(
        ref.read(databaseProvider),
        gateway,
        ref.read(clockProvider)(),
      );
    },
  ],
);

/// Run on app open and resume: the notification if it is due, and the
/// calendar rewrite once a day.
final trainingOnOpenProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    final db = ref.read(databaseProvider);
    final now = ref.read(clockProvider)();
    await runNotifyCheck(db, now, ref.read(sessionNotifierProvider));
    final gateway = ref.read(calendarGatewayProvider);
    if (gateway != null) await syncCalendar(db, gateway, now, force: false);
  },
);

final notifyEnabledProvider = StreamProvider<bool>(
  (ref) => watchTrainingKey(
    ref.watch(databaseProvider),
    TrainingKeys.notifyEnabled,
  ).map((v) => v == '1'),
);

final calendarIdProvider = StreamProvider<String?>(
  (ref) =>
      watchTrainingKey(ref.watch(databaseProvider), TrainingKeys.calendarId),
);

final trainingSettingsProvider = StreamProvider<TrainingSettings>(
  (ref) => watchTrainingSettings(ref.watch(databaseProvider)),
);

final trainingOverridesProvider = StreamProvider<List<DayOverride>>(
  (ref) => watchOverrides(ref.watch(databaseProvider)),
);

/// The plan settings as a [PlanConfig]; start km is the typed value, else 6 km.
final trainingConfigProvider = Provider<AsyncValue<PlanConfig>>((ref) {
  final s = ref.watch(trainingSettingsProvider);
  if (s.hasError) return AsyncError(s.error!, s.stackTrace!);
  final settings = s.value;
  if (settings == null) return const AsyncLoading();
  final startKm = settings.startKm ?? defaultStartKm;
  return AsyncData(settings.config(startKm));
});

/// What the settings screen shows for the start km.
final trainingEffectiveStartKmProvider = Provider<double?>(
  (ref) => ref.watch(trainingConfigProvider).value?.startKm,
);

final trainingActivitiesRangeProvider =
    StreamProvider.family<List<TrainingActivity>, (String from, String to)>((
      ref,
      range,
    ) {
      final db = ref.watch(databaseProvider);
      return (db.select(db.trainingActivities)
            ..where((t) => t.dayKey.isBetweenValues(range.$1, range.$2))
            ..orderBy([(t) => OrderingTerm.asc(t.startTime)]))
          .watch();
    });

/// The newest synced activities, newest first.
final recentTrainingActivitiesProvider = StreamProvider<List<TrainingActivity>>(
  (ref) {
    final db = ref.watch(databaseProvider);
    return (db.select(db.trainingActivities)
          ..orderBy([(t) => OrderingTerm.desc(t.startTime)])
          ..limit(5))
        .watch();
  },
);

final _runTitle = RegExp(r'run|jog', caseSensitive: false);

/// Shortest Health Connect run that counts as the planned run. These workouts
/// have no distance stored, so the duration stands in for it.
const minHealthConnectRun = Duration(minutes: 18);

/// Done status of one day.
///
/// - A run activity (Strava) of at least 90% of the minimum run length means
///   the run is done (no distance counts too).
/// - A Health Connect workout titled like a run counts as the run only if it
///   lasted at least [minHealthConnectRun].
/// - A lift activity or any other Health Connect workout means the lift is
///   done.
DayDone dayDoneFor(
  String dayKey,
  List<TrainingActivity> activities,
  List<WorkoutSummary> workouts,
) {
  var run = false;
  var lift = false;
  for (final a in activities) {
    if (a.dayKey != dayKey) continue;
    if (a.kind == TrainingActivityKind.run.index) {
      final km = a.distanceKm;
      if (km == null || km >= minRunKm * 0.9) run = true;
    } else {
      lift = true;
    }
  }
  for (final w in workouts) {
    if (_runTitle.hasMatch(w.title)) {
      if (w.end.difference(w.start) >= minHealthConnectRun) run = true;
    } else {
      lift = true;
    }
  }
  return DayDone(run: run, lift: lift);
}

/// How far back past runs count for the suggested pace.
const paceLookbackDays = 56;

/// The suggested easy pace from the last [paceLookbackDays] days of runs.
final easyPaceProvider = Provider<EasyPace>((ref) {
  final today = dayKeyOf(ref.watch(clockProvider)());
  final acts = ref.watch(
    trainingActivitiesRangeProvider((addDays(today, -paceLookbackDays), today)),
  );
  return suggestEasyPace([
    for (final a in acts.value ?? const <TrainingActivity>[])
      if (a.kind == TrainingActivityKind.run.index && a.distanceKm != null)
        RunSample(
          distanceKm: a.distanceKm!,
          movingSeconds: a.movingSeconds,
          avgHeartRate: a.avgHeartRate,
        ),
  ]);
});

class UpcomingSession {
  const UpcomingSession(this.session);
  final PlannedSession session;
}

/// What the Training tab shows.
class TrainingView {
  const TrainingView({
    required this.today,
    required this.config,
    required this.week,
    required this.nextWeek,
    required this.done,
    required this.doneKm,
    required this.upcoming,
    required this.newWarnings,
    required this.regularWarnings,
  });

  final String today;
  final PlanConfig config;
  final WeekPlan week;
  final WeekPlan nextWeek;

  /// Done status per day key, current and next week.
  final Map<String, DayDone> done;

  /// Run km logged this week.
  final double doneKm;

  /// Sessions from today on that are not done yet, in order.
  final List<PlannedSession> upcoming;

  /// This week's warnings that the regular week doesn't already have (they
  /// come from one-week changes).
  final List<PlanWarning> newWarnings;
  final List<PlanWarning> regularWarnings;

  bool isDone(PlannedSession s) =>
      sessionDone(s, done[s.dayKey] ?? const DayDone());
}

final trainingViewProvider = Provider<AsyncValue<TrainingView>>((ref) {
  final today = dayKeyOf(ref.watch(clockProvider)());
  final config = ref.watch(trainingConfigProvider);
  final settings = ref.watch(trainingSettingsProvider);
  final overrides = ref.watch(trainingOverridesProvider);
  final weekStart = weekStartOf(today);
  final nextStart = addDays(weekStart, 7);
  final end = addDays(nextStart, 6);
  final acts = ref.watch(trainingActivitiesRangeProvider((weekStart, end)));
  final hc = ref.watch(activityRangeProvider((weekStart, end)));

  for (final v in <AsyncValue<Object?>>[config, settings, overrides, acts]) {
    if (v.hasError) return AsyncError(v.error!, v.stackTrace!);
  }
  final cfg = config.value;
  final st = settings.value;
  final ov = overrides.value;
  final activities = acts.value;
  if (cfg == null || st == null || ov == null || activities == null) {
    return const AsyncLoading();
  }
  // Health Connect is optional: while it loads or fails, rely on Strava.
  final hcDays = {
    for (final d in hc.value ?? const <DayActivity>[]) d.dayKey: d,
  };

  WeekPlan build(String start) => buildWeekPlan(
    config: cfg,
    weekStart: start,
    regularFor: st.week.weekFor,
    overrides: ov,
  );
  final week = build(weekStart);
  final next = build(nextStart);

  final done = <String, DayDone>{};
  for (final p in [week, next]) {
    for (final d in p.days) {
      done[d.dayKey] = dayDoneFor(
        d.dayKey,
        activities,
        hcDays[d.dayKey]?.workouts ?? const [],
      );
    }
  }
  final doneKm = activities
      .where(
        (a) =>
            a.kind == TrainingActivityKind.run.index &&
            a.dayKey.compareTo(weekStart) >= 0 &&
            a.dayKey.compareTo(nextStart) < 0,
      )
      .fold<double>(0, (s, a) => s + (a.distanceKm ?? 0));

  final upcoming = <PlannedSession>[
    for (final p in [week, next])
      for (final d in p.days)
        if (d.dayKey.compareTo(today) >= 0)
          for (final s in d.sessions)
            if (!sessionDone(s, done[d.dayKey]!)) s,
  ];

  // Warnings the regular week itself already has are not news every week.
  final regular = weekWarnings([
    for (final d in week.days)
      st.week.weekFor(d.dayKey).itemsOn(startOfDay(d.dayKey).weekday),
  ], wrap: false);
  final known = {for (final w in regular) w.message};
  final fresh = [
    for (final w in week.warnings)
      if (!known.contains(w.message)) w,
  ];

  return AsyncData(
    TrainingView(
      today: today,
      config: cfg,
      week: week,
      nextWeek: next,
      done: done,
      doneKm: doneKm,
      upcoming: upcoming,
      newWarnings: fresh,
      regularWarnings: regular,
    ),
  );
});

/// Writes to the plan and runs the "plan changed" callbacks after each save.
class TrainingPlanActions {
  TrainingPlanActions(this._ref);
  final Ref _ref;

  AppDatabase get _db => _ref.read(databaseProvider);
  DateTime get _now => _ref.read(clockProvider)();

  Future<void> _changed() async {
    for (final cb in _ref.read(trainingPlanChangedProvider)) {
      try {
        await cb();
      } catch (_) {
        // A failed reschedule must not undo or hide the save.
      }
    }
  }

  Future<void> saveRegularWeek(RegularWeek week, List<String> lifts) async {
    await writeRegularWeek(
      _db,
      today: dayKeyOf(_now),
      week: week,
      lifts: lifts,
    );
    await _changed();
  }

  Future<void> setStyle(PlanStyle style) async {
    await savePlanStyle(_db, style);
    await _changed();
  }

  Future<void> setEndDate(String dayKey) async {
    await saveEndDate(_db, dayKey);
    await _changed();
  }

  Future<void> setTimeTrial(bool on) async {
    await saveTimeTrial(_db, on);
    await _changed();
  }

  Future<void> setStartKm(double? km) async {
    await saveStartKm(_db, km);
    await _changed();
  }

  Future<void> setNotifyTime(String hhmm) async {
    await saveNotifyTime(_db, hhmm);
    await _changed();
  }

  Future<void> skip(String plannedDayKey) async {
    await skipDay(_db, plannedDayKey, _now);
    await _changed();
  }

  Future<void> move(String plannedDayKey, String toDayKey) async {
    await moveDay(_db, plannedDayKey, toDayKey, _now);
    await _changed();
  }

  Future<void> swap(String plannedDayKey, String withDayKey) async {
    await swapDays(_db, plannedDayKey, withDayKey, _now);
    await _changed();
  }

  Future<void> undo(String plannedDayKey) async {
    await clearOverride(_db, plannedDayKey);
    await _changed();
  }
}

final trainingPlanActionsProvider = Provider<TrainingPlanActions>(
  TrainingPlanActions.new,
);
