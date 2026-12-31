// The regular training week: what is planned on each weekday, its JSON form
// and the non-blocking warnings. Plain Dart, no Flutter or DB imports.

import 'dart:convert';

import '../../core/day_key.dart';

/// Weekdays in display order, Sunday first. Values are DateTime.weekday.
const weekdaysSunFirst = [7, 1, 2, 3, 4, 5, 6];

const _dayNames = {
  1: 'Mon',
  2: 'Tue',
  3: 'Wed',
  4: 'Thu',
  5: 'Fri',
  6: 'Sat',
  7: 'Sun',
};

String weekdayShort(int weekday) => _dayNames[weekday]!;

enum WeekItemKind { rest, longRun, run2, lift }

/// One thing planned on a day. Lifts have an optional "HH:mm" time; runs
/// never do (a stored time on a run is ignored).
class WeekItem {
  const WeekItem(this.kind, {this.liftName, this.time});

  const WeekItem.rest() : this(WeekItemKind.rest);
  const WeekItem.longRun() : this(WeekItemKind.longRun);
  const WeekItem.run2() : this(WeekItemKind.run2);
  const WeekItem.lift(String name, {String? time})
    : this(WeekItemKind.lift, liftName: name, time: time);

  final WeekItemKind kind;

  /// Only for [WeekItemKind.lift].
  final String? liftName;
  final String? time;

  bool get isRun => kind == WeekItemKind.longRun || kind == WeekItemKind.run2;
  bool get isLift => kind == WeekItemKind.lift;

  String get label => switch (kind) {
    WeekItemKind.rest => 'Rest',
    WeekItemKind.longRun => 'Long run',
    WeekItemKind.run2 => 'Short run',
    WeekItemKind.lift => liftName ?? 'Lift',
  };

  WeekItem copyWith({String? time, bool clearTime = false}) => WeekItem(
    kind,
    liftName: liftName,
    time: clearTime ? null : (time ?? this.time),
  );

  Map<String, Object?> toJson() => {
    'k': switch (kind) {
      WeekItemKind.rest => 'rest',
      WeekItemKind.longRun => 'long',
      WeekItemKind.run2 => 'run2',
      WeekItemKind.lift => 'lift',
    },
    if (liftName != null) 'n': liftName,
    if (time != null && !isRun) 't': time,
  };

  static WeekItem? fromJson(Object? j) {
    if (j is! Map) return null;
    // Runs have no time: an old saved 't' on a run is dropped.
    final time = j['t'] is String ? j['t'] as String : null;
    switch (j['k']) {
      case 'rest':
        return const WeekItem.rest();
      case 'long':
        return const WeekItem.longRun();
      case 'run2':
        return const WeekItem.run2();
      case 'lift':
        final n = j['n'];
        if (n is! String || n.isEmpty) return null;
        return WeekItem.lift(n, time: time);
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is WeekItem &&
      other.kind == kind &&
      other.liftName == liftName &&
      other.time == time;

  @override
  int get hashCode => Object.hash(kind, liftName, time);

  @override
  String toString() => 'WeekItem($label${time == null ? '' : ' $time'})';
}

/// Seven days of items. A day with no entry (or only rest) is a rest day.
class RegularWeek {
  const RegularWeek(this.days);

  /// Keyed by DateTime.weekday (Mon = 1 .. Sun = 7).
  final Map<int, List<WeekItem>> days;

  /// The items on [weekday] without rest markers; empty on a rest day.
  List<WeekItem> itemsOn(int weekday) => [
    for (final i in days[weekday] ?? const <WeekItem>[])
      if (i.kind != WeekItemKind.rest) i,
  ];

  /// Same, but a rest day is one rest item (what the editor shows).
  List<WeekItem> rowsOn(int weekday) {
    final items = itemsOn(weekday);
    return items.isEmpty ? const [WeekItem.rest()] : items;
  }

  Map<String, Object?> toJson() => {
    for (final d in weekdaysSunFirst)
      '$d': [for (final i in rowsOn(d)) i.toJson()],
  };

  static RegularWeek? fromJson(Object? j) {
    if (j is! Map) return null;
    final days = <int, List<WeekItem>>{};
    for (final d in weekdaysSunFirst) {
      final raw = j['$d'];
      final items = <WeekItem>[];
      if (raw is List) {
        for (final r in raw) {
          final i = WeekItem.fromJson(r);
          if (i != null) items.add(i);
        }
      }
      days[d] = items;
    }
    return RegularWeek(days);
  }

  @override
  bool operator ==(Object other) {
    if (other is! RegularWeek) return false;
    for (final d in weekdaysSunFirst) {
      final a = rowsOn(d);
      final b = other.rowsOn(d);
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hashAll([for (final d in weekdaysSunFirst) ...rowsOn(d)]);
}

const defaultLiftNames = ['Legs', 'Shoulders + arms', 'Chest + back'];

/// Sun Legs, Mon Shoulders + arms, Tue Chest + back, Wed Long run,
/// Thu Shoulders + arms, Fri Short run, Sat Chest + back.
const defaultRegularWeek = RegularWeek({
  7: [WeekItem.lift('Legs')],
  1: [WeekItem.lift('Shoulders + arms')],
  2: [WeekItem.lift('Chest + back')],
  3: [WeekItem.longRun()],
  4: [WeekItem.lift('Shoulders + arms')],
  5: [WeekItem.run2()],
  6: [WeekItem.lift('Chest + back')],
});

/// A regular week that applies from [from] (a day key) until the next one.
class RegularWeekVersion {
  const RegularWeekVersion(this.from, this.week);
  final String from;
  final RegularWeek week;
}

/// Everything stored under `training.week`: the lift names and the regular
/// week as it changed over time, so a save applies from today and past weeks
/// keep the week they were planned with.
class RegularWeekHistory {
  const RegularWeekHistory({required this.lifts, required this.versions});

  /// Nothing saved yet: the default week, from the start of time.
  static const initial = RegularWeekHistory(
    lifts: defaultLiftNames,
    versions: [RegularWeekVersion('0000-00-00', defaultRegularWeek)],
  );

  final List<String> lifts;

  /// Oldest first.
  final List<RegularWeekVersion> versions;

  /// The week in force on [dayKey]; before the first version, the first.
  RegularWeek weekFor(String dayKey) {
    var found = versions.first.week;
    for (final v in versions) {
      if (v.from.compareTo(dayKey) <= 0) found = v.week;
    }
    return found;
  }

  /// A copy where [week] and [lifts] apply from [from]. Versions that start
  /// on or after [from] are replaced; earlier ones stay.
  RegularWeekHistory saved({
    required String from,
    required RegularWeek week,
    required List<String> lifts,
  }) {
    final kept = [
      for (final v in versions)
        if (v.from.compareTo(from) < 0) v,
    ];
    // If nothing earlier is left, keep the week in force before [from] as a
    // base so earlier days (before the first save) don't change meaning.
    if (kept.isEmpty) {
      kept.add(RegularWeekVersion('0000-00-00', weekFor('0000-00-00')));
    }
    return RegularWeekHistory(
      lifts: lifts,
      versions: [...kept, RegularWeekVersion(from, week)],
    );
  }

  String toJsonString() => jsonEncode({
    'v': 1,
    'lifts': lifts,
    'versions': [
      for (final v in versions) {'from': v.from, 'days': v.week.toJson()},
    ],
  });

  /// Falls back to [initial] on anything unreadable.
  static RegularWeekHistory parse(String? text) {
    if (text == null) return initial;
    try {
      final j = jsonDecode(text);
      if (j is! Map) return initial;
      final lifts = [
        for (final l in (j['lifts'] as List? ?? const []))
          if (l is String && l.trim().isNotEmpty) l,
      ];
      final versions = <RegularWeekVersion>[];
      for (final v in (j['versions'] as List? ?? const [])) {
        if (v is! Map || v['from'] is! String) continue;
        final w = RegularWeek.fromJson(v['days']);
        if (w != null) versions.add(RegularWeekVersion(v['from'] as String, w));
      }
      if (versions.isEmpty) return initial;
      versions.sort((a, b) => a.from.compareTo(b.from));
      return RegularWeekHistory(
        lifts: lifts.isEmpty ? defaultLiftNames : lifts,
        versions: versions,
      );
    } catch (_) {
      return initial;
    }
  }
}

enum PlanWarningKind { hardRunBeforeLegs, consecutiveRuns, noRestDay }

/// A heads-up that never blocks saving.
class PlanWarning {
  const PlanWarning(this.kind, this.message);
  final PlanWarningKind kind;
  final String message;

  @override
  String toString() => message;
}

bool _isLegs(WeekItem i) =>
    i.isLift && (i.liftName ?? '').toLowerCase().contains('leg');

/// Warnings for seven days of items, Sunday first. [wrap] treats Saturday and
/// the next Sunday as neighbours (right for a repeating regular week; off
/// for one real calendar week).
List<PlanWarning> weekWarnings(List<List<WeekItem>> days, {bool wrap = true}) {
  assert(days.length == 7);
  final out = <PlanWarning>[];
  String name(int i) => weekdayShort(weekdaysSunFirst[i]);
  final last = wrap ? 7 : 6;
  for (var i = 0; i < last; i++) {
    final a = days[i];
    final b = days[(i + 1) % 7];
    if (a.any((x) => x.isRun) && b.any(_isLegs)) {
      out.add(
        PlanWarning(
          PlanWarningKind.hardRunBeforeLegs,
          'A run on ${name(i)} is the day before legs on ${name((i + 1) % 7)}.',
        ),
      );
    }
    final consecutive =
        (a.any((x) => x.kind == WeekItemKind.longRun) &&
            b.any((x) => x.kind == WeekItemKind.run2)) ||
        (a.any((x) => x.kind == WeekItemKind.run2) &&
            b.any((x) => x.kind == WeekItemKind.longRun));
    if (consecutive) {
      out.add(
        PlanWarning(
          PlanWarningKind.consecutiveRuns,
          'Long run and short run are on consecutive days '
          '(${name(i)}, ${name((i + 1) % 7)}).',
        ),
      );
    }
  }
  final hasRest = days.any((d) => d.every((x) => x.kind == WeekItemKind.rest));
  if (!hasRest) {
    out.add(
      const PlanWarning(PlanWarningKind.noRestDay, 'There is no rest day.'),
    );
  }
  return out;
}

/// Warnings for a [RegularWeek].
List<PlanWarning> regularWeekWarnings(RegularWeek week) =>
    weekWarnings([for (final d in weekdaysSunFirst) week.itemsOn(d)]);

/// The Sunday that starts the week containing [dayKey].
String weekStartOf(String dayKey) {
  final weekday = startOfDay(dayKey).weekday; // Mon 1 .. Sun 7
  return addDays(dayKey, -(weekday % 7));
}
