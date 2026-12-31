import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/core/feature_choices_repository.dart';
import 'package:nutrition_app/features/training/calendar_logic.dart';
import 'package:nutrition_app/features/training/calendar_sync.dart';
import 'package:nutrition_app/features/training/notify_logic.dart';
import 'package:nutrition_app/features/training/plan_logic.dart';
import 'package:nutrition_app/features/training/plan_loader.dart';
import 'package:nutrition_app/features/training/plan_repository.dart';
import 'package:nutrition_app/features/training/training_kinds.dart';
import 'package:nutrition_app/features/training/training_notifications.dart';
import 'package:nutrition_app/features/training/training_repository.dart';

import '../../helpers/test_db.dart';

PlannedSession session(String day, WeekItem item) => PlannedSession(
  dayKey: day,
  plannedDayKey: day,
  item: item,
  run: item.isRun
      ? const RunPlan(type: RunType.easy, distanceKm: 8, description: 'Easy')
      : null,
);

class FakeNotifier implements SessionNotifier {
  final shown = <String>[];
  var allow = true;
  @override
  Future<void> show(String title, String body) async => shown.add(body);
  @override
  Future<bool> requestPermission() async => allow;
}

class FakeCalendar implements CalendarGateway {
  final events = <String, CalendarEventSpec>{};
  var nextId = 1;
  var allow = true;
  var requestCalls = 0;
  var failDeletes = false;
  var deleteCalls = 0;
  @override
  Future<bool> requestPermission() async {
    requestCalls++;
    return allow;
  }

  @override
  Future<bool> hasPermission() async => allow;
  @override
  Future<List<DeviceCalendarInfo>> writableCalendars() async => const [
    DeviceCalendarInfo(id: 'c1', name: 'Personal', account: 'me'),
  ];
  @override
  Future<String?> createEvent(String calendarId, CalendarEventSpec e) async {
    final id = 'e${nextId++}';
    events[id] = e;
    return id;
  }

  @override
  Future<bool> deleteEvent(String calendarId, String eventId) async {
    deleteCalls++;
    if (failDeletes) return false;
    events.remove(eventId);
    return true;
  }
}

/// Creates one event, then fails.
class _FlakyCalendar extends FakeCalendar {
  @override
  Future<String?> createEvent(String calendarId, CalendarEventSpec e) async {
    if (events.isNotEmpty) throw StateError('aborted');
    return super.createEvent(calendarId, e);
  }
}

/// Runs have no time, so calendar events come from timed lifts.
Future<void> _timedWeek(AppDatabase db) => writeRegularWeek(
  db,
  today: '2000-01-01',
  week: const RegularWeek({
    3: [WeekItem.longRun(), WeekItem.lift('Legs', time: '18:30')],
    5: [WeekItem.lift('Chest', time: '17:30')],
  }),
  lifts: ['Legs', 'Chest'],
);

void main() {
  group('shouldNotifyNow', () {
    final runs = [
      session('2027-01-06', const WeekItem.lift('Legs', time: '18:30')),
    ];
    bool call(
      DateTime now, {
      String? last,
      List<PlannedSession>? s,
      String at = '07:00',
    }) => shouldNotifyNow(
      now: now,
      notifyTime: at,
      lastNotifiedDayKey: last,
      todaysSessions: s ?? runs,
    );

    test('not before the time', () {
      expect(call(DateTime(2027, 1, 6, 6, 59)), isFalse);
    });
    test('at and after the time', () {
      expect(call(DateTime(2027, 1, 6, 7)), isTrue);
      expect(call(DateTime(2027, 1, 6, 9, 30)), isTrue);
    });
    test('not long after the time', () {
      expect(call(DateTime(2027, 1, 6, 13)), isFalse);
    });
    test('once a day', () {
      expect(call(DateTime(2027, 1, 6, 8), last: '2027-01-06'), isFalse);
      expect(call(DateTime(2027, 1, 6, 8), last: '2027-01-05'), isTrue);
    });
    test('not on a rest day', () {
      expect(call(DateTime(2027, 1, 6, 8), s: const []), isFalse);
    });
    test('custom time', () {
      expect(call(DateTime(2027, 1, 6, 7, 30), at: '07:45'), isFalse);
      expect(call(DateTime(2027, 1, 6, 7, 45), at: '07:45'), isTrue);
    });
    test('body lists the sessions, times only where there is one', () {
      expect(notificationBody(runs), 'Legs at 18:30');
      expect(
        notificationBody([session('2027-01-06', const WeekItem.longRun())]),
        'Long run 8 km zone 2',
      );
    });
    test('a run has no calendar event', () {
      expect(
        buildEventSpecs([
          session('2027-01-06', const WeekItem.longRun()),
        ], DateTime(2027, 1, 6, 9)),
        isEmpty,
      );
    });
  });

  group('calendar logic', () {
    final now = DateTime(2027, 1, 6, 9);
    test('builds one hour events, skips lifts without a time', () {
      final specs = buildEventSpecs([
        session('2027-01-06', const WeekItem.lift('Legs', time: '18:30')),
        session('2027-01-06', const WeekItem.lift('Legs')),
        session('2027-01-07', const WeekItem.lift('Chest', time: '07:00')),
      ], now);
      expect(specs.length, 2);
      expect(specs[0].start, DateTime(2027, 1, 6, 18, 30));
      expect(specs[0].end, DateTime(2027, 1, 6, 19, 30));
      expect(specs[1].title, 'Chest');
    });
    test('leaves out the past and beyond 8 weeks', () {
      final specs = buildEventSpecs([
        session('2027-01-05', const WeekItem.lift('Legs', time: '18:30')),
        session('2027-03-02', const WeekItem.lift('Legs', time: '18:30')),
        session('2027-03-03', const WeekItem.lift('Legs', time: '18:30')),
      ], now);
      expect(specs.map((s) => s.start.day), [2]);
    });
    test('diff keeps, deletes and creates', () {
      CalendarEventSpec spec(String k, int h) => CalendarEventSpec(
        key: k,
        title: k,
        start: DateTime(2027, 1, 6, h),
        end: DateTime(2027, 1, 6, h + 1),
      );
      final a = spec('a', 8);
      final b = spec('b', 9);
      final bMoved = spec('b', 10);
      final diff = diffEvents(
        [
          WrittenEvent(eventId: '1', signature: a.signature),
          WrittenEvent(eventId: '2', signature: b.signature),
          WrittenEvent(eventId: '3', signature: a.signature),
        ],
        [a, bMoved],
        '2027-01-06',
      );
      expect(diff.keep.map((e) => e.eventId), ['1']);
      expect(diff.delete.map((e) => e.eventId), ['2', '3']);
      expect(diff.create.map((e) => e.start.hour), [10]);
    });
    test(
      'past events are forgotten, not deleted; old entries use signature',
      () {
        CalendarEventSpec spec(String k, int day) => CalendarEventSpec(
          key: k,
          title: k,
          start: DateTime(2027, 1, day, 8),
          end: DateTime(2027, 1, day, 9),
        );
        final past = spec('p', 4);
        final today = spec('t', 6);
        final future = spec('f', 8);
        final futureMoved = spec('f', 9);
        final diff = diffEvents(
          [
            WrittenEvent(
              eventId: '1',
              signature: past.signature,
              day: past.dayKey,
            ),
            // saved before days were recorded: day comes from the signature
            WrittenEvent(eventId: '2', signature: spec('q', 3).signature),
            WrittenEvent(
              eventId: '3',
              signature: today.signature,
              day: today.dayKey,
            ),
            WrittenEvent(
              eventId: '4',
              signature: future.signature,
              day: future.dayKey,
            ),
          ],
          [today, futureMoved],
          '2027-01-06',
        );
        expect(diff.keep.map((e) => e.eventId), ['3']);
        expect(diff.delete.map((e) => e.eventId), ['4']);
        expect(diff.create.map((e) => e.key), ['f']);
      },
    );
    test('written events round trip, garbage parses to empty', () {
      const w = WrittenEvents(
        calendarId: 'c',
        events: [WrittenEvent(eventId: '1', signature: 's')],
      );
      final back = WrittenEvents.parse(w.toJsonString());
      expect(back.calendarId, 'c');
      expect(back.events.single.eventId, '1');
      expect(back.events.single.day, isNull);
      final withDay = WrittenEvents.parse(
        const WrittenEvents(
          events: [
            WrittenEvent(eventId: '2', signature: 's', day: '2027-01-06'),
          ],
        ).toJsonString(),
      );
      expect(withDay.events.single.day, '2027-01-06');
      expect(WrittenEvents.parse('nope').events, isEmpty);
    });
  });

  group('with a database', () {
    late AppDatabase db;
    setUp(() => db = openTestDatabase());
    tearDown(() => db.close());
    final wed = DateTime(2027, 1, 6, 9); // long run day

    test('notification posts once, only when switched on', () async {
      final n = FakeNotifier();
      expect(await runNotifyCheck(db, wed, n), isFalse); // off by default
      await writeTrainingKey(db, TrainingKeys.notifyEnabled, '1');
      expect(await runNotifyCheck(db, wed, n), isTrue);
      expect(n.shown.single, contains('Long run'));
      expect(
        await readTrainingKey(db, TrainingKeys.lastNotified),
        '2027-01-06',
      );
      expect(await runNotifyCheck(db, wed, n), isFalse);
      expect(n.shown.length, 1);
    });

    test('no notification on a skipped day or with the feature off', () async {
      final n = FakeNotifier();
      await writeTrainingKey(db, TrainingKeys.notifyEnabled, '1');
      await skipDay(db, '2027-01-06', wed);
      expect(await runNotifyCheck(db, wed, n), isFalse);
      await clearOverride(db, '2027-01-06');
      await db
          .into(db.keyValues)
          .insert(
            KeyValuesCompanion.insert(
              key: disabledFeaturesKey,
              value: 'training',
            ),
          );
      expect(await runNotifyCheck(db, wed, n), isFalse);
      expect(n.shown, isEmpty);
    });

    test('no notification once today\'s session is already done', () async {
      final n = FakeNotifier();
      await writeTrainingKey(db, TrainingKeys.notifyEnabled, '1');
      await db
          .into(db.trainingActivities)
          .insert(
            TrainingActivitiesCompanion.insert(
              id: const Value(1),
              dayKey: '2027-01-06',
              startTime: DateTime(2027, 1, 6, 7),
              kind: 0,
              name: 'Morning run',
              movingSeconds: 3000,
              syncedAt: wed,
            ),
          );
      expect(await runNotifyCheck(db, wed, n), isFalse);
      expect(n.shown, isEmpty);
    });

    test('a session checked by hand silences the notification', () async {
      final n = FakeNotifier();
      await writeTrainingKey(db, TrainingKeys.notifyEnabled, '1');
      final sessions = await loadPlannedSessions(
        db,
        fromDayKey: '2027-01-06',
        weeks: 1,
      );
      final today = sessions.where((s) => s.dayKey == '2027-01-06').toList();
      await writeTrainingKey(db, '$sessionDonePrefix${today.single.id}', '1');
      expect(await runNotifyCheck(db, wed, n), isFalse);
      expect(n.shown, isEmpty);
    });

    test('a hand-unchecked session still gets the notification', () async {
      final n = FakeNotifier();
      await writeTrainingKey(db, TrainingKeys.notifyEnabled, '1');
      await db
          .into(db.trainingActivities)
          .insert(
            TrainingActivitiesCompanion.insert(
              id: const Value(1),
              dayKey: '2027-01-06',
              startTime: DateTime(2027, 1, 6, 7),
              kind: 0,
              name: 'Morning run',
              movingSeconds: 3000,
              syncedAt: wed,
            ),
          );
      final sessions = await loadPlannedSessions(
        db,
        fromDayKey: '2027-01-06',
        weeks: 1,
      );
      final id = sessions.firstWhere((s) => s.dayKey == '2027-01-06').id;
      await writeTrainingKey(db, '$sessionDonePrefix$id', '0');
      expect(await runNotifyCheck(db, wed, n), isTrue);
    });

    test('permission refused leaves it off', () async {
      final ok = await setNotifyEnabled(
        db,
        true,
        requestPermission: () async => false,
      );
      expect(ok, isFalse);
      expect(await readTrainingKey(db, TrainingKeys.notifyEnabled), isNull);
    });

    test('calendar writes events, rewrites after a change, clears', () async {
      final cal = FakeCalendar();
      await _timedWeek(db);
      await syncCalendar(db, cal, wed); // no calendar chosen
      expect(cal.events, isEmpty);

      await chooseCalendar(db, cal, 'c1', wed);
      expect(cal.events, isNotEmpty);
      final before = cal.events.length;
      // Only the timed lifts get events.
      expect(
        cal.events.values.every((e) => e.end.difference(e.start).inHours == 1),
        isTrue,
      );

      await skipDay(db, '2027-01-06', wed);
      await syncCalendar(db, cal, wed);
      expect(cal.events.length, before - 1);
      expect(
        cal.events.values.any((e) => e.start == DateTime(2027, 1, 6, 18, 30)),
        isFalse,
      );

      await chooseCalendar(db, cal, null, wed);
      expect(cal.events, isEmpty);
      expect(await readTrainingKey(db, TrainingKeys.calendarId), isNull);
    });

    test('a sync a day later keeps past events in the calendar', () async {
      final cal = FakeCalendar();
      await _timedWeek(db);
      await chooseCalendar(db, cal, 'c1', wed);
      final wedEvent = cal.events.entries.firstWhere(
        (e) => e.value.start == DateTime(2027, 1, 6, 18, 30),
      );
      await syncCalendar(db, cal, DateTime(2027, 1, 7, 9));
      expect(cal.events.containsKey(wedEvent.key), isTrue);
      final tracked = WrittenEvents.parse(
        await readTrainingKey(db, TrainingKeys.calendarEvents),
      );
      expect(tracked.events.any((e) => e.eventId == wedEvent.key), isFalse);
    });

    test('sync on open never asks for permission', () async {
      final cal = FakeCalendar();
      await _timedWeek(db);
      await writeTrainingKey(db, TrainingKeys.calendarId, 'c1');
      cal.allow = false;
      await syncCalendar(db, cal, wed, force: false);
      expect(cal.requestCalls, 0);
      expect(cal.events, isEmpty);
    });

    test('events are tracked as they are created', () async {
      final cal = _FlakyCalendar();
      await _timedWeek(db);
      await writeTrainingKey(db, TrainingKeys.calendarId, 'c1');
      await syncCalendar(db, cal, wed);
      final tracked = WrittenEvents.parse(
        await readTrainingKey(db, TrainingKeys.calendarEvents),
      );
      expect(tracked.events.map((e) => e.eventId), cal.events.keys);
      expect(tracked.events, isNotEmpty);
    });

    test('a failed delete stays tracked and is retried', () async {
      final cal = FakeCalendar();
      await _timedWeek(db);
      await chooseCalendar(db, cal, 'c1', wed);
      final wedId = cal.events.entries
          .firstWhere((e) => e.value.start == DateTime(2027, 1, 6, 18, 30))
          .key;

      cal.failDeletes = true;
      await skipDay(db, '2027-01-06', wed);
      await syncCalendar(db, cal, wed);
      expect(cal.events.containsKey(wedId), isTrue);
      var tracked = WrittenEvents.parse(
        await readTrainingKey(db, TrainingKeys.calendarEvents),
      );
      expect(tracked.events.any((e) => e.eventId == wedId), isTrue);

      cal.failDeletes = false;
      await syncCalendar(db, cal, wed);
      expect(cal.events.containsKey(wedId), isFalse);
      tracked = WrittenEvents.parse(
        await readTrainingKey(db, TrainingKeys.calendarEvents),
      );
      expect(tracked.events.any((e) => e.eventId == wedId), isFalse);
    });

    test('a failed delete from an old calendar is retried there', () async {
      final cal = FakeCalendar();
      await _timedWeek(db);
      await chooseCalendar(db, cal, 'c1', wed);
      final oldIds = cal.events.keys.toSet();
      expect(oldIds, isNotEmpty);

      cal.failDeletes = true;
      await chooseCalendar(db, cal, 'c2', wed);
      // Old events survive and stay tracked against c1.
      expect(cal.events.keys.toSet().containsAll(oldIds), isTrue);
      var tracked = WrittenEvents.parse(
        await readTrainingKey(db, TrainingKeys.calendarEvents),
      );
      expect(tracked.calendarId, 'c2');
      final old = tracked.events.where((e) => oldIds.contains(e.eventId));
      expect(old.length, oldIds.length);
      expect(old.every((e) => e.calendarId == 'c1'), isTrue);

      cal.failDeletes = false;
      await syncCalendar(db, cal, wed);
      expect(cal.events.keys.toSet().intersection(oldIds), isEmpty);
      expect(cal.events, isNotEmpty); // written to the new calendar
      tracked = WrittenEvents.parse(
        await readTrainingKey(db, TrainingKeys.calendarEvents),
      );
      expect(tracked.events.map((e) => e.eventId), cal.events.keys);
      expect(tracked.events.every((e) => e.calendarId == null), isTrue);
    });

    test('clearing the calendar keeps failed deletes for a retry', () async {
      final cal = FakeCalendar();
      await _timedWeek(db);
      await chooseCalendar(db, cal, 'c1', wed);
      final ids = cal.events.keys.toSet();

      cal.failDeletes = true;
      await chooseCalendar(db, cal, null, wed);
      expect(cal.events.keys.toSet(), ids);
      expect(await readTrainingKey(db, TrainingKeys.calendarId), isNull);
      final tracked = WrittenEvents.parse(
        await readTrainingKey(db, TrainingKeys.calendarEvents),
      );
      expect(tracked.events.map((e) => e.eventId).toSet(), ids);

      cal.failDeletes = false;
      await syncCalendar(db, cal, wed);
      expect(cal.events, isEmpty);
      expect(await readTrainingKey(db, TrainingKeys.calendarEvents), isNull);
    });

    test('once-a-day sync is skipped on the same day', () async {
      final cal = FakeCalendar();
      await _timedWeek(db);
      await chooseCalendar(db, cal, 'c1', wed);
      final n = cal.nextId;
      await syncCalendar(db, cal, wed, force: false);
      expect(cal.nextId, n);
    });
  });
}
