import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/strava/strava_api.dart';
import 'package:nutrition_app/features/training/strava/strava_store.dart';
import 'package:nutrition_app/features/training/strava/strava_sync.dart';
import 'package:nutrition_app/features/training/training_kinds.dart';
import 'package:nutrition_app/features/training/training_repository.dart';

import '../../../helpers/test_db.dart';

final _now = DateTime.utc(2026, 12, 28, 12);

const _hevy = '''Logged with hevyapp.com

Squat (Barbell)
Set 1: 100 kg x 5
Set 2: 100 kg x 3
''';

Map<String, dynamic> _run(int id, {String date = '2026-12-27T07:10:00Z'}) => {
  'id': id,
  'name': 'Morning Run',
  'sport_type': 'Run',
  'start_date': date,
  'start_date_local': date,
  'distance': 5200.0,
  'moving_time': 1800,
  'has_heartrate': true,
  'average_heartrate': 142.0,
  'max_heartrate': 170.0,
};

Map<String, dynamic> _lift(int id) => {
  'id': id,
  'name': 'Legs',
  'sport_type': 'WeightTraining',
  'start_date': '2026-12-27T18:00:00Z',
  'start_date_local': '2026-12-27T20:00:00Z',
  'distance': 0.0,
  'moving_time': 3600,
};

/// A fake Strava. Records every request path.
class _Fake {
  _Fake({this.activities = const [], this.description = _hevy});

  List<Map<String, dynamic>> activities;
  String? description;
  final paths = <String>[];
  int status = 200;
  final tokenCalls = <Map<String, String>>[];

  late final client = MockClient((req) async {
    paths.add(req.url.path);
    if (req.url.path == '/oauth/token') {
      tokenCalls.add(Map.of(req.bodyFields));
      return http.Response(
        jsonEncode({
          'access_token': 'a2',
          'refresh_token': 'r2',
          'expires_at': _now.millisecondsSinceEpoch ~/ 1000 + 21600,
        }),
        200,
      );
    }
    if (status != 200) return http.Response('{}', status);
    if (req.headers['Authorization'] == null) return http.Response('no', 401);
    final p = req.url.path;
    if (p == '/api/v3/athlete/zones') {
      return http.Response(
        jsonEncode({
          'heart_rate': {
            'zones': [
              {'min': 0, 'max': 120},
              {'min': 120, 'max': 140},
              {'min': 140, 'max': 160},
              {'min': 160, 'max': 180},
              {'min': 180, 'max': -1},
            ],
          },
        }),
        200,
      );
    }
    if (p == '/api/v3/athlete/activities') {
      final perPage =
          int.tryParse(req.url.queryParameters['per_page'] ?? '') ?? 100;
      final page = int.tryParse(req.url.queryParameters['page'] ?? '') ?? 1;
      final from = (page - 1) * perPage;
      // Like Strava: only activities that started after `after`.
      final afterSec = int.tryParse(req.url.queryParameters['after'] ?? '');
      final visible = [
        for (final a in activities)
          if (afterSec == null ||
              DateTime.parse(a['start_date'] as String)
                          .millisecondsSinceEpoch ~/
                      1000 >
                  afterSec)
            a,
      ];
      final slice = from >= visible.length
          ? <Map<String, dynamic>>[]
          : visible.sublist(from, (from + perPage).clamp(0, visible.length));
      return http.Response(jsonEncode(slice), 200);
    }
    if (p.endsWith('/streams')) {
      return http.Response(
        jsonEncode({
          'time': {
            'data': [0, 10, 20, 30],
          },
          'heartrate': {
            'data': [130, 130, 150, 150],
          },
        }),
        200,
      );
    }
    if (p.startsWith('/api/v3/activities/')) {
      return http.Response(jsonEncode({'description': description}), 200);
    }
    return http.Response('{}', 404);
  });
}

void main() {
  late AppDatabase db;
  late MemoryStravaStore store;

  setUp(() async {
    db = openTestDatabase();
    store = MemoryStravaStore();
    await store.saveClient('123', 'sekret');
    await store.saveTokens(
      StravaTokens(
        accessToken: 'a1',
        refreshToken: 'r1',
        expiresAt: _now.add(const Duration(hours: 1)),
      ),
    );
  });
  tearDown(() => db.close());

  StravaSync syncFor(_Fake f, {int budget = 8}) => StravaSync(
    db: db,
    api: StravaApi(client: f.client, store: store, now: () => _now),
    store: store,
    now: () => _now,
    maxDetailRequests: budget,
  );

  test('stores a run with heart-rate zones and a lift with its sets', () async {
    final f = _Fake(activities: [_run(1), _lift(2)]);
    final r = await syncFor(f).sync();
    expect(r.ok, isTrue);
    expect(r.newActivities, 2);

    final run = await (db.select(
      db.trainingActivities,
    )..where((t) => t.id.equals(1))).getSingle();
    expect(run.kind, TrainingActivityKind.run.index);
    expect(run.distanceKm, closeTo(5.2, 1e-9));
    expect(run.dayKey, '2026-12-27');
    expect(jsonDecode(run.zoneSecondsJson!), [0, 20, 10, 0, 0]);

    final lift = await (db.select(
      db.trainingActivities,
    )..where((t) => t.id.equals(2))).getSingle();
    expect(lift.dayKey, '2026-12-27');
    expect(lift.distanceKm, isNull);
    final sets = await db.select(db.liftSets).get();
    expect(sets.map((s) => (s.exerciseName, s.setNumber, s.weightKg, s.reps)), [
      ('Squat (Barbell)', 1, 100.0, 5),
      ('Squat (Barbell)', 2, 100.0, 3),
    ]);
    // zones once, list once, stream once, detail once
    expect(f.paths.length, 4);
    expect(await readTrainingKey(db, TrainingKeys.lastSyncError), isNull);
    expect(await readTrainingKey(db, TrainingKeys.lastSyncAt), isNotNull);
  });

  test('a second sync does not fetch what is already stored', () async {
    final f = _Fake(activities: [_run(1), _lift(2)]);
    await syncFor(f).sync();
    f.paths.clear();
    final r = await syncFor(f).sync();
    expect(r.newActivities, 0);
    // zones are cached for a day: only the list call
    expect(f.paths, ['/api/v3/athlete/activities']);
  });

  group('edits made on Strava', () {
    Future<TrainingActivity> row(int id) => (db.select(
      db.trainingActivities,
    )..where((t) => t.id.equals(id))).getSingle();

    test('a run whose distance or time changed is stored again', () async {
      final f = _Fake(activities: [_run(1)]);
      await syncFor(f).sync();
      f.activities = [
        {..._run(1), 'distance': 3100.0, 'moving_time': 1200, 'name': 'Edited'},
      ];
      f.paths.clear();
      final r = await syncFor(f).sync();
      expect(r.newActivities, 0);
      final run = await row(1);
      expect(run.distanceKm, closeTo(3.1, 1e-9));
      expect(run.movingSeconds, 1200);
      expect(run.name, 'Edited');
      // list + stream for the changed run
      expect(f.paths, [
        '/api/v3/athlete/activities',
        '/api/v3/activities/1/streams',
      ]);
    });

    test('a renamed run is updated without any extra request', () async {
      final f = _Fake(activities: [_run(1)]);
      await syncFor(f).sync();
      final before = await row(1);
      f.activities = [
        {
          ..._run(1),
          'name': 'Tempo',
          'start_date_local': '2026-12-28T07:10:00Z',
        },
      ];
      f.paths.clear();
      await syncFor(f).sync();
      final run = await row(1);
      expect(run.name, 'Tempo');
      expect(run.dayKey, '2026-12-28');
      expect(run.zoneSecondsJson, before.zoneSecondsJson);
      expect(f.paths, ['/api/v3/athlete/activities']);
    });

    test('a lift keeps its sets when only its name changed', () async {
      final f = _Fake(activities: [_lift(2)]);
      await syncFor(f).sync();
      f.activities = [
        {..._lift(2), 'name': 'Leg day'},
      ];
      f.paths.clear();
      await syncFor(f).sync();
      expect((await row(2)).name, 'Leg day');
      expect(await db.select(db.liftSets).get(), hasLength(2));
      expect(f.paths, ['/api/v3/athlete/activities']);
    });

    test(
      'an activity Strava no longer lists is removed, older rows stay',
      () async {
        final f = _Fake(
          activities: [
            _run(1),
            _lift(2),
            _run(3, date: '2026-12-05T07:10:00Z'),
          ],
        );
        await syncFor(f).sync();
        expect(await db.select(db.trainingActivities).get(), hasLength(3));
        // Run 1 and the lift were deleted on Strava; run 3 is older than the
        // re-listed window (14 days before the last sync) so it is not listed.
        f.activities = [];
        await syncFor(f).sync();
        final ids = (await db.select(db.trainingActivities).get())
            .map((a) => a.id)
            .toSet();
        expect(ids, {3});
        expect(await db.select(db.liftSets).get(), isEmpty);
      },
    );

    test('nothing is removed when the list may be cut short', () async {
      final f = _Fake(activities: [_run(1)]);
      await syncFor(f).sync();
      f.activities = [
        for (var i = 10; i < 10 + 500; i++)
          _run(i, date: '2026-12-20T07:10:00Z'),
      ];
      await syncFor(f, budget: 0).sync();
      expect(
        (await db.select(db.trainingActivities).get()).map((a) => a.id),
        contains(1),
      );
    });
  });

  test('a run that started 10 days before the newest one is still imported '
      'on the next sync, one 20 days before is not', () async {
    final f = _Fake(activities: [_run(1)]); // 2026-12-27
    await syncFor(f).sync();
    // The watch syncs to Strava late: runs from 10 and 20 days before the
    // newest stored one (27 Dec) show up now.
    f.activities = [
      _run(1),
      _run(2, date: '2026-12-17T07:10:00Z'),
      _run(3, date: '2026-12-07T07:10:00Z'),
    ];
    final r = await syncFor(f).sync();
    expect(r.newActivities, 1);
    final ids = (await db.select(db.trainingActivities).get())
        .map((a) => a.id)
        .toSet();
    expect(ids, {1, 2});
  });

  test('skips other sports', () async {
    final f = _Fake(
      activities: [
        {'id': 9, 'sport_type': 'Ride', 'start_date': '2026-12-27T07:00:00Z'},
      ],
    );
    final r = await syncFor(f).sync();
    expect(r.newActivities, 0);
    expect(await db.select(db.trainingActivities).get(), isEmpty);
  });

  test('a non-Hevy lift is kept with no sets', () async {
    final f = _Fake(activities: [_lift(2)], description: 'felt strong');
    await syncFor(f).sync();
    expect(await db.select(db.trainingActivities).get(), hasLength(1));
    expect(await db.select(db.liftSets).get(), isEmpty);
  });

  test(
    'a recent non-Hevy lift is retried, an old one is fetched once',
    () async {
      final f = _Fake(activities: [_lift(2)], description: 'felt strong');
      await syncFor(f).sync();
      f.paths.clear();
      await syncFor(f).sync();
      // within 48 h of now: detail fetched again
      expect(f.paths.where((p) => p == '/api/v3/activities/2'), hasLength(1));

      final old = _Fake(
        activities: [
          {..._lift(3), 'start_date': '2026-12-20T18:00:00Z'},
        ],
        description: 'felt strong',
      );
      await syncFor(old).sync();
      old.paths.clear();
      await syncFor(old).sync();
      expect(old.paths.where((p) => p == '/api/v3/activities/3'), isEmpty);
    },
  );

  test('lists more than one page of activities', () async {
    final f = _Fake(
      activities: [
        for (var i = 1; i <= 130; i++) {..._run(i), 'sport_type': 'Ride'},
        _run(1000),
      ],
    );
    final r = await syncFor(f).sync();
    expect(r.newActivities, 1);
    expect(
      f.paths.where((p) => p == '/api/v3/athlete/activities'),
      hasLength(2),
    );
  });

  test('the request budget caps one sync and the next one continues', () async {
    final f = _Fake(
      activities: [
        _run(1, date: '2026-12-27T07:00:00Z'),
        _run(2, date: '2026-12-26T07:00:00Z'),
        _run(3, date: '2026-12-25T07:00:00Z'),
      ],
    );
    final first = await syncFor(f, budget: 2).sync();
    expect(first.moreToFetch, isTrue);
    expect(first.newActivities, 2);
    expect(await readTrainingKey(db, TrainingKeys.syncedThrough), isNull);
    final second = await syncFor(f, budget: 2).sync();
    expect(second.moreToFetch, isFalse);
    expect(await db.select(db.trainingActivities).get(), hasLength(3));
    expect(await readTrainingKey(db, TrainingKeys.syncedThrough), isNotNull);
  });

  test('a lift whose Hevy text arrived late gets its sets on retry', () async {
    final f = _Fake(activities: [_lift(2)], description: '');
    await syncFor(f).sync();
    expect(await db.select(db.liftSets).get(), isEmpty);
    f.description = _hevy;
    await syncFor(f).sync();
    expect(await db.select(db.liftSets).get(), hasLength(2));
    expect(await db.select(db.trainingActivities).get(), hasLength(1));
  });

  test('an expired token is refreshed and the new one kept', () async {
    await store.saveTokens(
      StravaTokens(
        accessToken: 'old',
        refreshToken: 'r1',
        expiresAt: _now.subtract(const Duration(minutes: 5)),
      ),
    );
    final f = _Fake(activities: []);
    final r = await syncFor(f).sync();
    expect(r.ok, isTrue);
    expect(f.tokenCalls.single['grant_type'], 'refresh_token');
    expect(f.tokenCalls.single['refresh_token'], 'r1');
    expect((await store.tokens())!.refreshToken, 'r2');
  });

  test('a rejected refresh clears the tokens and asks to reconnect', () async {
    await store.saveTokens(
      StravaTokens(
        accessToken: 'old',
        refreshToken: 'r1',
        expiresAt: _now.subtract(const Duration(minutes: 5)),
      ),
    );
    final client = MockClient((_) async => http.Response('{}', 400));
    final r = await StravaSync(
      db: db,
      api: StravaApi(client: client, store: store, now: () => _now),
      store: store,
      now: () => _now,
    ).sync();
    expect(r.error, contains('Connect again'));
    expect(await store.tokens(), isNull);
    expect(await readTrainingKey(db, TrainingKeys.lastSyncError), isNotNull);
  });

  test('a rejected refresh uses tokens another isolate just saved', () async {
    await store.saveTokens(
      StravaTokens(
        accessToken: 'old',
        refreshToken: 'r1',
        expiresAt: _now.subtract(const Duration(minutes: 5)),
      ),
    );
    final client = MockClient((req) async {
      if (req.url.path == '/oauth/token') {
        // Meanwhile the background sync refreshed and saved new tokens.
        await store.saveTokens(
          StravaTokens(
            accessToken: 'bg',
            refreshToken: 'r9',
            expiresAt: _now.add(const Duration(hours: 5)),
          ),
        );
        return http.Response('{}', 400);
      }
      return http.Response('[]', 200);
    });
    final api = StravaApi(client: client, store: store, now: () => _now);
    expect(await api.validAccessToken(), 'bg');
    expect((await store.tokens())!.refreshToken, 'r9');
  });

  test('authorize url carries the state when given', () {
    final api = StravaApi(
      client: MockClient((_) async => http.Response('', 500)),
      store: store,
      now: () => _now,
    );
    expect(api.authorizeUri('1', state: 'abc').queryParameters['state'], 'abc');
  });

  test('rate limit is reported and the cursor does not move', () async {
    final f = _Fake(activities: [_run(1)])..status = 429;
    final r = await syncFor(f).sync();
    expect(r.error, contains('limit'));
    expect(await readTrainingKey(db, TrainingKeys.syncedThrough), isNull);
    expect(await db.select(db.trainingActivities).get(), isEmpty);
  });

  test('not connected does nothing', () async {
    await store.clearTokens();
    final f = _Fake();
    final r = await syncFor(f).sync();
    expect(r.notConnected, isTrue);
    expect(f.paths, isEmpty);
  });

  test('authorize url carries the client id and no secret', () {
    final api = StravaApi(
      client: MockClient((_) async => http.Response('', 500)),
      store: store,
      now: () => _now,
    );
    final u = api.authorizeUri('123');
    expect(u.host, 'www.strava.com');
    expect(u.queryParameters['client_id'], '123');
    expect(u.queryParameters['redirect_uri'], 'healthapp://localhost');
    expect(u.toString(), isNot(contains('sekret')));
  });

  test('exchanging a code stores the tokens', () async {
    await store.clearTokens();
    final f = _Fake();
    final api = StravaApi(client: f.client, store: store, now: () => _now);
    await api.exchangeCode('abc');
    expect(f.tokenCalls.single['grant_type'], 'authorization_code');
    expect(f.tokenCalls.single['code'], 'abc');
    expect((await store.tokens())!.accessToken, 'a2');
  });

  test('credentials never reach the database', () async {
    await syncFor(_Fake(activities: [_run(1)])).sync();
    final kv = await db.select(db.keyValues).get();
    for (final row in kv) {
      expect('${row.key}${row.value}', isNot(contains('sekret')));
      expect('${row.key}${row.value}', isNot(contains('a1')));
    }
  });
}
