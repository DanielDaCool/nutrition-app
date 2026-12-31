import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/data/db/database.dart';
import 'package:nutrition_app/features/training/plan_providers.dart';
import 'package:nutrition_app/features/training/plan_repository.dart';
import 'package:nutrition_app/features/training/training_repository.dart';

import '../../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer c;
  final wed = DateTime(2027, 1, 6, 9);
  const id = '2027-01-06|Long run|';

  setUp(() {
    db = openTestDatabase();
    c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => wed),
      ],
    );
  });
  tearDown(() async {
    c.dispose();
    await db.close();
  });

  Future<TrainingView> view() async {
    c.listen(trainingViewProvider, (_, _) {});
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final v = c.read(trainingViewProvider).value;
      if (v != null) return v;
    }
    throw StateError('view did not load');
  }

  test('effective state: manual beats automatic, else automatic', () async {
    var v = await view();
    final s = v.week.days
        .expand((d) => d.sessions)
        .firstWhere((s) => s.id == id);
    expect(v.isDone(s), isFalse);
    expect(v.upcoming.any((u) => u.id == id), isTrue);

    await writeTrainingKey(db, '$sessionDonePrefix$id', '1');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    v = await view();
    expect(v.isDone(s), isTrue);
    expect(v.autoDone(s), isFalse);
    expect(v.upcoming.any((u) => u.id == id), isFalse);

    await db
        .into(db.trainingActivities)
        .insert(
          TrainingActivitiesCompanion.insert(
            id: const Value(1),
            dayKey: '2027-01-06',
            startTime: DateTime(2027, 1, 6, 8),
            kind: 0,
            name: 'Run',
            movingSeconds: 1800,
            distanceKm: const Value(5),
            syncedAt: wed,
          ),
        );
    await writeTrainingKey(db, '$sessionDonePrefix$id', '0');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    v = await view();
    expect(v.autoDone(s), isTrue);
    expect(v.isDone(s), isFalse);
  });

  test('toggleSessionDone writes the opposite, clears at automatic', () async {
    await toggleSessionDone(db, id, effective: false, auto: false);
    expect(await readSessionOverrides(db), {id: true});
    await toggleSessionDone(db, id, effective: true, auto: false);
    expect(await readSessionOverrides(db), isEmpty);
    await toggleSessionDone(db, id, effective: true, auto: true);
    expect(await readSessionOverrides(db), {id: false});
    expect(await readTrainingKey(db, '$sessionDonePrefix$id'), '0');
  });

  test('junk values are ignored', () async {
    await writeTrainingKey(db, '${sessionDonePrefix}x', 'maybe');
    expect(await readSessionOverrides(db), isEmpty);
  });
}
