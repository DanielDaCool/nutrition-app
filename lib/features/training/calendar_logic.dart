// Which calendar events the plan needs and how to bring the events the app
// wrote earlier in line with them. Plain Dart, no Flutter or DB imports.

import 'dart:convert';

import '../../core/day_key.dart';
import 'plan_logic.dart';

/// Weeks ahead that get calendar events.
const calendarHorizonDays = 56;

/// Length of every event.
const calendarEventDuration = Duration(hours: 1);

/// One event the plan wants in the calendar.
class CalendarEventSpec {
  const CalendarEventSpec({
    required this.key,
    required this.title,
    required this.start,
    required this.end,
    this.description = '',
  });

  /// Stable id of the session ([PlannedSession.id]).
  final String key;
  final String title;
  final DateTime start;
  final DateTime end;
  final String description;

  /// Equal specs need no calendar change.
  /// Local day the event is on.
  String get dayKey => dayKeyOf(start);

  String get signature => '$key|$title|${start.toIso8601String()}|$description';
}

/// An event the app created, remembered so it can be replaced later.
class WrittenEvent {
  const WrittenEvent({
    required this.eventId,
    required this.signature,
    this.day,
    this.calendarId,
  });

  final String eventId;
  final String signature;

  /// Day the event is on. Null for entries saved before it was recorded.
  final String? day;

  /// The calendar the event lives in when it isn't the one in
  /// [WrittenEvents.calendarId] (a delete from an old calendar that failed).
  final String? calendarId;

  WrittenEvent inCalendar(String id) => WrittenEvent(
    eventId: eventId,
    signature: signature,
    day: day,
    calendarId: id,
  );

  /// [day], or for an old entry the day inside its signature
  /// (`key|title|<start iso>|description`), or null when neither is known.
  String? get knownDay {
    if (day != null) return day;
    final m = RegExp(r'\|(\d{4}-\d{2}-\d{2})T\d').firstMatch(signature);
    return m?.group(1);
  }

  Map<String, Object?> toJson() => {
    'id': eventId,
    's': signature,
    if (day != null) 'd': day,
    if (calendarId != null) 'c': calendarId,
  };
}

/// What the app wrote and where. Stored as JSON in `training.calendarEvents`.
class WrittenEvents {
  const WrittenEvents({this.calendarId, this.events = const []});

  final String? calendarId;
  final List<WrittenEvent> events;

  String toJsonString() => jsonEncode({
    'calendarId': calendarId,
    'events': [for (final e in events) e.toJson()],
  });

  static WrittenEvents parse(String? raw) {
    if (raw == null) return const WrittenEvents();
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return const WrittenEvents();
      return WrittenEvents(
        calendarId: j['calendarId'] is String
            ? j['calendarId'] as String
            : null,
        events: [
          for (final e in (j['events'] is List ? j['events'] as List : []))
            if (e is Map && e['id'] is String && e['s'] is String)
              WrittenEvent(
                eventId: e['id'] as String,
                signature: e['s'] as String,
                day: e['d'] is String ? e['d'] as String : null,
                calendarId: e['c'] is String ? e['c'] as String : null,
              ),
        ],
      );
    } on FormatException {
      return const WrittenEvents();
    }
  }
}

/// Events for the sessions in the next [calendarHorizonDays] days from [now].
/// Sessions with a time get a 1 hour event, others (a lift without a time)
/// are left out.
List<CalendarEventSpec> buildEventSpecs(
  List<PlannedSession> sessions,
  DateTime now,
) {
  final today = dayKeyOf(now);
  final last = addDays(today, calendarHorizonDays - 1);
  final out = <CalendarEventSpec>[];
  for (final s in sessions) {
    if (s.dayKey.compareTo(today) < 0 || s.dayKey.compareTo(last) > 0) continue;
    final time = s.item.time;
    if (time == null) continue;
    final parts = time.split(':');
    final h = int.tryParse(parts.first);
    final m = parts.length > 1 ? int.tryParse(parts[1]) : null;
    if (h == null || m == null) continue;
    final day = startOfDay(s.dayKey);
    final start = DateTime(day.year, day.month, day.day, h, m);
    final r = s.run;
    out.add(
      CalendarEventSpec(
        key: s.id,
        title: s.heading,
        start: start,
        end: start.add(calendarEventDuration),
        description: r != null && r.type != RunType.easy ? r.description : '',
      ),
    );
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

/// The change that brings [written] in line with [desired].
class EventDiff {
  const EventDiff({
    required this.keep,
    required this.delete,
    required this.create,
  });

  /// Written events that are still right.
  final List<WrittenEvent> keep;

  /// Written events to remove from the calendar (future ones only).
  final List<WrittenEvent> delete;

  /// Events to add.
  final List<CalendarEventSpec> create;
}

/// Events on a day before [today] are history: they stay in the calendar and
/// are simply dropped from tracking (in neither keep nor delete).
EventDiff diffEvents(
  List<WrittenEvent> written,
  List<CalendarEventSpec> desired,
  String today,
) {
  final wanted = {for (final d in desired) d.signature};
  final have = <String>{};
  final keep = <WrittenEvent>[];
  final delete = <WrittenEvent>[];
  for (final w in written) {
    final day = w.knownDay;
    if (day != null && day.compareTo(today) < 0) continue;
    // A duplicate of one already kept is stray: remove it.
    if (wanted.contains(w.signature) && have.add(w.signature)) {
      keep.add(w);
    } else {
      delete.add(w);
    }
  }
  return EventDiff(
    keep: keep,
    delete: delete,
    create: [
      for (final d in desired)
        if (!have.contains(d.signature)) d,
    ],
  );
}
