import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/app/providers.dart';
import 'package:nutrition_app/features/training/strava/strava_connection.dart';
import 'package:nutrition_app/features/training/strava/strava_store.dart';

import '../../../helpers/test_db.dart';

class _SlowStore extends MemoryStravaStore {
  final gate = Completer<void>();

  @override
  Future<void> clearTokens() async {
    await gate.future;
    await super.clearTokens();
  }
}

void main() {
  test('disconnect after the container is disposed does not throw', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final store = _SlowStore();
    var cancels = 0;
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        stravaStoreProvider.overrideWithValue(store),
        trainingSchedulerProvider.overrideWithValue(
          TrainingScheduler(
            register: () async {},
            cancel: () async => cancels++,
          ),
        ),
      ],
    );
    final controller = container.read(stravaControllerProvider.notifier);
    final pending = controller.disconnect();
    await Future<void>.delayed(Duration.zero);
    container.dispose();
    store.gate.complete();
    await pending;
    expect(cancels, 0);
  });
}
