// When to post the daily session notification. Plain Dart, no Flutter or DB
// imports.

import '../../core/day_key.dart';
import 'plan_logic.dart';

/// How long after the notify time a missed notification is still worth
/// posting (the background job only runs about hourly, the phone may have
/// been off).
const notifyGrace = Duration(hours: 6);

/// True when the notification for today should be posted now: there is a
/// session today, it wasn't posted today yet, and [now] is from [notifyTime]
/// ("HH:mm") up to [notifyGrace] after it.
bool shouldNotifyNow({
  required DateTime now,
  required String notifyTime,
  required String? lastNotifiedDayKey,
  required List<PlannedSession> todaysSessions,
}) {
  if (todaysSessions.isEmpty) return false;
  if (lastNotifiedDayKey == dayKeyOf(now)) return false;
  final parts = notifyTime.split(':');
  final hour = int.tryParse(parts.first);
  final minute = parts.length > 1 ? int.tryParse(parts[1]) : null;
  if (hour == null || minute == null) return false;
  final at = DateTime(now.year, now.month, now.day, hour, minute);
  return !now.isBefore(at) && now.isBefore(at.add(notifyGrace));
}

/// "Long run 8 km at 18:30" lines, one per session.
String notificationBody(List<PlannedSession> sessions) => [
  for (final s in sessions)
    s.item.time == null ? s.heading : '${s.heading} at ${s.item.time}',
].join('\n');
