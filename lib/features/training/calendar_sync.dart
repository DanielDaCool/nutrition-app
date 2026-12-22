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
    if (calendarId == null) return;
    final today = dayKeyOf(now);
    if (!force &&
        await readTrainingKey(db, TrainingKeys.calendarSyncedOn) == today) {
      return;
    }
    if (!await gateway.hasPermission()) return;

    var written = WrittenEvents.parse(
      await readTrainingKey(db, TrainingKeys.calendarEvents),
    );
    // The chosen calendar changed: clear what was written to the old one.
    if (written.calendarId != null && written.calendarId != calendarId) {
      for (final e in written.events) {
        await gateway.deleteEvent(written.calendarId!, e.eventId);
      }
      written = const WrittenEvents();
    }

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
      WrittenEvents(calendarId: calendarId, events: kept).toJsonString(),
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
    try {
      if (written.calendarId != null) {
        for (final e in written.events) {
          await gateway.deleteEvent(written.calendarId!, e.eventId);
        }
      }
    } catch (_) {}
    await deleteTrainingKey(db, TrainingKeys.calendarId);
    await deleteTrainingKey(db, TrainingKeys.calendarEvents);
    await deleteTrainingKey(db, TrainingKeys.calendarSyncedOn);
    return;
  }
  await writeTrainingKey(db, TrainingKeys.calendarId, calendarId);
  await syncCalendar(db, gateway, now);
}
