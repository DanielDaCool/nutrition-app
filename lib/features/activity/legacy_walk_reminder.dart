// The walk reminder was removed. Installs that had it switched on still have
// its periodic WorkManager job registered, so main() cancels it once at
// startup. The no-op dispatcher is only there because WorkManager needs a
// callback registered for any job that fires before the cancel lands.
import 'package:workmanager/workmanager.dart';

/// Unique name the removed walk reminder registered its periodic job under.
const legacyWalkReminderUniqueName = 'walk-reminder-check';

/// Registered with `Workmanager().initialize` in main(). Does nothing.
@pragma('vm:entry-point')
void legacyCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async => true);
}

/// Cancels the removed walk reminder's background job, if one is registered.
/// Safe to call on every start; never throws.
Future<void> cancelLegacyWalkReminder() async {
  try {
    await Workmanager().cancelByUniqueName(legacyWalkReminderUniqueName);
  } catch (_) {
    // Nothing to cancel, or the plugin isn't available: ignore.
  }
}
