// KeyValues access for the training area (keys prefixed `training.`).

import '../../data/db/database.dart';

Future<String?> readTrainingKey(AppDatabase db, String key) async {
  final row = await (db.select(
    db.keyValues,
  )..where((t) => t.key.equals(key))).getSingleOrNull();
  return row?.value;
}

Future<void> writeTrainingKey(AppDatabase db, String key, String value) => db
    .into(db.keyValues)
    .insertOnConflictUpdate(KeyValuesCompanion.insert(key: key, value: value));

Future<void> deleteTrainingKey(AppDatabase db, String key) =>
    (db.delete(db.keyValues)..where((t) => t.key.equals(key))).go();

/// Live value of one training key.
Stream<String?> watchTrainingKey(AppDatabase db, String key) => (db.select(
  db.keyValues,
)..where((t) => t.key.equals(key))).watchSingleOrNull().map((r) => r?.value);
