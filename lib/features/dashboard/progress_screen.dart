// Progress tab: the weigh-in entry and trend (Weight screen content) with the
// Dashboard charts below it. One scroll view, one app bar.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_features.dart';
import '../../core/day_key.dart';
import '../training/widgets/training_charts.dart';
import '../weight/weight_providers.dart';
import '../weight/weight_screen.dart';
import 'dashboard_screen.dart';

/// Weight on top, Dashboard charts below (left out while the Dashboard
/// feature is off; the weigh-in part always shows), then the training charts
/// (left out while Training is off or there is no training data). Pull down to refresh.
class ProgressScreen extends ConsumerWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = dayKeyOf(ref.read(clockProvider)());
    final hasToday =
        ref.watch(weighInsProvider).value?.containsKey(today) ?? false;
    final showCharts = ref.watch(featureEnabledProvider(AppFeature.dashboard));
    return Scaffold(
      appBar: AppBar(title: const Text('Progress')),
      floatingActionButton: WeighInButton(hasToday: hasToday),
      body: RefreshIndicator(
        onRefresh: () => DashboardScreen.refreshDashboard(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            const WeightScreen(embedded: true),
            if (showCharts) const DashboardScreen(embedded: true),
            const TrainingCharts(),
          ],
        ),
      ),
    );
  }
}
