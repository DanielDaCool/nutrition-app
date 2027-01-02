// The daily "today's session" notification. There is no scheduled alarm (that
// needs the `timezone` package): the hourly background task and every app
// open call [runNotifyCheck], which posts it once the notify time has passed.

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../core/app_features.dart';
import '../../core/day_key.dart';
import '../../core/feature_choices_repository.dart';
import '../../data/db/database.dart';
import '../../domain/models.dart';
import 'notify_logic.dart';
import 'plan_logic.dart';
import 'plan_loader.dart';
import 'plan_providers.dart' show dayDoneFor;
import 'plan_repository.dart';
import 'training_background.dart';
import 'training_kinds.dart';
import 'training_repository.dart';

/// Posts a notification. A fake in tests.
abstract class SessionNotifier {
  Future<void> show(String title, String body);

  /// Asks for the notification permission (Android 13+). True when allowed.
  Future<bool> requestPermission();
}

const _channelId = 'training_sessions';
const _notificationId = 7101;

/// The real thing, via flutter_local_notifications.
class LocalSessionNotifier implements SessionNotifier {
  final _plugin = FlutterLocalNotificationsPlugin();
  var _ready = false;

  Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    _ready = true;
  }

  @override
  Future<void> show(String title, String body) async {
    await _init();
    await _plugin.show(
      id: _notificationId,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Training sessions',
          channelDescription: 'Today\'s planned session',
          importance: Importance.defaultImportance,
        ),
      ),
    );
  }

  @override
  Future<bool> requestPermission() async {
    await _init();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.requestNotificationsPermission() ?? false;
  }
}

Future<bool> _trainingEnabled(AppDatabase db) async {
  final row = await (db.select(
    db.keyValues,
  )..where((t) => t.key.equals(disabledFeaturesKey))).getSingleOrNull();
  final off = (row?.value ?? '').split(',');
  return !off.contains(AppFeature.training.storageKey);
}

/// Posts today's session notification if it is due. Does nothing while the
/// feature or the setting is off, on a rest day, or after it was posted today.
/// Returns true when it posted. Never throws.
Future<bool> runNotifyCheck(
  AppDatabase db,
  DateTime now,
  SessionNotifier notifier,
) async {
  try {
    if (!await _trainingEnabled(db)) return false;
    if (await readTrainingKey(db, TrainingKeys.notifyEnabled) != '1') {
      return false;
    }
    final today = dayKeyOf(now);
    final sessions = [
      for (final s in await loadPlannedSessions(
        db,
        fromDayKey: today,
        weeks: 1,
      ))
        if (s.dayKey == today) s,
    ];
    // Nothing left to remind about once everything planned today is done.
    final acts = await (db.select(
      db.trainingActivities,
    )..where((t) => t.dayKey.equals(today))).get();
    final works = [
      for (final w in await (db.select(
        db.workouts,
      )..where((t) => t.dayKey.equals(today))).get())
        WorkoutSummary(
          id: w.id,
          title: w.title,
          start: w.startTime,
          end: w.endTime,
          distanceKm: w.distanceKm,
          activityType: w.activityType,
        ),
    ];
    final done = dayDoneFor(
      today,
      acts,
      works,
      plannedRunKm: plannedRunKmOf(sessions),
    );
    final manual = await readSessionOverrides(db);
    if (sessions.isNotEmpty &&
        sessions.every((s) => manual[s.id] ?? sessionDone(s, done))) {
      return false;
    }
    final settings = await readTrainingSettings(db);
    final due = shouldNotifyNow(
      now: now,
      notifyTime: settings.notifyTime,
      lastNotifiedDayKey: await readTrainingKey(db, TrainingKeys.lastNotified),
      todaysSessions: sessions,
    );
    if (!due) return false;
    await notifier.show('Today\'s training', notificationBody(sessions));
    await writeTrainingKey(db, TrainingKeys.lastNotified, today);
    return true;
  } catch (_) {
    return false;
  }
}

/// Switches the notification on or off. Turning it on asks for the
/// permission first; returns false (and stays off) when it is refused.
Future<bool> setNotifyEnabled(
  AppDatabase db,
  bool on, {
  required Future<bool> Function() requestPermission,
}) async {
  if (on && !await requestPermission()) return false;
  if (on) {
    await writeTrainingKey(db, TrainingKeys.notifyEnabled, '1');
  } else {
    await deleteTrainingKey(db, TrainingKeys.notifyEnabled);
  }
  await syncBackgroundJobWithConnection(db);
  return true;
}
