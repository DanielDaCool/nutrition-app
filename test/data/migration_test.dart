import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/activity/activity_repository.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('migration_test');
    file = File('${dir.path}/db.sqlite');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  AppDatabase open() => AppDatabase(NativeDatabase(file));

  /// Makes the file look like a v1 install: current schema, then [downgrade]
  /// applied, with user_version set back to 1.
  Future<void> makeV1(Future<void> Function(AppDatabase db) downgrade) async {
    final db = open();
    await db.customSelect('SELECT 1').get(); // opens and creates tables
    await downgrade(db);
    await db.customStatement('PRAGMA user_version = 1');
    await db.close();
  }

  /// Makes the file look like a v2 install: current schema, then [downgrade]
  /// applied, with user_version set back to 2.
  Future<void> makeV2(Future<void> Function(AppDatabase db) downgrade) async {
    final db = open();
    await db.customSelect('SELECT 1').get(); // opens and creates tables
    await downgrade(db);
    await db.customStatement('PRAGMA user_version = 2');
    await db.close();
  }

  test('v1 install without manual_exercises gets the table', () async {
    await makeV1((db) => db.customStatement('DROP TABLE manual_exercises'));

    final db = open();
    addTearDown(db.close);
    // Before the fix this threw "no such table: manual_exercises", which the
    // Activity card showed as "Couldn't load your activity".
    final days = await loadActivityRange(db, '2026-09-25', '2026-09-25');
    expect(days.single.workouts, isEmpty);

    await addManualExercise(
      db,
      dayKey: '2026-09-25',
      activityName: 'Treadmill walk',
      durationMin: 30,
      kcal: 200,
      distanceKm: 2.5,
      inclinePct: 6,
      now: DateTime(2026, 9, 25, 10),
    );
    final w = (await loadActivityRange(
      db,
      '2026-09-25',
      '2026-09-25',
    )).single.workouts.single;
    expect(w.distanceKm, 2.5);
    expect(w.inclinePct, 6);
  });

  test('v1 manual_exercises without distance/incline gets the columns', () async {
    await makeV1((db) async {
      await db.customStatement('DROP TABLE manual_exercises');
      await db.customStatement(
        'CREATE TABLE manual_exercises ('
        'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
        'day_key TEXT NOT NULL, activity_name TEXT NOT NULL, '
        'duration_min REAL NOT NULL, met_value REAL NULL, '
        'kcal REAL NOT NULL, created_at INTEGER NOT NULL)',
      );
      await db.customStatement(
        "INSERT INTO manual_exercises (day_key, activity_name, duration_min, "
        "met_value, kcal, created_at) "
        "VALUES ('2026-09-25', 'Cycling, moderate', 30, 8.0, 320, 1790000000)",
      );
    });

    final db = open();
    addTearDown(db.close);
    final row = await db.select(db.manualExercises).getSingle();
    expect(row.activityName, 'Cycling, moderate');
    expect(row.kcal, 320);
    expect(row.distanceKm, isNull);
    expect(row.inclinePct, isNull);
  });

  test(
    'v2 install without goal_direction gets the column, defaulting to lose',
    () async {
      await makeV2(
        (db) => db.customStatement(
          'ALTER TABLE profiles DROP COLUMN goal_direction',
        ),
      );

      final db = open();
      addTearDown(db.close);
      // Before the fix this would throw "no such column: goal_direction" as
      // soon as anything touched the profiles table.
      await db
          .into(db.profiles)
          .insert(
            ProfilesCompanion.insert(
              id: const Value(1),
              sex: 0,
              birthDate: DateTime(1996, 9, 25),
              heightCm: 180,
              activityLevel: 2,
              goalWeightKg: 75,
              updatedAt: DateTime(2026, 9, 25),
            ),
          );
      final inserted = await db.select(db.profiles).getSingle();
      expect(inserted.goalDirection, 0); // lose, the documented default
    },
  );

  /// Drops the v4 training tables, like a file written before they existed.
  Future<void> dropTrainingTables(AppDatabase db) async {
    await db.customStatement('DROP TABLE lift_sets');
    await db.customStatement('DROP TABLE training_overrides');
    await db.customStatement('DROP TABLE training_activities');
    // Older installs also lack Workouts.distance_km (added in v5).
    await db.customStatement('ALTER TABLE workouts DROP COLUMN distance_km');
  }

  Future<void> expectTrainingTablesWork(AppDatabase db) async {
    await db
        .into(db.trainingActivities)
        .insert(
          TrainingActivitiesCompanion.insert(
            id: const Value(12345678901),
            dayKey: '2026-12-27',
            startTime: DateTime(2026, 12, 27, 18),
            kind: 1,
            name: 'Legs',
            movingSeconds: 3600,
            syncedAt: DateTime(2026, 12, 27, 20),
          ),
        );
    await db
        .into(db.liftSets)
        .insert(
          LiftSetsCompanion.insert(
            activityId: 12345678901,
            dayKey: '2026-12-27',
            exerciseName: 'Squat',
            setNumber: 1,
            weightKg: 100,
            reps: 5,
          ),
        );
    await db
        .into(db.trainingOverrides)
        .insert(
          TrainingOverridesCompanion.insert(
            dayKey: '2026-12-30',
            kind: 0,
            createdAt: DateTime(2026, 12, 27),
          ),
        );
    expect(await db.select(db.liftSets).get(), hasLength(1));
    final idx = await db
        .customSelect(
          "SELECT sql FROM sqlite_master WHERE type = 'index' "
          "AND name = 'training_overrides_day_idx'",
        )
        .get();
    expect(idx, hasLength(1));
    expect(idx.single.read<String>('sql').toUpperCase(), contains('UNIQUE'));
  }

  test('v3 install without the training tables gets them', () async {
    final db0 = open();
    await db0.customSelect('SELECT 1').get();
    await dropTrainingTables(db0);
    await db0.customStatement('PRAGMA user_version = 3');
    await db0.close();

    final db = open();
    addTearDown(db.close);
    await expectTrainingTablesWork(db);
  });

  test('v2 install walks through v3 and v4', () async {
    await makeV2((db) async {
      await dropTrainingTables(db);
      await db.customStatement(
        'ALTER TABLE profiles DROP COLUMN goal_direction',
      );
    });
    final db = open();
    addTearDown(db.close);
    await expectTrainingTablesWork(db);
    await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(
            sex: 0,
            birthDate: DateTime(1996, 9, 25),
            heightCm: 180,
            activityLevel: 2,
            goalWeightKg: 75,
            updatedAt: DateTime(2026, 9, 25),
          ),
        );
    expect((await db.select(db.profiles).getSingle()).goalDirection, 0);
  });

  test('v1 install walks through every step to v4', () async {
    await makeV1((db) async {
      await dropTrainingTables(db);
      await db.customStatement('DROP TABLE manual_exercises');
      await db.customStatement(
        'ALTER TABLE profiles DROP COLUMN goal_direction',
      );
    });
    final db = open();
    addTearDown(db.close);
    await expectTrainingTablesWork(db);
    final days = await loadActivityRange(db, '2026-09-25', '2026-09-25');
    expect(days.single.workouts, isEmpty);
  });

  Future<void> insertWorkout(AppDatabase db, {double? distanceKm}) => db
      .into(db.workouts)
      .insert(
        WorkoutsCompanion.insert(
          id: 'hc-1',
          dayKey: '2026-12-27',
          title: 'Running',
          startTime: DateTime(2026, 12, 27, 7),
          endTime: DateTime(2026, 12, 27, 7, 30),
          syncedAt: DateTime(2026, 12, 27, 8),
          distanceKm: Value(distanceKm),
        ),
      );

  test('v4 install keeps its workouts and gets Workouts.distanceKm', () async {
    final db0 = open();
    await db0.customSelect('SELECT 1').get();
    await insertWorkout(db0);
    await db0.customStatement('ALTER TABLE workouts DROP COLUMN distance_km');
    await db0.customStatement('PRAGMA user_version = 4');
    await db0.close();

    final db = open();
    addTearDown(db.close);
    final w = await db.select(db.workouts).getSingle();
    expect(w.id, 'hc-1');
    expect(w.title, 'Running');
    expect(w.distanceKm, isNull);
    await (db.update(db.workouts))
        .write(const WorkoutsCompanion(distanceKm: Value(5.2)));
    expect((await db.select(db.workouts).getSingle()).distanceKm, 5.2);
  });

  test(
    'a half-applied v5 step (column already there) can be repeated',
    () async {
      final db0 = open();
      await db0.customSelect('SELECT 1').get();
      await insertWorkout(db0, distanceKm: 3.4);
      await db0.customStatement('PRAGMA user_version = 4');
      await db0.close();

      final db = open();
      addTearDown(db.close);
      expect((await db.select(db.workouts).getSingle()).distanceKm, 3.4);
    },
  );

  test('bumping schemaVersion needs a migration step and an import upgrade', () {
    // This number changed? A schema change needs all of:
    //  1. A migration step in AppDatabase.migration (lib/data/db/database.dart)
    //     — existing installs get it applied to their on-device file.
    //  2. A matching step in _upgrade (lib/features/settings/data_import.dart)
    //     — the same transform, so a backup made before this change still
    //     imports (it never goes through the migrator).
    //  3. A test exercising the upgrade from every earlier schema version
    //     (here, and in test/features/settings/data_import_test.dart).
    // Bump this assertion once all three are done, so the diff doesn't slip
    // through unnoticed.
    final db = open();
    addTearDown(db.close);
    expect(db.schemaVersion, 5);
  });
}
