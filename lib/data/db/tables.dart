// Drift table definitions for the whole app. After changing this file run
// `dart run build_runner build` to regenerate database.g.dart.

import 'package:drift/drift.dart';

// Day-based rows use `dayKey` (YYYY-MM-DD, local time) — see lib/core/day_key.dart.
// Enum columns store the enum's index; never reorder the enums in
// lib/domain/models.dart, only append.

/// Single-row table (id = 1) with the user's profile and goal settings.
class Profiles extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  IntColumn get sex => integer()(); // Sex.index
  DateTimeColumn get birthDate => dateTime()();
  RealColumn get heightCm => real()();
  IntColumn get activityLevel => integer()(); // ActivityLevel.index
  RealColumn get goalWeightKg => real()();

  /// GoalDirection.index. Defaults to 0 (lose) so installs saved before this
  /// column existed keep losing toward goalWeightKg, unchanged.
  IntColumn get goalDirection => integer().withDefault(const Constant(0))();

  /// Desired weekly rate of change as % of body weight (e.g. 0.5) — a loss
  /// rate or a gain rate depending on [goalDirection].
  RealColumn get weeklyRatePct => real().withDefault(const Constant(0.5))();

  /// Protein grams per kg of reference body weight.
  RealColumn get proteinPerKg => real().withDefault(const Constant(2.0))();

  /// DateTime.weekday of the weekly check-in (7 = Sunday).
  IntColumn get checkInWeekday => integer().withDefault(const Constant(7))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Food definitions: from Open Food Facts, USDA, or created by the user.
class Foods extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 'off', 'usda', 'custom' or 'builtin'.
  TextColumn get source => text()();

  /// Barcode (off), fdcId (usda), null for custom.
  TextColumn get externalId => text().nullable()();

  /// Barcode for custom foods entered from a label (so a later scan finds it).
  TextColumn get barcode => text().nullable()();
  TextColumn get name => text()();
  TextColumn get brand => text().nullable()();
  RealColumn get kcalPer100g => real()();
  RealColumn get proteinPer100g => real()();
  RealColumn get fatPer100g => real()();
  RealColumn get carbsPer100g => real()();

  /// Optional default serving, e.g. "1 slice" = 30 g.
  TextColumn get servingName => text().nullable()();
  RealColumn get servingGrams => real().nullable()();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  DateTimeColumn get lastUsedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {source, externalId},
  ];
}

/// One logged portion of a food. Nutrition is copied at log time so editing a
/// food later doesn't rewrite history.
@TableIndex(name: 'food_log_day_idx', columns: {#dayKey})
class FoodLogEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get dayKey => text()();
  IntColumn get meal => integer()(); // Meal.index
  IntColumn get foodId => integer().references(Foods, #id)();
  RealColumn get grams => real()();
  RealColumn get kcal => real()();
  RealColumn get proteinG => real()();
  RealColumn get fatG => real()();
  RealColumn get carbsG => real()();
  DateTimeColumn get createdAt => dateTime()();
}

/// A named group of foods the user can log in one go.
class SavedMeals extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime()();
}

/// One food and amount (grams) in a saved meal; deleted with its meal.
class SavedMealItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get savedMealId =>
      integer().references(SavedMeals, #id, onDelete: KeyAction.cascade)();
  IntColumn get foodId => integer().references(Foods, #id)();
  RealColumn get grams => real()();
}

/// One weigh-in per day (latest entry for a day replaces the previous one).
class WeighIns extends Table {
  TextColumn get dayKey => text()();
  RealColumn get weightKg => real()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {dayKey};
}

/// Per-day flags. A missing row means "not fully logged".
@DataClassName('DayStatus')
class DayStatuses extends Table {
  TextColumn get dayKey => text()();
  BoolColumn get fullyLogged => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {dayKey};
}

/// Daily step totals copied from Health Connect.
class DailySteps extends Table {
  TextColumn get dayKey => text()();
  IntColumn get steps => integer()();
  DateTimeColumn get syncedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {dayKey};
}

/// Workout sessions copied from Health Connect (e.g. written by Hevy).
@TableIndex(name: 'workouts_day_idx', columns: {#dayKey})
class Workouts extends Table {
  /// Health Connect record id (stable across syncs).
  TextColumn get id => text()();
  TextColumn get dayKey => text()();
  TextColumn get title => text()();
  DateTimeColumn get startTime => dateTime()();
  DateTimeColumn get endTime => dateTime()();

  /// Health Connect exercise type name, e.g. 'STRENGTH_TRAINING'.
  TextColumn get activityType => text().nullable()();
  TextColumn get sourceApp => text().nullable()();
  RealColumn get kcal => real().nullable()();

  /// Session distance in km (sum of Health Connect distance records inside
  /// the session); null when the source wrote none.
  RealColumn get distanceKm => real().nullable()();
  DateTimeColumn get syncedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Manually logged aerobic exercise (e.g. a bike ride or treadmill walk) not
/// captured by Health Connect. Calories are a MET-based estimate the user
/// can override; `metValue` is null when the estimate was overridden or
/// came from speed and incline (walks and runs).
@TableIndex(name: 'manual_exercises_day_idx', columns: {#dayKey})
class ManualExercises extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get dayKey => text()();
  TextColumn get activityName => text()();
  RealColumn get durationMin => real()();
  RealColumn get metValue => real().nullable()();
  RealColumn get kcal => real()();

  /// Walks and runs only: distance covered and treadmill incline (%).
  RealColumn get distanceKm => real().nullable()();
  RealColumn get inclinePct => real().nullable()();
  DateTimeColumn get createdAt => dateTime()();
}

/// Targets accepted by the user; the newest effectiveFrom <= today applies.
@DataClassName('TargetRecord')
class TargetHistory extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Day key from which this target applies; one row per day.
  TextColumn get effectiveFrom => text()();
  RealColumn get kcal => real()();
  RealColumn get proteinG => real()();
  RealColumn get fatG => real()();
  RealColumn get carbsG => real()();
  RealColumn get maintenanceKcal => real()();
  IntColumn get method => integer()(); // TargetMethod.index

  /// JSON with the numbers behind the recommendation (shown on check-in).
  TextColumn get explanationJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
}

/// Runs and weight-training sessions copied from Strava (area F, training).
/// `id` is the Strava activity id, so a re-sync replaces rather than doubles.
@TableIndex(name: 'training_activities_day_idx', columns: {#dayKey})
class TrainingActivities extends Table {
  IntColumn get id => integer()();
  TextColumn get dayKey => text()();
  DateTimeColumn get startTime => dateTime()();

  /// 0 = run, 1 = lift (see TrainingActivityKind in lib/features/training).
  IntColumn get kind => integer()();
  TextColumn get name => text()();
  IntColumn get movingSeconds => integer()();

  /// Runs only; null for lifts.
  RealColumn get distanceKm => real().nullable()();
  RealColumn get avgHeartRate => real().nullable()();
  RealColumn get maxHeartRate => real().nullable()();

  /// Runs only: JSON list of 5 numbers, seconds spent in each heart-rate
  /// zone (zone 1 first). Null when there was no heart-rate stream.
  TextColumn get zoneSecondsJson => text().nullable()();
  DateTimeColumn get syncedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One set of one exercise, parsed from the Hevy text in a lift activity's
/// Strava description. Deleted and rewritten whenever the activity re-syncs.
@TableIndex(name: 'lift_sets_activity_idx', columns: {#activityId})
class LiftSets extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get activityId => integer().references(
    TrainingActivities,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get dayKey => text()();
  TextColumn get exerciseName => text()();

  /// Position within the exercise, from 1.
  IntColumn get setNumber => integer()();
  RealColumn get weightKg => real()();
  IntColumn get reps => integer()();
}

/// A one-week change to the regular training week: skip a session, or move
/// or swap it. `dayKey` is the planned day it applies to; one row per day.
/// Swapping two days is two rows, each pointing at the other. Written by the
/// training plan screens (PR 4); the table is created now so there is only
/// one migration.
@TableIndex(
  name: 'training_overrides_day_idx',
  columns: {#dayKey},
  unique: true,
)
class TrainingOverrides extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get dayKey => text()();

  /// 0 = skip, 1 = move, 2 = swap.
  IntColumn get kind => integer()();

  /// Day the session moves to (move and swap); null for skip.
  TextColumn get newDayKey => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
}

/// Small key/value store for sync cursors and app state.
class KeyValues extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}
