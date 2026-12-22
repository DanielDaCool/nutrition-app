// Writes the next 8 weeks of sessions to a device calendar. The calendar API
// sits behind [CalendarGateway] so tests use a fake.

import '../../core/app_features.dart';
import '../../core/day_key.dart';
import '../../core/feature_choices_repository.dart';
import '../../data/db/database.dart';
import 'calendar_logic.dart';
import 'plan_loader.dart';
import 'training_kinds.dart';
import 'training_repository.dart';

/// A calendar on the phone that can be written to.
class DeviceCalendarInfo {
  const DeviceCalendarInfo({
    required this.id,
    required this.name,
    this.account,
  });

  final String id;
  final String name;
  final String? account;
}

abstract class CalendarGateway {
  /// Asks the user (explicit actions only).
  Future<bool> requestPermission();

  /// Whether access is already granted. Never prompts.
  Future<bool> hasPermission();
  Future<List<DeviceCalendarInfo>> writableCalendars();

  /// Returns the new event's id, or null when it couldn't be created.
  Future<String?> createEvent(String calendarId, CalendarEventSpec event);

  /// True when the event is gone (deleted, or already not there); false when
  /// the delete failed and should be retried.
  Future<bool> deleteEvent(String calendarId, String eventId);
}

/// Brings the calendar in line with the plan. No-op while the feature is off
/// or no calendar is chosen, or calendar access isn't granted (this never asks
/// for it: the user grants it when choosing a calendar). [force] skips the once-a-day check. Never throws.
Future<void> syncCalendar(
  AppDatabase db,
  CalendarGateway gateway,
  DateTime now, {
  bool force = true,
}) async {
  try {
    final off = await (db.select(
      db.keyValues,
    )..where((t) => t.key.equals(disabledFeaturesKey))).getSingleOrNull();
    if ((off?.value ?? '')
        .split(',')
        .contains(AppFeature.training.storageKey)) {
      return;
    }
    final calendarId = await readTrainingKey(db, TrainingKeys.calendarId);
    if (calendarId == null) {
      // No calendar chosen: only retry deletes that failed when it was cleared.
      if (!await gateway.hasPermission()) return;
      final left = WrittenEvents.parse(
        await readTrainingKey(db, TrainingKeys.calendarEvents),
      );
      if (left.events.isEmpty) return;
      final still = await _deleteAll(gateway, left.calendarId, left.events);
      if (still.isEmpty) {
        await deleteTrainingKey(db, TrainingKeys.calendarEvents);
      } else {
        await writeTrainingKey(
          db,
          TrainingKeys.calendarEvents,
          WrittenEvents(events: still).toJsonString(),
        );
      }
      return;
    }
    final today = dayKeyOf(now);
    if (!force &&
        await readTrainingKey(db, TrainingKeys.calendarSyncedOn) == today) {
      return;
    }
    if (!await gateway.hasPermission()) return;

    var written = WrittenEvents.parse(
      await readTrainingKey(db, TrainingKeys.calendarEvents),
    );
    // Events in another calendar than the chosen one (the choice changed):
    // delete them from their own calendar. Failures stay tracked, stamped
    // with that calendar, and are retried next sync without blocking writes
    // to the new calendar.
    var leftovers = <WrittenEvent>[];
    final current = <WrittenEvent>[];
    for (final e in written.events) {
      final own = e.calendarId ?? written.calendarId;
      if (own == null || own == calendarId) {
        current.add(e);
      } else {
        leftovers.add(e);
      }
    }
    if (leftovers.isNotEmpty) {
      leftovers = await _deleteAll(gateway, written.calendarId, leftovers);
    }
    written = WrittenEvents(calendarId: calendarId, events: current);

    final sessions = await loadPlannedSessions(db, fromDayKey: today);
    final diff = diffEvents(
      written.events,
      buildEventSpecs(sessions, now),
      today,
    );
    // Events still to delete stay tracked until they are really gone.
    final kept = [...diff.keep, ...diff.delete];
    Future<void> save() => writeTrainingKey(
      db,
      TrainingKeys.calendarEvents,
      WrittenEvents(
        calendarId: calendarId,
        events: [...kept, ...leftovers],
      ).toJsonString(),
    );
    // Saved after every change so an abort never orphans an event.
    await save();
    for (final e in diff.delete) {
      // A failed delete stays tracked and is retried on the next sync.
      if (await gateway.deleteEvent(calendarId, e.eventId)) {
        kept.remove(e);
        await save();
      }
    }
    for (final spec in diff.create) {
      final id = await gateway.createEvent(calendarId, spec);
      if (id != null) {
        kept.add(
          WrittenEvent(
            eventId: id,
            signature: spec.signature,
            day: spec.dayKey,
          ),
        );
        await save();
      }
    }
    await writeTrainingKey(db, TrainingKeys.calendarSyncedOn, today);
  } catch (_) {
    // Retried on the next change or app open.
  }
}

/// Picks the calendar to write to and writes the plan to it. Null clears the
/// choice and removes the events the app wrote.
Future<void> chooseCalendar(
  AppDatabase db,
  CalendarGateway gateway,
  String? calendarId,
  DateTime now,
) async {
  if (calendarId == null) {
    final written = WrittenEvents.parse(
      await readTrainingKey(db, TrainingKeys.calendarEvents),
    );
    var still = <WrittenEvent>[];
    try {
      still = await _deleteAll(gateway, written.calendarId, written.events);
    } catch (_) {
      still = written.events;
    }
    await deleteTrainingKey(db, TrainingKeys.calendarId);
    if (still.isEmpty) {
      await deleteTrainingKey(db, TrainingKeys.calendarEvents);
    } else {
      // Failed deletes stay tracked and are retried by later syncs.
      await writeTrainingKey(
        db,
        TrainingKeys.calendarEvents,
        WrittenEvents(events: still).toJsonString(),
      );
    }
    await deleteTrainingKey(db, TrainingKeys.calendarSyncedOn);
    return;
  }
  await writeTrainingKey(db, TrainingKeys.calendarId, calendarId);
  await syncCalendar(db, gateway, now);
}

/// Deletes [events] from the calendar each lives in ([defaultCalendarId] when
/// it isn't stamped). Returns the ones that are still there, stamped with
/// their calendar so they can be retried later. Never throws.
Future<List<WrittenEvent>> _deleteAll(
  CalendarGateway gateway,
  String? defaultCalendarId,
  List<WrittenEvent> events,
) async {
  final still = <WrittenEvent>[];
  for (final e in events) {
    final own = e.calendarId ?? defaultCalendarId;
    if (own == null) continue; // nowhere known to delete from
    var gone = false;
    try {
      gone = await gateway.deleteEvent(own, e.eventId);
    } catch (_) {}
    if (!gone) still.add(e.inCalendar(own));
  }
  return still;
}
