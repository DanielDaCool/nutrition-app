// Reads and writes the training plan: the regular week and plan settings
// (KeyValues, keys `training.*`) and one-week overrides (TrainingOverrides).

import 'package:drift/drift.dart';

import '../../core/day_key.dart';
import '../../data/db/database.dart';
import 'plan_logic.dart';
import 'training_kinds.dart';
import 'training_repository.dart';

/// Everything stored about the plan, parsed.
class TrainingSettings {
  const TrainingSettings({
    required this.week,
    required this.style,
    required this.endDayKey,
    required this.timeTrial,
    required this.startKm,
    required this.notifyTime,
  });

  final RegularWeekHistory week;
  final PlanStyle style;
  final String endDayKey;
  final bool timeTrial;

  /// Typed by the user; null = work it out from Strava.
  final double? startKm;
  final String notifyTime;

  PlanConfig config(double effectiveStartKm) => PlanConfig(
    startKm: effectiveStartKm,
    endDayKey: endDayKey,
    style: style,
    timeTrial: timeTrial,
  );

  static TrainingSettings parse(Map<String, String> kv) {
    final style = PlanStyle.values.where(
      (s) => s.name == kv[TrainingKeys.planStyle],
    );
    final end = kv[TrainingKeys.endDate];
    var endOk = false;
    if (end != null) {
      try {
        startOfDay(end);
        endOk = true;
      } on FormatException {
        endOk = false;
      }
    }
    final notify = kv[TrainingKeys.notifyTime];
    return TrainingSettings(
      week: RegularWeekHistory.parse(kv[TrainingKeys.week]),
      style: style.isEmpty ? PlanStyle.easyOnly : style.first,
      endDayKey: endOk ? end! : defaultPlanEndDayKey,
      timeTrial: kv[TrainingKeys.timeTrial] != '0',
      startKm: double.tryParse(kv[TrainingKeys.startKm] ?? ''),
      notifyTime: notify != null && RegExp(r'^\d\d:\d\d$').hasMatch(notify)
          ? notify
          : '07:00',
    );
  }
}

Stream<TrainingSettings> watchTrainingSettings(AppDatabase db) =>
    (db.select(
      db.keyValues,
    )..where((t) => t.key.like('training.%'))).watch().map(
      (rows) => TrainingSettings.parse({for (final r in rows) r.key: r.value}),
    );

Future<TrainingSettings> readTrainingSettings(AppDatabase db) async {
  final rows = await (db.select(
    db.keyValues,
  )..where((t) => t.key.like('training.%'))).get();
  return TrainingSettings.parse({for (final r in rows) r.key: r.value});
}

/// Saves the regular week from [today] on. Past weeks keep the week they had.
/// One-week changes from today on are dropped: they were made against the
/// old week.
Future<void> writeRegularWeek(
  AppDatabase db, {
  required String today,
  required RegularWeek week,
  required List<String> lifts,
}) => db.transaction(() async {
  final current = RegularWeekHistory.parse(
    await readTrainingKey(db, TrainingKeys.week),
  );
  final next = current.saved(from: today, week: week, lifts: lifts);
  await writeTrainingKey(db, TrainingKeys.week, next.toJsonString());
  await (db.delete(
    db.trainingOverrides,
  )..where((t) => t.dayKey.isBiggerOrEqualValue(today))).go();
});

Future<void> savePlanStyle(AppDatabase db, PlanStyle style) =>
    writeTrainingKey(db, TrainingKeys.planStyle, style.name);

Future<void> saveEndDate(AppDatabase db, String dayKey) =>
    writeTrainingKey(db, TrainingKeys.endDate, dayKey);

Future<void> saveTimeTrial(AppDatabase db, bool on) =>
    writeTrainingKey(db, TrainingKeys.timeTrial, on ? '1' : '0');

/// Null clears the typed value (back to the default start km).
Future<void> saveStartKm(AppDatabase db, double? km) => km == null
    ? deleteTrainingKey(db, TrainingKeys.startKm)
    : writeTrainingKey(db, TrainingKeys.startKm, km.toString());

Future<void> saveNotifyTime(AppDatabase db, String hhmm) =>
    writeTrainingKey(db, TrainingKeys.notifyTime, hhmm);

DayOverride _toOverride(TrainingOverride r) => DayOverride(
  r.dayKey,
  OverrideKind.values[r.kind.clamp(0, OverrideKind.values.length - 1)],
  r.newDayKey,
);

Stream<List<DayOverride>> watchOverrides(AppDatabase db) => db
    .select(db.trainingOverrides)
    .watch()
    .map((rows) => rows.map(_toOverride).toList());

Future<List<DayOverride>> readOverrides(AppDatabase db) async =>
    (await db.select(db.trainingOverrides).get()).map(_toOverride).toList();

Future<void> _put(
  AppDatabase db,
  String dayKey,
  OverrideKind kind,
  String? newDayKey,
  DateTime now,
) => db
    .into(db.trainingOverrides)
    .insert(
      TrainingOverridesCompanion.insert(
        dayKey: dayKey,
        kind: kind.index,
        newDayKey: Value(newDayKey),
        createdAt: now,
      ),
      mode: InsertMode.insertOrReplace,
    );

/// Removes the change on [dayKey]; for a swap, its partner's row too.
Future<void> clearOverride(AppDatabase db, String dayKey) =>
    db.transaction(() async {
      final row = await (db.select(
        db.trainingOverrides,
      )..where((t) => t.dayKey.equals(dayKey))).getSingleOrNull();
      if (row == null) return;
      await (db.delete(
        db.trainingOverrides,
      )..where((t) => t.dayKey.equals(dayKey))).go();
      if (row.kind == OverrideKind.swap.index && row.newDayKey != null) {
        await (db.delete(db.trainingOverrides)..where(
              (t) =>
                  t.dayKey.equals(row.newDayKey!) &
                  t.kind.equals(OverrideKind.swap.index) &
                  t.newDayKey.equals(dayKey),
            ))
            .go();
      }
    });

Future<void> skipDay(AppDatabase db, String dayKey, DateTime now) =>
    db.transaction(() async {
      await clearOverride(db, dayKey);
      await _put(db, dayKey, OverrideKind.skip, null, now);
    });

Future<void> moveDay(
  AppDatabase db,
  String dayKey,
  String newDayKey,
  DateTime now,
) => db.transaction(() async {
  await clearOverride(db, dayKey);
  await _put(db, dayKey, OverrideKind.move, newDayKey, now);
});

Future<void> swapDays(AppDatabase db, String a, String b, DateTime now) =>
    db.transaction(() async {
      await clearOverride(db, a);
      await clearOverride(db, b);
      await _put(db, a, OverrideKind.swap, b, now);
      await _put(db, b, OverrideKind.swap, a, now);
    });

/// Prefix of the keys that hold a session's hand-set checkbox.
const sessionDonePrefix = 'training.done.';

Map<String, bool> _parseOverrides(Iterable<KeyValue> rows) => {
  for (final r in rows)
    if (r.key.startsWith(sessionDonePrefix) &&
        (r.value == '1' || r.value == '0'))
      r.key.substring(sessionDonePrefix.length): r.value == '1',
};

/// Sessions checked ('1') or unchecked ('0') by hand, by [PlannedSession.id].
/// Keys of sessions that no longer exist are simply never looked up.
Future<Map<String, bool>> readSessionOverrides(AppDatabase db) async =>
    _parseOverrides(
      await (db.select(
        db.keyValues,
      )..where((t) => t.key.like('$sessionDonePrefix%'))).get(),
    );

Stream<Map<String, bool>> watchSessionOverrides(AppDatabase db) =>
    (db.select(db.keyValues)..where((t) => t.key.like('$sessionDonePrefix%')))
        .watch()
        .map(_parseOverrides);

/// A tap on a session's checkbox: the hand-set value becomes the opposite of
/// what is shown now ([effective]); if that is what the workouts say anyway
/// ([auto]), the key is removed so the box follows the workouts again.
Future<void> toggleSessionDone(
  AppDatabase db,
  String sessionId, {
  required bool effective,
  required bool auto,
}) {
  final key = '$sessionDonePrefix$sessionId';
  final next = !effective;
  if (next == auto) return deleteTrainingKey(db, key);
  return writeTrainingKey(db, key, next ? '1' : '0');
}
