// The checkbox on a planned session: shows whether it is done (by a synced
// workout or by hand) and flips on tap.

import 'package:flutter/material.dart';

import '../plan_logic.dart';

class SessionCheckbox extends StatelessWidget {
  const SessionCheckbox({
    super.key,
    required this.session,
    required this.checked,
    required this.onChanged,
  });

  final PlannedSession session;
  final bool checked;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Checkbox(
      key: Key('sessionCheck|${session.id}'),
      value: checked,
      visualDensity: VisualDensity.compact,
      onChanged: (_) => onChanged(),
    );
  }
}
