// Settings -> Training: the daily session notification and the calendar row.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../calendar_sync.dart';
import '../plan_providers.dart';
import '../training_notifications.dart';

/// Daily notification switch and its time.
class ReminderTiles extends ConsumerWidget {
  const ReminderTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(notifyEnabledProvider).value ?? false;
    final time = ref.watch(trainingSettingsProvider).value?.notifyTime;
    return Column(
      key: const Key('reminderTiles'),
      children: [
        SwitchListTile(
          key: const Key('notifySwitch'),
          secondary: const Icon(Icons.notifications_outlined),
          title: const Text('Session reminder'),
          subtitle: const Text(
            'A notification with today\'s session. Checked about hourly, '
            'so it can come up to an hour late.',
          ),
          value: on,
          onChanged: (v) async {
            final ok = await setNotifyEnabled(
              ref.read(databaseProvider),
              v,
              requestPermission: ref
                  .read(sessionNotifierProvider)
                  .requestPermission,
            );
            if (!ok && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Allow notifications to get the reminder.'),
                ),
              );
            }
            if (ok && v) {
              await ref.read(trainingOnOpenProvider)();
            }
          },
        ),
        if (on && time != null)
          ListTile(
            key: const Key('notifyTimeTile'),
            leading: const Icon(Icons.schedule),
            title: const Text('Reminder time'),
            subtitle: Text(time),
            onTap: () async {
              final parts = time.split(':');
              final picked = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(
                  hour: int.parse(parts[0]),
                  minute: int.parse(parts[1]),
                ),
              );
              if (picked == null) return;
              final hhmm =
                  '${picked.hour.toString().padLeft(2, '0')}:'
                  '${picked.minute.toString().padLeft(2, '0')}';
              await ref.read(trainingPlanActionsProvider).setNotifyTime(hhmm);
            },
          ),
      ],
    );
  }
}

/// Picks the device calendar the plan is written to. Hidden where no
/// calendar API is available.
class CalendarTile extends ConsumerWidget {
  const CalendarTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gateway = ref.watch(calendarGatewayProvider);
    if (gateway == null) return const SizedBox.shrink();
    final chosen = ref.watch(calendarIdProvider).value;
    return ListTile(
      key: const Key('calendarTile'),
      leading: const Icon(Icons.calendar_month_outlined),
      title: const Text('Calendar'),
      subtitle: Text(
        chosen == null
            ? 'Off. Pick a calendar to get the next 8 weeks of sessions.'
            : 'Writing the next 8 weeks to your calendar',
      ),
      onTap: () => _pick(context, ref, gateway),
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    CalendarGateway gateway,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await gateway.requestPermission()) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Allow calendar access to use this.')),
      );
      return;
    }
    final calendars = await gateway.writableCalendars();
    if (!context.mounted) return;
    final result = await showDialog<_Pick>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('Calendar'),
        children: [
          for (final c in calendars)
            SimpleDialogOption(
              key: Key('calendar-${c.id}'),
              onPressed: () => Navigator.pop(context, _Pick(c.id)),
              child: Text(
                c.account == null ? c.name : '${c.name} (${c.account})',
              ),
            ),
          if (calendars.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No writable calendar found.'),
            ),
          SimpleDialogOption(
            key: const Key('calendarOff'),
            onPressed: () => Navigator.pop(context, const _Pick(null)),
            child: const Text('Don\'t write to a calendar'),
          ),
        ],
      ),
    );
    if (result == null) return;
    await chooseCalendar(
      ref.read(databaseProvider),
      gateway,
      result.id,
      ref.read(clockProvider)(),
    );
  }
}

class _Pick {
  const _Pick(this.id);
  final String? id;
}
