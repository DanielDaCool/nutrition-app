// Pulls runs and lifts from Strava into TrainingActivities and LiftSets.
// About 10 requests per sync at most: one activity list, then one detail
// (lifts) or one stream (runs) per activity not stored yet, plus the zones
// about once a day.

import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../data/db/database.dart';
import '../hevy_parser.dart';
import '../training_kinds.dart';
import '../training_repository.dart';
import 'strava_api.dart';
import 'strava_mapping.dart';
import 'strava_store.dart';

/// Outcome of one sync. [error] is a user-facing message.
class StravaSyncResult {
  const StravaSyncResult({
    this.newActivities = 0,
    this.error,
    this.notConnected = false,
    this.moreToFetch = false,
  });

  final int newActivities;
  final String? error;
  final bool notConnected;

  /// The per-sync request budget ran out; the next sync continues.
  final bool moreToFetch;

  bool get ok => error == null && !notConnected;
}

class StravaSync {
  StravaSync({
    required this.db,
    required this.api,
    required this.store,
    required this.now,
    this.maxDetailRequests = 8,
    this.firstSyncDays = 56,
  });

  final AppDatabase db;
  final StravaApi api;
  final StravaStore store;
  final DateTime Function() now;

  /// Cap on per-activity requests (detail or stream) in one sync.
  final int maxDetailRequests;

  /// How far back the very first sync looks.
  final int firstSyncDays;

  /// Each sync re-lists this many days before the newest one it has seen, so a
  /// run that reaches Strava late (watch synced days later) is still picked up.
  /// Activities already stored are only updated when their list data changed
  /// (a run re-fetches its heart rate only when its distance or time did).
  static const syncOverlapDays = 14;

  /// Activities per list request, and how many pages one sync reads.
  static const listPageSize = 100;
  static const maxListPages = 5;

  /// A lift with no sets is re-fetched (Hevy may not have written its text
  /// yet) only while it started within this long ago.
  static const liftRetryWindow = Duration(hours: 48);

  bool _running = false;

  Future<StravaSyncResult> sync() async {
    if (_running) return const StravaSyncResult();
    _running = true;
    try {
      return await _sync();
    } finally {
      _running = false;
    }
  }

  Future<StravaSyncResult> _sync() async {
    if (await store.tokens() == null) {
      return const StravaSyncResult(notConnected: true);
    }
    final started = now();
    try {
      await _refreshZonesIfStale(started);
      final result = await _syncActivities(started);
      if (!result.moreToFetch) {
        await writeTrainingKey(
          db,
          TrainingKeys.syncedThrough,
          started.toUtc().toIso8601String(),
        );
      }
      await writeTrainingKey(
        db,
        TrainingKeys.lastSyncAt,
        started.toUtc().toIso8601String(),
      );
      await deleteTrainingKey(db, TrainingKeys.lastSyncError);
      return result;
    } on StravaException catch (e) {
      await writeTrainingKey(db, TrainingKeys.lastSyncError, e.message);
      if (e.needsReconnect == true) {
        await deleteTrainingKey(db, TrainingKeys.stravaConnected);
      }
      return StravaSyncResult(error: e.message);
    }
  }

  Future<void> _refreshZonesIfStale(DateTime at) async {
    final last = DateTime.tryParse(
      await readTrainingKey(db, TrainingKeys.hrZonesAt) ?? '',
    );
    if (last != null && at.difference(last) < const Duration(hours: 24)) return;
    try {
      final zones = parseHrZones(await api.getZones());
      if (zones.isEmpty) return;
      await writeTrainingKey(
        db,
        TrainingKeys.hrZones,
        jsonEncode([for (final z in zones) z.toJson()]),
      );
      await writeTrainingKey(
        db,
        TrainingKeys.hrZonesAt,
        at.toUtc().toIso8601String(),
      );
    } on StravaException catch (e) {
      // Zones are a nice-to-have; only stop for problems that affect
      // everything else too.
      if (e.rateLimited || e.needsReconnect == true) rethrow;
    }
  }

  Future<List<HrZone>> _storedZones() async {
    final raw = await readTrainingKey(db, TrainingKeys.hrZones);
    if (raw == null) return const [];
    return [
      for (final z in jsonDecode(raw) as List)
        HrZone.fromJson(z as Map<String, dynamic>),
    ];
  }

  Future<StravaSyncResult> _syncActivities(DateTime started) async {
    final through = DateTime.tryParse(
      await readTrainingKey(db, TrainingKeys.syncedThrough) ?? '',
    );
    final after = through == null
        ? started.subtract(Duration(days: firstSyncDays))
        : through.subtract(const Duration(days: syncOverlapDays));

    final listed = <Map<String, dynamic>>[];
    for (var page = 1; page <= maxListPages; page++) {
      final batch = await api.listActivities(
        after: after,
        perPage: listPageSize,
        page: page,
      );
      listed.addAll(batch);
      if (batch.length < listPageSize) break;
    }
    final wanted = [
      for (final a in listed)
        if (kindOfStravaActivity(a) != null && a['id'] is num) a,
    ]..sort((a, b) => _start(b).compareTo(_start(a)));

    final stored = {
      for (final r in await db.select(db.trainingActivities).get()) r.id: r,
    };
    final withSets = {
      for (final s in await db.select(db.liftSets).get()) s.activityId,
    };

    var budget = maxDetailRequests;
    var added = 0;
    var more = false;
    final zones = await _storedZones();

    for (final a in wanted) {
      final id = (a['id'] as num).toInt();
      final kind = kindOfStravaActivity(a)!;
      final existing = stored[id];
      // A lift that came in before Hevy wrote its text has no sets yet.
      final retryLift =
          existing != null &&
          kind == TrainingActivityKind.lift &&
          !withSets.contains(id) &&
          started.difference(_start(a)) < liftRetryWindow;
      if (existing != null && !retryLift) {
        // Already stored: follow edits made on Strava.
        if (!_differs(existing, a, kind)) continue;
        final heavy =
            kind == TrainingActivityKind.run &&
            (_distanceChanged(existing, a) || _secondsChanged(existing, a));
        if (!heavy) {
          await _updateListData(existing, a, kind);
          continue;
        }
      }
      if (budget == 0) {
        more = true;
        break;
      }
      budget--;
      if (kind == TrainingActivityKind.run) {
        await _storeRun(a, id, zones, started);
      } else {
        await _storeLift(a, id, started);
      }
      if (existing == null) added++;
    }

    // Activities Strava no longer lists inside the window that was listed
    // (deleted or changed to another sport there). Only when the whole window
    // was read, and never rows older than the window.
    final listedAll = listed.length < maxListPages * listPageSize;
    if (listedAll) {
      final keep = {for (final a in wanted) (a['id'] as num).toInt()};
      final gone = [
        for (final r in stored.values)
          if (!keep.contains(r.id) &&
              !r.startTime.isBefore(after) &&
              !r.startTime.isAfter(started))
            r.id,
      ];
      if (gone.isNotEmpty) {
        await db.transaction(() async {
          await (db.delete(
            db.liftSets,
          )..where((t) => t.activityId.isIn(gone))).go();
          await (db.delete(
            db.trainingActivities,
          )..where((t) => t.id.isIn(gone))).go();
        });
      }
    }
    return StravaSyncResult(newActivities: added, moreToFetch: more);
  }

  bool _distanceChanged(TrainingActivity e, Map<String, dynamic> a) {
    final meters = (a['distance'] as num?)?.toDouble();
    final km = meters == null ? null : meters / 1000;
    if (km == null || e.distanceKm == null) return km != e.distanceKm;
    return (km - e.distanceKm!).abs() > 1e-6;
  }

  bool _secondsChanged(TrainingActivity e, Map<String, dynamic> a) =>
      ((a['moving_time'] as num?)?.toInt() ?? 0) != e.movingSeconds;

  /// Whether the list data differs from the stored row.
  bool _differs(
    TrainingActivity e,
    Map<String, dynamic> a,
    TrainingActivityKind kind,
  ) =>
      (kind == TrainingActivityKind.run && _distanceChanged(e, a)) ||
      _secondsChanged(e, a) ||
      e.name != ((a['name'] as String?) ?? '') ||
      !e.startTime.isAtSameMomentAs(_start(a)) ||
      e.dayKey != _dayKey(a);

  /// Copies the list fields onto the stored row without any extra request
  /// (heart rate, zones and lift sets stay as they are).
  Future<void> _updateListData(
    TrainingActivity e,
    Map<String, dynamic> a,
    TrainingActivityKind kind,
  ) async {
    final dayKey = _dayKey(a);
    final meters = (a['distance'] as num?)?.toDouble();
    await db.transaction(() async {
      await (db.update(
        db.trainingActivities,
      )..where((t) => t.id.equals(e.id))).write(
        TrainingActivitiesCompanion(
          dayKey: Value(dayKey),
          startTime: Value(_start(a)),
          name: Value((a['name'] as String?) ?? ''),
          movingSeconds: Value((a['moving_time'] as num?)?.toInt() ?? 0),
          distanceKm: Value(
            kind == TrainingActivityKind.run && meters != null
                ? meters / 1000
                : e.distanceKm,
          ),
        ),
      );
      if (dayKey != e.dayKey) {
        await (db.update(db.liftSets)..where((t) => t.activityId.equals(e.id)))
            .write(LiftSetsCompanion(dayKey: Value(dayKey)));
      }
    });
  }

  DateTime _start(Map<String, dynamic> a) =>
      DateTime.tryParse(a['start_date'] as String? ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0);

  String _dayKey(Map<String, dynamic> a) {
    final local = a['start_date_local'] as String?;
    if (local != null && local.length >= 10) return local.substring(0, 10);
    final t = _start(a).toLocal();
    return '${t.year.toString().padLeft(4, '0')}-'
        '${t.month.toString().padLeft(2, '0')}-'
        '${t.day.toString().padLeft(2, '0')}';
  }

  TrainingActivitiesCompanion _row(
    Map<String, dynamic> a,
    int id,
    TrainingActivityKind kind,
    DateTime syncedAt, {
    String? zoneJson,
  }) {
    final meters = (a['distance'] as num?)?.toDouble();
    return TrainingActivitiesCompanion(
      id: Value(id),
      dayKey: Value(_dayKey(a)),
      startTime: Value(_start(a)),
      kind: Value(kind.index),
      name: Value((a['name'] as String?) ?? ''),
      movingSeconds: Value((a['moving_time'] as num?)?.toInt() ?? 0),
      distanceKm: Value(
        kind == TrainingActivityKind.run && meters != null
            ? meters / 1000
            : null,
      ),
      avgHeartRate: Value((a['average_heartrate'] as num?)?.toDouble()),
      maxHeartRate: Value((a['max_heartrate'] as num?)?.toDouble()),
      zoneSecondsJson: Value(zoneJson),
      syncedAt: Value(syncedAt),
    );
  }

  Future<void> _storeRun(
    Map<String, dynamic> a,
    int id,
    List<HrZone> zones,
    DateTime at,
  ) async {
    String? zoneJson;
    if (a['has_heartrate'] == true && zones.isNotEmpty) {
      final stream = await api.getHeartRateStream(id);
      if (stream != null) {
        zoneJson = jsonEncode(
          secondsInZones(
            timeSeconds: stream.time,
            heartRates: stream.heartRate,
            zones: zones,
          ),
        );
      }
    }
    await db
        .into(db.trainingActivities)
        .insertOnConflictUpdate(
          _row(a, id, TrainingActivityKind.run, at, zoneJson: zoneJson),
        );
  }

  Future<void> _storeLift(Map<String, dynamic> a, int id, DateTime at) async {
    final detail = await api.getActivity(id);
    final workout = parseHevyDescription(detail['description'] as String?);
    final dayKey = _dayKey(a);
    await db.transaction(() async {
      await db
          .into(db.trainingActivities)
          .insertOnConflictUpdate(_row(a, id, TrainingActivityKind.lift, at));
      await (db.delete(
        db.liftSets,
      )..where((t) => t.activityId.equals(id))).go();
      if (workout == null) return;
      for (final e in workout.exercises) {
        for (var i = 0; i < e.sets.length; i++) {
          await db
              .into(db.liftSets)
              .insert(
                LiftSetsCompanion.insert(
                  activityId: id,
                  dayKey: dayKey,
                  exerciseName: e.name,
                  setNumber: i + 1,
                  weightKg: e.sets[i].weightKg,
                  reps: e.sets[i].reps,
                ),
              );
        }
      }
    });
  }
}
