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
}
