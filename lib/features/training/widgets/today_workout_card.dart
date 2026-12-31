// The Today tab's workout card: today's planned sessions with a done check.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/app_features.dart';
import '../pace_logic.dart';
import '../plan_logic.dart';
import '../plan_providers.dart';
import 'session_checkbox.dart';

/// Shows today's sessions. Nothing while the feature is off, on any day but
/// today, on a rest day, outside the plan dates, or while the plan loads.
class TodayWorkoutCard extends ConsumerWidget {
  const TodayWorkoutCard({super.key, required this.dayKey});

  final String dayKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(featureEnabledProvider(AppFeature.training))) {
      return const SizedBox.shrink();
    }
    final view = ref.watch(trainingViewProvider).value;
    if (view == null || view.today != dayKey) return const SizedBox.shrink();
    final sessions = [
      for (final d in view.week.days)
        if (d.dayKey == dayKey) ...d.sessions,
    ];
    if (sessions.isEmpty) return const SizedBox.shrink();
    final pace = ref.watch(easyPaceProvider);
    final theme = Theme.of(context);
    return Card(
      key: const Key('todayWorkoutCard'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Today\'s training', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            for (final s in sessions)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      view.isDone(s)
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      key: Key(view.isDone(s) ? 'sessionDone' : 'sessionTodo'),
                      size: 20,
                      color: view.isDone(s) ? Colors.green : null,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_line(s, pace))),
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

String _line(PlannedSession s, EasyPace pace) {
  final b = StringBuffer(s.heading);
  if (s.item.time != null) b.write(' at ${s.item.time}');
  final paceLine = paceLineFor(s, pace);
  if (paceLine != null) {
    b.write('\n$paceLine');
  } else if (s.run != null) {
    b.write('\n${s.run!.description}');
  }
  return b.toString();
}
