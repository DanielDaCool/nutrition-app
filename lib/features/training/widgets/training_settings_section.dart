// Settings -> Training: the Strava row (set up, connect, sync, disconnect).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/providers.dart';
import '../../../core/app_features.dart';
import '../../../core/day_key.dart';
import '../plan_logic.dart';
import '../plan_providers.dart';
import '../strava/strava_connection.dart';
import 'reminder_tiles.dart';

/// The Training section of Settings. Shows nothing while the feature is off.
class TrainingSettingsSection extends ConsumerWidget {
  const TrainingSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(featureEnabledProvider(AppFeature.training))) {
      return const SizedBox.shrink();
    }
    return Column(
      key: const Key('trainingSettingsSection'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text('Training', style: TextStyle(fontSize: 16)),
        ),
        const StravaTile(),
        const PlanSettingsTiles(),
        const ReminderTiles(),
        const CalendarTile(),
      ],
    );
  }
}

class StravaTile extends ConsumerWidget {
  const StravaTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(stravaControllerProvider);
    final controller = ref.read(stravaControllerProvider.notifier);
    final lastSync = ref.watch(stravaLastSyncAtProvider).value;
    final lastError = ref.watch(stravaLastErrorProvider).value;

    final String subtitle;
    if (!status.loaded) {
      subtitle = 'Checking...';
    } else if (!status.configured) {
      subtitle = 'Not set up';
    } else if (!status.connected) {
      subtitle = 'Not connected';
    } else if (status.syncing) {
      subtitle = 'Connected. Syncing...';
    } else if (lastError != null) {
      subtitle = 'Connected. Last sync failed: $lastError';
    } else if (lastSync != null) {
      subtitle =
          'Connected. Last sync ${DateFormat('d MMM, HH:mm').format(lastSync)}';
    } else {
      subtitle = 'Connected. Not synced yet';
    }

    final actions = <Widget>[
      if (status.loaded && !status.configured)
        FilledButton(
          key: const Key('stravaSetUp'),
          onPressed: () => _editClient(context, ref),
          child: const Text('Set up'),
        ),
      if (status.configured && !status.connected)
        FilledButton(
          key: const Key('stravaConnect'),
          onPressed: controller.connect,
          child: const Text('Connect'),
        ),
      if (status.connected) ...[
        FilledButton.tonal(
          key: const Key('stravaSyncNow'),
          onPressed: status.syncing ? null : controller.syncNow,
          child: const Text('Sync now'),
        ),
        TextButton(
          key: const Key('stravaDisconnect'),
          onPressed: controller.disconnect,
          child: const Text('Disconnect'),
        ),
      ],
      if (status.configured)
        TextButton(
          key: const Key('stravaChangeClient'),
          onPressed: () => _editClient(context, ref),
          child: const Text('Change ID and secret'),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          key: const Key('stravaTile'),
          leading: const Icon(Icons.directions_run),
          title: const Text('Strava'),
          subtitle: Text(
            status.message == null ? subtitle : '$subtitle\n${status.message}',
          ),
          isThreeLine: status.message != null,
        ),
        if (actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 4, children: actions),
          ),
      ],
    );
  }

  Future<void> _editClient(BuildContext context, WidgetRef ref) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _ClientDialog(),
    );
    if (result == null) return;
    await ref
        .read(stravaControllerProvider.notifier)
        .saveClient(result.$1, result.$2);
  }
}

class _ClientDialog extends StatefulWidget {
  const _ClientDialog();

  @override
  State<_ClientDialog> createState() => _ClientDialogState();
}

class _ClientDialogState extends State<_ClientDialog> {
  final _id = TextEditingController();
  final _secret = TextEditingController();

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  bool get _valid =>
      _id.text.trim().isNotEmpty && _secret.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Strava API app'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'From strava.com/settings/api. Kept only on this phone, in the '
            'secure keystore. Set the Authorization Callback Domain to '
            'localhost.',
          ),
          TextField(
            key: const Key('stravaClientId'),
            controller: _id,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Client ID'),
            onChanged: (_) => setState(() {}),
          ),
          TextField(
            key: const Key('stravaClientSecret'),
            controller: _secret,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Client secret'),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('stravaSaveClient'),
          onPressed: _valid
              ? () =>
                    Navigator.of(context)
                        .pop((_id.text.trim(), _secret.text.trim()))
              : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Plan style, end date, time trial and start km.
class PlanSettingsTiles extends ConsumerWidget {
  const PlanSettingsTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(trainingSettingsProvider).value;
    final startKm = ref.watch(trainingEffectiveStartKmProvider);
    if (settings == null) return const SizedBox.shrink();
    final actions = ref.read(trainingPlanActionsProvider);
    return Column(
      key: const Key('planSettings'),
      children: [
        ListTile(
          leading: const Icon(Icons.speed),
          title: const Text('Plan style'),
          trailing: DropdownButton<PlanStyle>(
            key: const Key('planStyleDropdown'),
            value: settings.style,
            items: [
              for (final s in PlanStyle.values)
                DropdownMenuItem(value: s, child: Text(s.label)),
            ],
            onChanged: (v) {
              if (v != null) actions.setStyle(v);
            },
          ),
        ),
        ListTile(
          key: const Key('planEndDateTile'),
          leading: const Icon(Icons.event),
          title: const Text('Plan end date'),
          subtitle: Text(
            DateFormat('EEE d MMM yyyy').format(startOfDay(settings.endDayKey)),
          ),
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: startOfDay(settings.endDayKey),
              firstDate: startOfDay(planStartDayKey),
              lastDate: startOfDay(planStartDayKey)
                  .add(const Duration(days: 7 * 52)),
            );
            if (picked != null) await actions.setEndDate(dayKeyOf(picked));
          },
        ),
        SwitchListTile(
          key: const Key('timeTrialSwitch'),
          secondary: const Icon(Icons.timer_outlined),
          title: const Text('3 km time trial'),
          subtitle: const Text('Replaces Friday\'s run in weeks 3, 8 and 13'),
          value: settings.timeTrial,
          onChanged: actions.setTimeTrial,
        ),
        ListTile(
          key: const Key('startKmTile'),
          leading: const Icon(Icons.route),
          title: const Text('Start km per week'),
          subtitle: Text(
            settings.startKm == null
                ? 'Automatic: ${formatKm(startKm ?? defaultStartKm)} '
                      '(last full week of runs before week 1, else 10 km)'
                : formatKm(settings.startKm!),
          ),
          onTap: () async {
            final result = await showDialog<_KmResult>(
              context: context,
              builder: (_) => _StartKmDialog(initial: settings.startKm),
            );
            if (result != null) await actions.setStartKm(result.km);
          },
        ),
      ],
    );
  }
}

class _KmResult {
  const _KmResult(this.km);
  final double? km;
}

class _StartKmDialog extends StatefulWidget {
  const _StartKmDialog({this.initial});
  final double? initial;

  @override
  State<_StartKmDialog> createState() => _StartKmDialogState();
}

class _StartKmDialogState extends State<_StartKmDialog> {
  late final _c = TextEditingController(text: widget.initial?.toString() ?? '');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double? get _value => double.tryParse(_c.text.trim().replaceAll(',', '.'));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Start km per week'),
      content: TextField(
        key: const Key('startKmField'),
        controller: _c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'Km in week 1',
          helperText: 'Empty = automatic',
        ),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('startKmSave'),
          onPressed: _c.text.trim().isEmpty || (_value != null && _value! > 0)
              ? () => Navigator.pop(context, _KmResult(_value))
              : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
