// Edit the regular week: one row per day, a dropdown for what is planned,
// a time for run days (optional for lifts), and the list of lift names.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/day_key.dart';
import 'plan_logic.dart';
import 'plan_providers.dart';
import 'plan_repository.dart';

const _fullDayNames = {
  1: 'Monday',
  2: 'Tuesday',
  3: 'Wednesday',
  4: 'Thursday',
  5: 'Friday',
  6: 'Saturday',
  7: 'Sunday',
};

String _optionId(WeekItem i) => switch (i.kind) {
  WeekItemKind.rest => 'rest',
  WeekItemKind.longRun => 'long',
  WeekItemKind.run2 => 'run2',
  WeekItemKind.lift => 'lift:${i.liftName}',
};

class EditWeekScreen extends ConsumerStatefulWidget {
  const EditWeekScreen({super.key});

  @override
  ConsumerState<EditWeekScreen> createState() => _EditWeekScreenState();
}

class _EditWeekScreenState extends ConsumerState<EditWeekScreen> {
  final Map<int, List<WeekItem>> _days = {};
  bool _loaded = false;
  List<String> _lifts = [];
  bool _saving = false;

  void _init(TrainingSettings s) {
    final today = dayKeyOf(ref.read(clockProvider)());
    final week = s.week.weekFor(today);
    _days.addAll({
      for (final d in weekdaysSunFirst) d: [...week.rowsOn(d)],
    });
    _loaded = true;
    _lifts = [...s.week.lifts];
    for (final items in _days.values) {
      for (final i in items) {
        if (i.isLift && !_lifts.contains(i.liftName)) _lifts.add(i.liftName!);
      }
    }
  }

  RegularWeek get _week => RegularWeek(_days);

  WeekItem _fromOption(String id, WeekItem? old) {
    final time = old?.time;
    switch (id) {
      case 'long':
        return WeekItem.longRun(time: time ?? '18:30');
      case 'run2':
        return WeekItem.run2(time: time ?? '17:30');
      case 'rest':
        return const WeekItem.rest();
      default:
        return WeekItem.lift(id.substring(5), time: time);
    }
  }

  void _select(int day, int index, String id) {
    setState(() {
      if (id == 'rest') {
        _days[day] = [const WeekItem.rest()];
      } else {
        _days[day]![index] = _fromOption(id, _days[day]![index]);
      }
    });
  }

  Future<void> _pickTime(int day, int index) async {
    final item = _days[day]![index];
    final parts =
        (item.time ?? (item.kind == WeekItemKind.run2 ? '17:30' : '18:30'))
            .split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
      ),
    );
    if (picked == null) return;
    final hh = picked.hour.toString().padLeft(2, '0');
    final mm = picked.minute.toString().padLeft(2, '0');
    setState(() => _days[day]![index] = item.copyWith(time: '$hh:$mm'));
  }

  void _addItem(int day) {
    setState(() {
      final used = {for (final i in _days[day]!) _optionId(i)};
      final options = [
        'long',
        'run2',
        for (final l in _lifts) 'lift:$l',
      ].where((o) => !used.contains(o));
      final id = options.isEmpty ? 'run2' : options.first;
      _days[day]!.add(_fromOption(id, null));
    });
  }

  void _removeItem(int day, int index) {
    setState(() {
      _days[day]!.removeAt(index);
      if (_days[day]!.isEmpty) _days[day] = [const WeekItem.rest()];
    });
  }

  Future<String?> _askName(String title, [String initial = '']) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const Key('liftNameField'),
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('liftNameOk'),
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _addLift() async {
    final name = await _askName('New lift name');
    if (name == null || name.isEmpty || _lifts.contains(name)) return;
    setState(() => _lifts.add(name));
  }

  Future<void> _renameLift(String old) async {
    final name = await _askName('Rename lift', old);
    if (name == null || name.isEmpty || name == old || _lifts.contains(name)) {
      return;
    }
    setState(() {
      _lifts[_lifts.indexOf(old)] = name;
      for (final d in weekdaysSunFirst) {
        _days[d] = [
          for (final i in _days[d]!)
            i.isLift && i.liftName == old
                ? WeekItem.lift(name, time: i.time)
                : i,
        ];
      }
    });
  }

  void _deleteLift(String name) {
    setState(() {
      _lifts.remove(name);
      for (final d in weekdaysSunFirst) {
        final kept = [
          for (final i in _days[d]!)
            if (!(i.isLift && i.liftName == name)) i,
        ];
        _days[d] = kept.isEmpty ? [const WeekItem.rest()] : kept;
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref
          .read(trainingPlanActionsProvider)
          .saveRegularWeek(_week, _lifts);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Message when Long run or Run 2 sits on more than one day, else null.
  String? get _duplicateError {
    for (final (kind, name) in [
      (WeekItemKind.longRun, 'Long run'),
      (WeekItemKind.run2, 'Run 2'),
    ]) {
      final days = [
        for (final d in weekdaysSunFirst)
          if (_days[d]!.any((i) => i.kind == kind)) d,
      ];
      if (days.length > 1) return '$name can only be on one day';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(trainingSettingsProvider);
    if (!_loaded) {
      final s = settings.value;
      if (s == null) {
        return Scaffold(
          appBar: AppBar(title: const Text('Edit week')),
          body: settings.hasError
              ? Center(child: Text('${settings.error}'))
              : const Center(child: CircularProgressIndicator()),
        );
      }
      _init(s);
    }
    final theme = Theme.of(context);
    final warnings = regularWeekWarnings(_week);
    final duplicateError = _duplicateError;
    return Scaffold(
      appBar: AppBar(title: const Text('Edit week')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Saving applies from today. Past weeks stay as they were.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          for (final d in weekdaysSunFirst) _dayRow(d, theme),
          if (warnings.isNotEmpty)
            Card(
              key: const Key('editWarnings'),
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final w in warnings)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(w.message),
                      ),
                    const SizedBox(height: 4),
                    const Text('You can still save.'),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          Text('Lift names', style: theme.textTheme.titleMedium),
          for (final l in _lifts)
            ListTile(
              key: Key('lift-$l'),
              contentPadding: EdgeInsets.zero,
              title: Text(l),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: Key('rename-$l'),
                    tooltip: 'Rename',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _renameLift(l),
                  ),
                  IconButton(
                    key: Key('delete-$l'),
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _deleteLift(l),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('addLift'),
              onPressed: _addLift,
              icon: const Icon(Icons.add),
              label: const Text('Add lift name'),
            ),
          ),
          if (duplicateError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                duplicateError,
                key: const Key('duplicateError'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('saveWeek'),
            onPressed: _saving || duplicateError != null ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Widget _dayRow(int day, ThemeData theme) {
    final items = _days[day]!;
    final isRest = items.length == 1 && items.first.kind == WeekItemKind.rest;
    final options = <DropdownMenuItem<String>>[
      const DropdownMenuItem(value: 'rest', child: Text('Rest')),
      const DropdownMenuItem(value: 'long', child: Text('Long run')),
      const DropdownMenuItem(value: 'run2', child: Text('Run 2')),
      for (final l in _lifts)
        DropdownMenuItem(value: 'lift:$l', child: Text(l)),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 48,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                weekdayShort(day),
                semanticsLabel: _fullDayNames[day],
                style: theme.textTheme.labelLarge,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < items.length; i++)
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButton<String>(
                          key: Key('dropdown-$day-$i'),
                          isExpanded: true,
                          value: _optionId(items[i]),
                          items: options,
                          onChanged: (v) {
                            if (v != null) _select(day, i, v);
                          },
                        ),
                      ),
                      if (!isRest)
                        TextButton(
                          key: Key('time-$day-$i'),
                          onPressed: () => _pickTime(day, i),
                          child: Text(items[i].time ?? 'Add time'),
                        ),
                      if (!isRest && items[i].isLift && items[i].time != null)
                        IconButton(
                          key: Key('clearTime-$day-$i'),
                          tooltip: 'Remove time',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(
                            () => _days[day]![i] = items[i].copyWith(
                              clearTime: true,
                            ),
                          ),
                        ),
                      if (!isRest && items.length > 1)
                        IconButton(
                          key: Key('remove-$day-$i'),
                          tooltip: 'Remove',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () => _removeItem(day, i),
                        ),
                    ],
                  ),
                if (!isRest && items.length < 3)
                  TextButton(
                    key: Key('addItem-$day'),
                    onPressed: () => _addItem(day),
                    child: const Text('Add another on this day'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
