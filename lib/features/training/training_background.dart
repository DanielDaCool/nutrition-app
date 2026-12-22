// Hourly background sync. WorkManager starts a fresh Dart isolate and calls
// [trainingCallbackDispatcher]; there is no ProviderScope here, so it builds
// what the sync needs by hand.

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:workmanager/workmanager.dart';

import '../../data/db/database.dart';
import 'strava/strava_api.dart';
import 'strava/strava_store.dart';
import 'strava/strava_sync.dart';
import 'training_kinds.dart';
import 'training_notifications.dart';
import 'training_repository.dart';

/// Unique name and task name of the periodic Strava sync.
const trainingSyncUniqueName = 'training-strava-sync';
const trainingSyncTaskName = 'training-strava-sync-task';

@pragma('vm:entry-point')
void trainingCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    // The removed walk reminder's job may still fire once before it is
    // cancelled at startup: succeed without doing anything.
    if (task != trainingSyncTaskName && task != trainingSyncUniqueName) {
      return true;
    }
    WidgetsFlutterBinding.ensureInitialized();
    final db = AppDatabase.defaults();
    // Posts today's session notification when it is due (hourly granularity).
    await runNotifyCheck(db, DateTime.now(), LocalSessionNotifier());
    final client = http.Client();
    try {
      final store = SecureStravaStore();
      await StravaSync(
        db: db,
        api: StravaApi(client: client, store: store, now: DateTime.now),
        store: store,
        now: DateTime.now,
      ).sync();
      // A failed sync is retried by the next hourly run; don't make
      // WorkManager back off on top of that.
      return true;
    } catch (_) {
      return true;
    } finally {
      client.close();
      await db.close();
    }
  });
}

/// Registers the hourly sync (replaces an older registration).
Future<void> registerTrainingBackgroundSync() async {
  try {
    await Workmanager().registerPeriodicTask(
      trainingSyncUniqueName,
      trainingSyncTaskName,
      frequency: const Duration(hours: 1),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  } catch (_) {
    // Plugin not available (tests, web): the on-open sync still works.
  }
}

/// Stops the hourly sync, e.g. after Disconnect or switching Training off.
Future<void> cancelTrainingBackgroundSync() async {
  try {
    await Workmanager().cancelByUniqueName(trainingSyncUniqueName);
  } catch (_) {}
}

/// Called at app start: keeps the hourly job registered while Strava is
/// connected or the session notification is on (and gone otherwise).
Future<void> syncBackgroundJobWithConnection(
  AppDatabase db, {
  StravaStore? store,
}) async {
  var connected =
      await readTrainingKey(db, TrainingKeys.stravaConnected) == '1';
  if (connected) {
    // A restored backup has the flag but no tokens: drop the flag.
    bool hasTokens;
    try {
      hasTokens = (await (store ?? SecureStravaStore()).tokens()) != null;
    } catch (_) {
      hasTokens = true;
    }
    if (!hasTokens) {
      await deleteTrainingKey(db, TrainingKeys.stravaConnected);
      connected = false;
    }
  }
  final notify = await readTrainingKey(db, TrainingKeys.notifyEnabled);
  if (connected || notify == '1') {
    await registerTrainingBackgroundSync();
  } else {
    await cancelTrainingBackgroundSync();
  }
}
