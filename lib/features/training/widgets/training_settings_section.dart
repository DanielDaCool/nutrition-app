// Settings -> Training: the Strava row (set up, connect, sync, disconnect).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/providers.dart';
import '../../../core/app_features.dart';
import '../strava/strava_connection.dart';

/// The Training section of Settings. Shows nothing while the feature is off.
class TrainingSettingsSection extends ConsumerWidget {
  const TrainingSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(featureEnabledProvider(AppFeature.training))) {
      return const SizedBox.shrink();
    }
    return const Column(
      key: Key('trainingSettingsSection'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text('Training', style: TextStyle(fontSize: 16)),
        ),
        StravaTile(),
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
