import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/core/app_features.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/settings/settings_screen.dart';
import 'package:nutrition_app/features/training/strava/strava_connection.dart';
import 'package:nutrition_app/features/training/strava/strava_store.dart';
import 'package:nutrition_app/features/training/training_kinds.dart';
import 'package:nutrition_app/features/training/training_repository.dart';
import 'package:nutrition_app/features/training/widgets/training_settings_section.dart';

import '../../helpers/test_db.dart';

final _now = DateTime(2026, 12, 28, 12);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}

void tallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Widget app(
  AppDatabase db,
  StravaStore store, {
  bool trainingOn = true,
  Widget home = const Scaffold(
    body: SingleChildScrollView(child: TrainingSettingsSection()),
  ),
  StravaAuthLauncher? launcher,
  http.Client? client,
}) => ProviderScope(
  overrides: [
    databaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(() => _now),
    stravaStoreProvider.overrideWithValue(store),
    trainingSchedulerProvider.overrideWithValue(
      TrainingScheduler(register: () async {}, cancel: () async {}),
    ),
    featureEnabledProvider.overrideWith(
      (ref, f) => f != AppFeature.training || trainingOn,
    ),
    if (launcher != null)
      stravaAuthLauncherProvider.overrideWithValue(launcher),
    if (client != null) stravaHttpClientProvider.overrideWithValue(client),
  ],
  child: MaterialApp(home: home),
);

void main() {
  testWidgets('off: the Training section is gone and Settings still renders', (
    tester,
  ) async {
    tallScreen(tester);
    final db = openTestDatabase();
    addTearDown(db.close);
    await tester.pumpWidget(
      app(
        db,
        MemoryStravaStore(),
        trainingOn: false,
        home: const SettingsScreen(),
      ),
    );
    await settle(tester);
    expect(find.byKey(const Key('trainingSettingsSection')), findsNothing);
    expect(find.byKey(const Key('stravaTile')), findsNothing);
    expect(find.byKey(const Key('chooseFeaturesTile')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on: Settings shows the Training section', (tester) async {
    tallScreen(tester);
    final db = openTestDatabase();
    addTearDown(db.close);
    await tester.pumpWidget(
      app(db, MemoryStravaStore(), home: const SettingsScreen()),
    );
    await settle(tester);
    expect(find.byKey(const Key('stravaTile')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('not set up, then set up, connect, sync and disconnect', (
    tester,
  ) async {
    tallScreen(tester);
    final db = openTestDatabase();
    addTearDown(db.close);
    final store = MemoryStravaStore();
    final calls = <String>[];
    final client = MockClient((req) async {
      calls.add(req.url.path);
      if (req.url.path == '/oauth/token') {
        return http.Response(
          jsonEncode({
            'access_token': 'a',
            'refresh_token': 'r',
            'expires_at': _now.millisecondsSinceEpoch ~/ 1000 + 21600,
          }),
          200,
        );
      }
      if (req.url.path == '/api/v3/athlete/activities') {
        return http.Response('[]', 200);
      }
      return http.Response('{}', 200);
    });
    await tester.pumpWidget(
      app(
        db,
        store,
        client: client,
        launcher: (url) async =>
            'healthapp://localhost?state=${Uri.parse(url).queryParameters['state']}&code=thecode',
      ),
    );
    await settle(tester);
    expect(find.text('Not set up'), findsOneWidget);
    expect(find.byKey(const Key('stravaConnect')), findsNothing);

    await tester.tap(find.byKey(const Key('stravaSetUp')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('stravaClientId')), '123');
    await tester.enterText(find.byKey(const Key('stravaClientSecret')), 'sek');
    await tester.pump();
    await tester.tap(find.byKey(const Key('stravaSaveClient')));
    await settle(tester);
    expect(find.text('Not connected'), findsOneWidget);
    expect(await store.clientSecret(), 'sek');

    await tester.tap(find.byKey(const Key('stravaConnect')));
    await settle(tester);
    expect(await store.tokens(), isNotNull);
    expect(await readTrainingKey(db, TrainingKeys.stravaConnected), '1');
    expect(find.byKey(const Key('stravaSyncNow')), findsOneWidget);
    expect(find.textContaining('Last sync'), findsOneWidget);

    await tester.tap(find.byKey(const Key('stravaDisconnect')));
    await settle(tester);
    expect(await store.tokens(), isNull);
    expect(find.text('Not connected'), findsOneWidget);
    expect(await store.clientId(), '123');

    // secret never lands in the database
    for (final kv in await db.select(db.keyValues).get()) {
      expect(kv.value, isNot(contains('sek')));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a callback with the wrong state is rejected', (tester) async {
    tallScreen(tester);
    final db = openTestDatabase();
    addTearDown(db.close);
    final store = MemoryStravaStore();
    await store.saveClient('1', 's');
    String? sentState;
    await tester.pumpWidget(
      app(
        db,
        store,
        launcher: (url) async {
          sentState = Uri.parse(url).queryParameters['state'];
          return 'healthapp://localhost?state=forged&code=thecode';
        },
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('stravaConnect')));
    await settle(tester);
    expect(sentState, isNotEmpty);
    expect(await store.tokens(), isNull);
    expect(await readTrainingKey(db, TrainingKeys.stravaConnected), isNull);
    expect(find.textContaining('could not be verified'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a restored connected flag without tokens is dropped', (
    tester,
  ) async {
    tallScreen(tester);
    final db = openTestDatabase();
    addTearDown(db.close);
    await writeTrainingKey(db, TrainingKeys.stravaConnected, '1');
    var cancelled = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => _now),
          stravaStoreProvider.overrideWithValue(MemoryStravaStore()),
          trainingSchedulerProvider.overrideWithValue(
            TrainingScheduler(
              register: () async {},
              cancel: () async => cancelled++,
            ),
          ),
          featureEnabledProvider.overrideWith((ref, f) => true),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: TrainingSettingsSection()),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(await readTrainingKey(db, TrainingKeys.stravaConnected), isNull);
    expect(cancelled, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a cancelled login shows a message', (tester) async {
    tallScreen(tester);
    final db = openTestDatabase();
    addTearDown(db.close);
    final store = MemoryStravaStore();
    await store.saveClient('1', 's');
    await tester.pumpWidget(
      app(db, store, launcher: (url) async => throw Exception('cancelled')),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('stravaConnect')));
    await settle(tester);
    expect(find.textContaining('cancelled'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
