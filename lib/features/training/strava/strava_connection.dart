// Connect / disconnect and the app-wide sync entry point for Strava.

import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;

import '../../../app/providers.dart';
import '../../../core/app_features.dart';
import '../../../data/db/database.dart';
import '../training_background.dart';
import '../training_kinds.dart';
import '../training_repository.dart';
import 'strava_api.dart';
import 'strava_store.dart';
import 'strava_sync.dart';

/// Opens [url] in the browser and returns the URL Strava redirected to.
/// Replaced in tests.
typedef StravaAuthLauncher = Future<String> Function(String url);

Future<String> _defaultLauncher(String url) => FlutterWebAuth2.authenticate(
  url: url,
  callbackUrlScheme: stravaCallbackScheme,
);

/// Registers and cancels the hourly background sync. Replaced in tests.
class TrainingScheduler {
  const TrainingScheduler({required this.register, required this.cancel});

  final Future<void> Function() register;
  final Future<void> Function() cancel;
}

final trainingSchedulerProvider = Provider<TrainingScheduler>(
  (ref) => TrainingScheduler(
    register: registerTrainingBackgroundSync,
    // The hourly job also posts the session notification: keep it then.
    cancel: () async {
      final notify = await readTrainingKey(
        ref.read(databaseProvider),
        TrainingKeys.notifyEnabled,
      );
      if (notify != '1') await cancelTrainingBackgroundSync();
    },
  ),
);

final stravaStoreProvider = Provider<StravaStore>((ref) => SecureStravaStore());

final stravaHttpClientProvider = Provider<http.Client>((ref) => http.Client());

final stravaAuthLauncherProvider = Provider<StravaAuthLauncher>(
  (ref) => _defaultLauncher,
);

final stravaApiProvider = Provider<StravaApi>(
  (ref) => StravaApi(
    client: ref.watch(stravaHttpClientProvider),
    store: ref.watch(stravaStoreProvider),
    now: ref.watch(clockProvider),
  ),
);

/// What the Strava settings row shows.
class StravaStatus {
  const StravaStatus({
    this.loaded = false,
    this.configured = false,
    this.connected = false,
    this.syncing = false,
    this.message,
  });

  final bool loaded;

  /// Client ID and secret are saved.
  final bool configured;

  /// Tokens are saved (logged in).
  final bool connected;
  final bool syncing;

  /// Last connect error, shown under the row.
  final String? message;

  StravaStatus copyWith({
    bool? loaded,
    bool? configured,
    bool? connected,
    bool? syncing,
    String? Function()? message,
  }) => StravaStatus(
    loaded: loaded ?? this.loaded,
    configured: configured ?? this.configured,
    connected: connected ?? this.connected,
    syncing: syncing ?? this.syncing,
    message: message != null ? message() : this.message,
  );
}

final stravaControllerProvider =
    NotifierProvider<StravaController, StravaStatus>(StravaController.new);

class StravaController extends Notifier<StravaStatus> {
  @override
  StravaStatus build() {
    unawaited(_load());
    return const StravaStatus();
  }

  AppDatabase get _db => ref.read(databaseProvider);
  StravaStore get _store => ref.read(stravaStoreProvider);

  Future<void> _load() async {
    try {
      final configured =
          (await _store.clientId()) != null &&
          (await _store.clientSecret()) != null;
      final connected = (await _store.tokens()) != null;
      if (!connected &&
          await readTrainingKey(_db, TrainingKeys.stravaConnected) != null) {
        // A restored backup carries the flag but never the tokens.
        await deleteTrainingKey(_db, TrainingKeys.stravaConnected);
        if (!ref.mounted) return;
        unawaited(ref.read(trainingSchedulerProvider).cancel());
      }
      if (!ref.mounted) return;
      state = state.copyWith(
        loaded: true,
        configured: configured,
        connected: connected,
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(loaded: true);
    }
  }

  Future<void> saveClient(String clientId, String clientSecret) async {
    await _store.saveClient(clientId.trim(), clientSecret.trim());
    if (!ref.mounted) return;
    state = state.copyWith(configured: true, message: () => null);
  }

  /// Browser login, then token exchange and a first sync.
  Future<void> connect() async {
    state = state.copyWith(message: () => null);
    try {
      final id = await _store.clientId();
      if (!ref.mounted) return;
      if (id == null) {
        state = state.copyWith(
          message: () => 'Enter your Strava Client ID and secret first.',
        );
        return;
      }
      final api = ref.read(stravaApiProvider);
      final state0 = _newState();
      final result = await ref.read(stravaAuthLauncherProvider)(
        api.authorizeUri(id, state: state0).toString(),
      );
      if (!ref.mounted) return;
      final uri = Uri.parse(result);
      if (uri.queryParameters['state'] != state0) {
        state = state.copyWith(
          message: () => 'Strava login could not be verified. Try again.',
        );
        return;
      }
      final code = uri.queryParameters['code'];
      if (code == null || uri.queryParameters['error'] != null) {
        state = state.copyWith(message: () => 'Strava login was cancelled.');
        return;
      }
      await api.exchangeCode(code);
      if (!ref.mounted) return;
      await writeTrainingKey(_db, TrainingKeys.stravaConnected, '1');
      if (!ref.mounted) return;
      state = state.copyWith(connected: true);
      unawaited(ref.read(trainingSchedulerProvider).register());
      unawaited(syncNow());
    } on StravaException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(message: () => e.message);
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(message: () => 'Strava login was cancelled.');
    }
  }

  static String _newState() {
    final r = Random.secure();
    return List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  /// Forgets the tokens. The Client ID and secret stay so Connect works again.
  Future<void> disconnect() async {
    await _store.clearTokens();
    if (!ref.mounted) return;
    await deleteTrainingKey(_db, TrainingKeys.stravaConnected);
    if (!ref.mounted) return;
    unawaited(ref.read(trainingSchedulerProvider).cancel());
    state = state.copyWith(connected: false);
  }

  /// Forgets the Client ID, secret and tokens.
  Future<void> removeClient() async {
    await _store.clearAll();
    if (!ref.mounted) return;
    await deleteTrainingKey(_db, TrainingKeys.stravaConnected);
    if (!ref.mounted) return;
    unawaited(ref.read(trainingSchedulerProvider).cancel());
    state = state.copyWith(configured: false, connected: false);
  }

  /// Runs a sync now. Never throws; problems land in the last-sync-error key.
  Future<void> syncNow() async {
    if (state.syncing) return;
    if (!ref.read(featureEnabledProvider(AppFeature.training))) return;
    if (!state.loaded) await _load();
    if (!ref.mounted || !state.connected) return;
    state = state.copyWith(syncing: true);
    try {
      final result = await StravaSync(
        db: _db,
        api: ref.read(stravaApiProvider),
        store: _store,
        now: ref.read(clockProvider),
      ).sync();
      if (!ref.mounted) return;
      if (result.error != null && !(await _hasTokens())) {
        if (!ref.mounted) return;
        state = state.copyWith(connected: false);
      }
    } catch (_) {
      // Database or plugin trouble: leave the last good state in place.
    } finally {
      if (ref.mounted) state = state.copyWith(syncing: false);
    }
  }

  Future<bool> _hasTokens() async {
    try {
      return (await _store.tokens()) != null;
    } catch (_) {
      return true;
    }
  }
}

/// ISO time of the last finished sync, live.
final stravaLastSyncAtProvider = StreamProvider<DateTime?>(
  (ref) => watchTrainingKey(
    ref.watch(databaseProvider),
    TrainingKeys.lastSyncAt,
  ).map((v) => v == null ? null : DateTime.tryParse(v)?.toLocal()),
);

/// Message of the last failed sync, live; null after a good one.
final stravaLastErrorProvider = StreamProvider<String?>(
  (ref) =>
      watchTrainingKey(ref.watch(databaseProvider), TrainingKeys.lastSyncError),
);
