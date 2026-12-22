// App entry point: opens the on-device database and starts the app inside a
// ProviderScope.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'core/persistent_storage.dart';
import 'data/db/database.dart';
import 'features/activity/legacy_walk_reminder.dart';
import 'features/training/training_background.dart';

/// Opens the SQLite database and injects it via [databaseProvider].
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = AppDatabase.defaults();
  // Background work is an Android plugin with no web implementation. The
  // walk reminder is gone: cancel the job older installs may still have.
  if (!kIsWeb) {
    // The dispatcher also answers the removed walk reminder's job (no-op).
    await Workmanager().initialize(trainingCallbackDispatcher);
    await cancelLegacyWalkReminder();
    await syncBackgroundJobWithConnection(db);
  }
  // The whole database lives in browser storage on web; ask the browser not
  // to evict it. Not awaited, so it can never delay or break startup.
  if (kIsWeb) unawaited(requestPersistentStorage());
  runApp(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const NutritionApp(),
    ),
  );
}
