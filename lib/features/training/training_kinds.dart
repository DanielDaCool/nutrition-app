// Plain constants shared by the training code. No Flutter or DB imports.

/// What a TrainingActivities row is. Stored as `.index`; only append.
enum TrainingActivityKind { run, lift }

/// KeyValues keys written by the training area (all prefixed `training.`).
class TrainingKeys {
  const TrainingKeys._();

  /// ISO time of the last sync that finished (even if it found nothing).
  static const lastSyncAt = 'training.lastSyncAt';

  /// Short message of the last failed sync; absent after a good one.
  static const lastSyncError = 'training.lastSyncError';

  /// ISO time: the next sync asks Strava for activities from a bit before it.
  static const syncedThrough = 'training.syncedThrough';

  /// Strava heart-rate zones, JSON list of {"min": n, "max": n} (max -1 = open).
  static const hrZones = 'training.hrZones';

  /// ISO time the zones were last fetched (refreshed about daily).
  static const hrZonesAt = 'training.hrZonesAt';

  /// "1" while a Strava account is connected (tokens live in secure storage).
  static const stravaConnected = 'training.stravaConnected';

  /// Regular week + lift names, JSON (see regular_week.dart).
  static const week = 'training.week';

  /// PlanStyle name: `easyOnly` or `easyPlusFaster`.
  static const planStyle = 'training.planStyle';

  /// Plan end day key (a Saturday). Absent = 2027-04-10.
  static const endDate = 'training.endDate';

  /// "0" turns the optional 3 km time trial off; absent = on.
  static const timeTrial = 'training.timeTrial';

  /// Typed start km. Absent = last full week before week 1 from Strava, or 10.
  static const startKm = 'training.startKm';

  /// JSON list of {from, km, end}, oldest first: the start km and end date
  /// that applied from a week (its Sunday) on, so a change leaves the weeks
  /// that already started as they were. Absent = the current values apply to
  /// every week.
  static const planParamsHistory = 'training.planParamsHistory';

  /// "HH:mm" of the daily session notification. Absent = 07:00.
  static const notifyTime = 'training.notifyTime';

  /// "1" while the daily session notification is switched on. Absent = off.
  static const notifyEnabled = 'training.notifyEnabled';

  /// Day key of the last day a session notification was posted.
  static const lastNotified = 'training.lastNotified';

  /// Id of the device calendar the sessions are written to.
  static const calendarId = 'training.calendarId';

  /// JSON list of the calendar events the app wrote (see calendar_logic.dart).
  static const calendarEvents = 'training.calendarEvents';

  /// Day key of the last calendar rewrite (once a day on app open).
  static const calendarSyncedOn = 'training.calendarSyncedOn';
}
