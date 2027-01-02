// Training tab: phase and week, the week view (planned vs done), next
// sessions and the last activities. Tap a session to move, skip or swap it.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/day_key.dart';
import '../../data/db/database.dart';
import 'edit_week_screen.dart';
import 'pace_logic.dart';
import 'plan_logic.dart';
import 'plan_providers.dart';
import 'training_kinds.dart';
import 'widgets/session_checkbox.dart';

String _dayLabel(String dayKey) =>
    DateFormat('EEE d MMM').format(startOfDay(dayKey));

String _sessionLine(PlannedSession s, EasyPace pace) {
  final r = s.run;
  final b = StringBuffer(s.heading);
  if (s.item.time != null) b.write(' ${s.item.time}');
  final paceLine = paceLineFor(s, pace);
  if (paceLine != null) {
    b.write('\n$paceLine');
  } else if (r != null) {
    b.write('\n${r.description}');
  }
  return b.toString();
}

/// Training tab.
class TrainingScreen extends ConsumerWidget {
  const TrainingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(trainingViewProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Training'),
        actions: [
          IconButton(
            key: const Key('editWeekButton'),
            tooltip: 'Edit week',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const EditWeekScreen()),
            ),
          ),
        ],
      ),
      body: view.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load the plan: $e')),
        data: (v) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _Header(view: v),
            const SizedBox(height: 12),
            _WeekCard(view: v),
            const SizedBox(height: 12),
            _UpcomingCard(view: v),
            const SizedBox(height: 12),
            const _RecentCard(),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.view});
  final TrainingView view;

  @override
  Widget build(BuildContext context) {
    final w = view.week;
    final theme = Theme.of(context);
    final String title;
    if (w.weekNumber < 1) {
      title = 'Plan starts ${_dayLabel(view.config.startDayKey)}';
    } else if (!w.inPlan) {
      title = 'Plan finished';
    } else {
      title = 'Week ${w.weekNumber} of ${w.numWeeks} · ${w.phase.label}';
    }
    final target = w.targetKm;
    final done = view.doneKm;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              key: const Key('trainingTitle'),
              style: theme.textTheme.titleLarge,
            ),
            if (w.inPlan) ...[
              const SizedBox(height: 8),
              Text(
                'Running: ${done.toStringAsFixed(1)} of '
                '${target.toStringAsFixed(1)} km',
                key: const Key('weekKm'),
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: target <= 0 ? 0 : (done / target).clamp(0, 1).toDouble(),
              ),
            ],
            for (final warning in view.newWarnings)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_outlined,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(child: Text(warning.message)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WeekCard extends ConsumerWidget {
  const _WeekCard({required this.view});
  final TrainingView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          key: const Key('weekView'),
          children: [
            for (final day in view.week.days) ...[
              _DayRow(
                day: day,
                isToday: day.dayKey == view.today,
                view: view,
                pace: ref.watch(easyPaceProvider),
                onTap: (s) => _sessionActions(context, ref, view, s),
                onUndo: (s) =>
                    ref.read(trainingPlanActionsProvider).undo(s.plannedDayKey),
                onCheck: (s) =>
                    ref.read(trainingPlanActionsProvider).toggleDone(s, view),
              ),
            ],
            if (!view.week.inPlan)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Nothing planned this week.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.day,
    required this.isToday,
    required this.view,
    required this.pace,
    required this.onTap,
    required this.onUndo,
    required this.onCheck,
  });

  final DayPlan day;
  final bool isToday;
  final TrainingView view;
  final EasyPace pace;
  final void Function(PlannedSession) onTap;
  final void Function(PlannedSession) onUndo;
  final void Function(PlannedSession) onCheck;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final past = day.dayKey.compareTo(view.today) < 0;
    return Container(
      key: Key('day-${day.dayKey}'),
      color: isToday ? theme.colorScheme.primaryContainer.withAlpha(90) : null,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              _dayLabel(day.dayKey),
              style: theme.textTheme.labelLarge,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (day.sessions.isEmpty && day.skipped.isEmpty)
                  Text('Rest', style: theme.textTheme.bodyMedium),
                for (final s in day.sessions)
                  InkWell(
                    key: Key('session-${s.id}'),
                    // A missed session of a past day can still be moved or skipped.
                    onTap: past && view.isDone(s) ? null : () => onTap(s),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            view.isDone(s)
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            key: Key(
                              view.isDone(s) ? 'sessionDone' : 'sessionTodo',
                            ),
                            size: 20,
                            color: view.isDone(s)
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outline,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _sessionLine(s, pace) +
                                  (s.moved
                                      ? '\nmoved from '
                                            '${_dayLabel(s.plannedDayKey)}'
                                      : ''),
                            ),
                          ),
                          SessionCheckbox(
                            session: s,
                            checked: view.isDone(s),
                            onChanged: () => onCheck(s),
                          ),
                        ],
                      ),
                    ),
                  ),
                for (final s in day.skipped)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Skipped: ${s.heading}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      ),
                      TextButton(
                        key: Key('undo-${s.id}'),
                        onPressed: () => onUndo(s),
                        child: const Text('Undo'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _sessionActions(
  BuildContext context,
  WidgetRef ref,
  TrainingView view,
  PlannedSession s,
) async {
  final actions = ref.read(trainingPlanActionsProvider);
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (_) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(s.heading),
            subtitle: Text('Applies to ${_dayLabel(s.plannedDayKey)}'),
          ),
          ListTile(
            key: const Key('actionMove'),
            leading: const Icon(Icons.event_repeat),
            title: const Text('Move to another day'),
            onTap: () => Navigator.pop(context, 'move'),
          ),
          if (s.dayKey.compareTo(view.today) >= 0)
            ListTile(
              key: const Key('actionSwap'),
              leading: const Icon(Icons.swap_horiz),
              title: const Text('Swap with another day'),
              onTap: () => Navigator.pop(context, 'swap'),
            ),
          ListTile(
            key: const Key('actionSkip'),
            leading: const Icon(Icons.skip_next_outlined),
            title: const Text('Skip'),
            onTap: () => Navigator.pop(context, 'skip'),
          ),
          if (s.moved)
            ListTile(
              key: const Key('actionUndo'),
              leading: const Icon(Icons.undo),
              title: const Text('Put it back'),
              onTap: () => Navigator.pop(context, 'undo'),
            ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'skip':
      await actions.skip(s.plannedDayKey);
    case 'undo':
      await actions.undo(s.plannedDayKey);
    case 'move' || 'swap':
      // Swap stays inside this week; a session can move to any day from
      // today to the end of the plan.
      final lastDay = choice == 'move'
          ? view.config.endDayKey
          : view.week.days.last.dayKey;
      final targets = [
        for (var d = view.today; d.compareTo(lastDay) <= 0; d = addDays(d, 1))
          if (d != s.dayKey) d,
      ];
      final to = await showDialog<String>(
        context: context,
        builder: (_) => SimpleDialog(
          title: Text(choice == 'move' ? 'Move to' : 'Swap with'),
          children: [
            for (final d in targets)
              SimpleDialogOption(
                key: Key('target-$d'),
                onPressed: () => Navigator.pop(context, d),
                child: Text(_dayLabel(d)),
              ),
          ],
        ),
      );
      if (to == null) return;
      if (choice == 'move') {
        await actions.move(s.plannedDayKey, to);
      } else {
        await actions.swap(s.plannedDayKey, to);
      }
  }
}

class _UpcomingCard extends ConsumerWidget {
  const _UpcomingCard({required this.view});
  final TrainingView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pace = ref.watch(easyPaceProvider);
    final next = view.upcoming.take(3).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          key: const Key('nextSessions'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Next sessions',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (next.isEmpty) const Text('Nothing coming up.'),
            for (final s in next)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          '${_dayLabel(s.dayKey)}: ${s.heading}'
                          '${s.item.time == null ? '' : ' at ${s.item.time}'}'
                          '${paceLineFor(s, pace) == null ? '' : '\n${paceLineFor(s, pace)}'}',
                        ),
                      ),
                    ),
                    SessionCheckbox(
                      session: s,
                      checked: view.isDone(s),
                      onChanged: () => ref
                          .read(trainingPlanActionsProvider)
                          .toggleDone(s, view),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecentCard extends ConsumerWidget {
  const _RecentCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent =
        ref.watch(recentTrainingActivitiesProvider).value ?? const [];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          key: const Key('lastActivities'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Last activities',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (recent.isEmpty)
              const Text('None yet. Connect Strava in Settings to see them.'),
            for (final a in recent) _activityLine(a),
          ],
        ),
      ),
    );
  }

  Widget _activityLine(TrainingActivity a) {
    final km = a.distanceKm;
    final mins = (a.movingSeconds / 60).round();
    final isRun = a.kind == TrainingActivityKind.run.index;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text(
        '${_dayLabel(a.dayKey)}: ${a.name} · '
        '${isRun && km != null ? '${km.toStringAsFixed(1)} km, ' : ''}'
        '$mins min',
      ),
    );
  }
}
