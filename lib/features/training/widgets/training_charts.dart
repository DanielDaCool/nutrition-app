// The training charts at the bottom of Progress. Shown only while the
// Training feature is on; a section with no data to draw is left out.
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/app_features.dart';
import '../../../core/day_key.dart';
import '../../weight/widgets/weight_chart.dart' show shortDateLabel;
import '../chart_data.dart';
import '../training_chart_providers.dart';

const _zoneColors = [
  Color(0xFF90A4AE),
  Color(0xFF66BB6A),
  Color(0xFFFFCA28),
  Color(0xFFFF8A65),
  Color(0xFFE53935),
];

/// All training chart cards. Renders nothing when the feature is off or there
/// is no training data (friends without Strava).
class TrainingCharts extends ConsumerWidget {
  const TrainingCharts({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(featureEnabledProvider(AppFeature.training))) {
      return const SizedBox.shrink();
    }
    final data = ref.watch(trainingChartDataProvider);
    return data.when(
      loading: () => const SizedBox(
        height: 120,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              "Couldn't load the training charts.",
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: () => refreshTrainingCharts(ref),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
      data: (d) => d.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _cards(context, d),
              ),
            ),
    );
  }

  List<Widget> _cards(BuildContext context, TrainingChartData d) {
    final cards = <Widget>[];
    final weeks = d.weeks;

    final km = weeklyKm(d.runs, weeks);
    if (km.any((w) => w.value > 0)) {
      cards.add(
        _Card(
          key: const Key('kmChart'),
          title: 'Running per week',
          unit: 'km',
          child: _bars(context, km, color: _zoneColors[1], decimals: 1),
        ),
      );
    }

    final pace = easyRunPoints(d.runs);
    if (pace.length >= 2) {
      cards.add(
        _Card(
          key: const Key('paceChart'),
          title: 'Easy runs: pace and heart rate',
          unit: 'min/km',
          subtitle: 'Easy = mostly zones 1 and 2. Lower is faster.',
          child: _PaceChart(points: pace),
        ),
      );
    }

    final zones = weeklyZones(d.runs, weeks);
    if (zones.any((w) => w.seconds.any((s) => s > 0))) {
      cards.add(
        _Card(
          key: const Key('zonesChart'),
          title: 'Time in heart-rate zones',
          unit: 'hours',
          legend: [
            for (var i = 0; i < 5; i++) ('Zone ${i + 1}', _zoneColors[i]),
          ],
          child: _ZoneBars(zones: zones),
        ),
      );
    }

    final names = topExercises(d.sets);
    final orm = weeklyOneRepMax(d.sets, names);
    if (names.isNotEmpty && orm.values.any((l) => l.isNotEmpty)) {
      cards.add(
        _Card(
          key: const Key('ormChart'),
          title: 'Estimated 1-rep max',
          unit: 'kg',
          subtitle: 'Best set per week (Epley), your most-logged lifts.',
          legend: [
            for (var i = 0; i < names.length; i++)
              (names[i], _liftColors[i % _liftColors.length]),
          ],
          child: _OrmChart(weeks: weeks, series: orm, names: names),
        ),
      );
    }

    final volume = weeklyVolume(d.sets, weeks);
    if (volume.any((w) => w.value > 0)) {
      cards.add(
        _Card(
          key: const Key('volumeChart'),
          title: 'Lifting volume per week',
          unit: 'tonnes',
          child: _bars(
            context,
            [for (final w in volume) WeekValue(w.key, w.value / 1000)],
            color: Theme.of(context).colorScheme.primary,
            decimals: 1,
          ),
        ),
      );
    }

    final trials = timeTrials(d.runs);
    if (trials.isNotEmpty) {
      cards.add(
        _Card(
          key: const Key('trialChart'),
          title: '3 km time trial',
          unit: 'min:sec',
          subtitle: 'Runs of about 3 km. Lower is faster.',
          headline: formatMinSec(trials.last.value),
          child: _TrialChart(trials: trials),
        ),
      );
    }

    if (cards.isEmpty) return cards;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text('Training', style: Theme.of(context).textTheme.titleMedium),
      ),
      ...cards,
    ];
  }

  Widget _bars(
    BuildContext context,
    List<WeekValue> values, {
    required Color color,
    required int decimals,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final maxV = values.fold(0.0, (m, w) => math.max(m, w.value));
    final maxY = _niceMax(maxV);
    final every = math.max(1, (values.length / 6).ceil());
    return SizedBox(
      height: 180,
      child: BarChart(
        BarChartData(
          minY: 0,
          maxY: maxY,
          alignment: BarChartAlignment.spaceAround,
          borderData: FlBorderData(show: false),
          gridData: _grid(scheme, maxY / 4),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                '${shortDateLabel(values[group.x].key)}\n'
                '${rod.toY.toStringAsFixed(decimals)}',
                TextStyle(color: scheme.onInverseSurface, fontSize: 12),
              ),
            ),
          ),
          titlesData: _titles(
            context,
            yInterval: maxY / 4,
            yLabel: (v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1),
            xLabel: (v) {
              final i = v.round();
              if (i < 0 || i >= values.length || i % every != 0) return '';
              return shortDateLabel(values[i].key);
            },
          ),
          barGroups: [
            for (var i = 0; i < values.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: values[i].value,
                    color: color,
                    width: 6,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(4),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

const _liftColors = [Color(0xFF42A5F5), Color(0xFFAB47BC), Color(0xFFFFA726)];

class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.title,
    required this.unit,
    required this.child,
    this.subtitle,
    this.headline,
    this.legend,
  });

  final String title;
  final String unit;
  final String? subtitle;
  final String? headline;
  final List<(String, Color)>? legend;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$title ($unit)',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (headline != null) ...[
              const SizedBox(height: 4),
              Text(
                headline!,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 16),
            child,
            if (legend != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 16,
                children: [
                  for (final (label, color) in legend!)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(label, style: theme.textTheme.labelMedium),
                      ],
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ZoneBars extends StatelessWidget {
  const _ZoneBars({required this.zones});
  final List<WeekZones> zones;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hours = [
      for (final z in zones) [for (final s in z.seconds) s / 3600],
    ];
    final maxV = hours.fold(
      0.0,
      (m, h) => math.max(m, h.fold(0.0, (a, b) => a + b)),
    );
    final maxY = _niceMax(maxV);
    final every = math.max(1, (zones.length / 6).ceil());
    return SizedBox(
      height: 180,
      child: BarChart(
        BarChartData(
          minY: 0,
          maxY: maxY,
          alignment: BarChartAlignment.spaceAround,
          borderData: FlBorderData(show: false),
          gridData: _grid(scheme, maxY / 4),
          barTouchData: BarTouchData(enabled: false),
          titlesData: _titles(
            context,
            yInterval: maxY / 4,
            yLabel: (v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1),
            xLabel: (v) {
              final i = v.round();
              if (i < 0 || i >= zones.length || i % every != 0) return '';
              return shortDateLabel(zones[i].weekStart);
            },
          ),
          barGroups: [
            for (var i = 0; i < zones.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: hours[i].fold(0.0, (a, b) => a + b),
                    width: 6,
                    borderRadius: BorderRadius.zero,
                    rodStackItems: _stack(hours[i]),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  List<BarChartRodStackItem> _stack(List<double> h) {
    final items = <BarChartRodStackItem>[];
    var from = 0.0;
    for (var i = 0; i < 5; i++) {
      items.add(BarChartRodStackItem(from, from + h[i], _zoneColors[i]));
      from += h[i];
    }
    return items;
  }
}

class _PaceChart extends StatelessWidget {
  const _PaceChart({required this.points});
  final List<PacePoint> points;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = points.first.dayKey;
    final spots = [
      for (final p in points)
        FlSpot(daysBetweenD(first, p.dayKey), p.paceSecPerKm),
    ];
    final paces = [for (final p in points) p.paceSecPerKm];
    final minY = (paces.reduce(math.min) / 15).floor() * 15.0 - 15;
    final maxY = (paces.reduce(math.max) / 15).ceil() * 15.0 + 15;
    final maxX = math.max(1.0, spots.last.x);
    return SizedBox(
      height: 200,
      child: ScatterChart(
        ScatterChartData(
          minX: 0,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
          borderData: FlBorderData(show: false),
          gridData: _grid(scheme, (maxY - minY) / 4),
          scatterSpots: [
            for (var i = 0; i < spots.length; i++)
              ScatterSpot(
                spots[i].x,
                spots[i].y,
                dotPainter: FlDotCirclePainter(
                  radius: 5,
                  color: _hrColor(points[i].avgHeartRate, points),
                ),
              ),
          ],
          scatterTouchData: ScatterTouchData(
            touchTooltipData: ScatterTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              getTooltipItems: (spot) {
                final p =
                    points[spots.indexWhere(
                      (s) => s.x == spot.x && s.y == spot.y,
                    )];
                return ScatterTooltipItem(
                  '${shortDateLabel(p.dayKey)}\n'
                  '${formatMinSec(p.paceSecPerKm)}/km, '
                  '${p.avgHeartRate.round()} bpm',
                  textStyle: TextStyle(
                    color: scheme.onInverseSurface,
                    fontSize: 12,
                  ),
                );
              },
            ),
          ),
          titlesData: _titles(
            context,
            yInterval: (maxY - minY) / 4,
            yLabel: formatMinSec,
            xInterval: math.max(1, (maxX / 4).ceilToDouble()),
            xLabel: (v) => shortDateLabel(addDays(first, v.round())),
          ),
        ),
      ),
    );
  }

  /// Darker red for a higher heart rate relative to the shown runs.
  Color _hrColor(double hr, List<PacePoint> all) {
    final lo = all.map((p) => p.avgHeartRate).reduce(math.min);
    final hi = all.map((p) => p.avgHeartRate).reduce(math.max);
    final t = hi == lo ? 0.5 : (hr - lo) / (hi - lo);
    return Color.lerp(const Color(0xFF66BB6A), const Color(0xFFE53935), t)!;
  }
}

class _OrmChart extends StatelessWidget {
  const _OrmChart({
    required this.weeks,
    required this.series,
    required this.names,
  });
  final List<String> weeks;
  final Map<String, List<WeekValue>> series;
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final all = [for (final l in series.values) ...l.map((w) => w.value)];
    final minY = (all.reduce(math.min) / 5).floor() * 5.0 - 5;
    final maxY = (all.reduce(math.max) / 5).ceil() * 5.0 + 5;
    final every = math.max(1, (weeks.length / 6).ceil());
    return SizedBox(
      height: 200,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: (weeks.length - 1).toDouble().clamp(1, double.infinity),
          minY: minY,
          maxY: maxY,
          borderData: FlBorderData(show: false),
          gridData: _grid(scheme, (maxY - minY) / 4),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    '${shortDateLabel(weeks[s.x.round()])}\n'
                    '${s.y.toStringAsFixed(1)} kg',
                    TextStyle(color: scheme.onInverseSurface, fontSize: 12),
                  ),
              ],
            ),
          ),
          titlesData: _titles(
            context,
            yInterval: (maxY - minY) / 4,
            yLabel: (v) => v.round().toString(),
            xInterval: every.toDouble(),
            xLabel: (v) {
              final i = v.round();
              if (i < 0 || i >= weeks.length) return '';
              return shortDateLabel(weeks[i]);
            },
          ),
          lineBarsData: [
            for (var i = 0; i < names.length; i++)
              LineChartBarData(
                color: _liftColors[i % _liftColors.length],
                barWidth: 2.5,
                isCurved: false,
                dotData: const FlDotData(show: true),
                spots: [
                  for (final w in series[names[i]]!)
                    FlSpot(weeks.indexOf(w.key).toDouble(), w.value),
                ].where((s) => s.x >= 0).toList(),
              ),
          ],
        ),
      ),
    );
  }
}

class _TrialChart extends StatelessWidget {
  const _TrialChart({required this.trials});
  final List<WeekValue> trials;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = trials.first.key;
    final spots = [
      for (final t in trials) FlSpot(daysBetweenD(first, t.key), t.value),
    ];
    final vals = [for (final t in trials) t.value];
    final minY = (vals.reduce(math.min) / 15).floor() * 15.0 - 15;
    final maxY = (vals.reduce(math.max) / 15).ceil() * 15.0 + 15;
    final maxX = math.max(1.0, spots.last.x);
    return SizedBox(
      height: 180,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
          borderData: FlBorderData(show: false),
          gridData: _grid(scheme, (maxY - minY) / 4),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              getTooltipItems: (touched) => [
                for (final s in touched)
                  LineTooltipItem(
                    '${shortDateLabel(addDays(first, s.x.round()))}\n'
                    '${formatMinSec(s.y)}',
                    TextStyle(color: scheme.onInverseSurface, fontSize: 12),
                  ),
              ],
            ),
          ),
          titlesData: _titles(
            context,
            yInterval: (maxY - minY) / 4,
            yLabel: formatMinSec,
            xInterval: math.max(1, (maxX / 4).ceilToDouble()),
            xLabel: (v) => shortDateLabel(addDays(first, v.round())),
          ),
          lineBarsData: [
            LineChartBarData(
              color: scheme.primary,
              barWidth: 2.5,
              isCurved: false,
              dotData: const FlDotData(show: true),
              spots: spots,
            ),
          ],
        ),
      ),
    );
  }
}

FlGridData _grid(ColorScheme scheme, double interval) => FlGridData(
  drawVerticalLine: false,
  horizontalInterval: interval > 0 ? interval : null,
  getDrawingHorizontalLine: (_) => FlLine(
    color: scheme.outlineVariant.withValues(alpha: 0.6),
    strokeWidth: 1,
    dashArray: [4, 4],
  ),
);

FlTitlesData _titles(
  BuildContext context, {
  required double yInterval,
  required String Function(double) yLabel,
  required String Function(double) xLabel,
  double? xInterval,
}) {
  final style = Theme.of(context).textTheme.labelMedium
      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
  Widget label(String t, TitleMeta meta) => SideTitleWidget(
    meta: meta,
    child: Text(t, style: style, maxLines: 1, softWrap: false),
  );
  return FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 44,
        interval: yInterval > 0 ? yInterval : null,
        getTitlesWidget: (v, meta) => label(yLabel(v), meta),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 24,
        interval: xInterval,
        maxIncluded: false,
        getTitlesWidget: (v, meta) => label(xLabel(v), meta),
      ),
    ),
  );
}

double _niceMax(double v) {
  if (v <= 0) return 4;
  final magnitude = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  for (final m in [1.0, 2.0, 2.5, 4.0, 5.0, 8.0, 10.0]) {
    if (m * magnitude >= v) return m * magnitude;
  }
  return 10 * magnitude;
}

double daysBetweenD(String a, String b) => daysBetween(a, b).toDouble();
