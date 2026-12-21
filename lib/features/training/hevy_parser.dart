// Parses the workout text Hevy writes into a Strava activity description.
// Pure Dart: no Flutter or database imports.

/// One set: weight in kg and a rep count.
class ParsedSet {
  const ParsedSet({required this.weightKg, required this.reps});

  final double weightKg;
  final int reps;

  /// Epley estimate: w * (1 + reps / 30). A single rep is the weight itself.
  double get estimatedOneRepMaxKg =>
      reps <= 1 ? weightKg : weightKg * (1 + reps / 30);

  double get volumeKg => weightKg * reps;
}

class ParsedExercise {
  const ParsedExercise({required this.name, required this.sets});

  final String name;
  final List<ParsedSet> sets;

  double get volumeKg => sets.fold(0.0, (sum, s) => sum + s.volumeKg);

  double get bestOneRepMaxKg => sets.fold(
    0.0,
    (best, s) => s.estimatedOneRepMaxKg > best ? s.estimatedOneRepMaxKg : best,
  );
}

class ParsedWorkout {
  const ParsedWorkout({required this.exercises});

  final List<ParsedExercise> exercises;

  double get volumeKg => exercises.fold(0.0, (sum, e) => sum + e.volumeKg);
}

const _lbToKg = 0.45359237;

final _setLine = RegExp(
  r'^Set\s+\d+\s*:\s*([0-9]+(?:[.,][0-9]+)?)\s*(kg|lbs?)\s*[x×]\s*([0-9]+)\s*$',
  caseSensitive: false,
);
final _hevyMarker = RegExp(r'hevyapp\.com', caseSensitive: false);

/// Returns null when [description] isn't from Hevy (no "hevyapp.com" marker),
/// otherwise the exercises found. Lines that can't be read are skipped and
/// exercises left with no sets are dropped. An empty Hevy description gives
/// a workout with no exercises.
ParsedWorkout? parseHevyDescription(String? description) {
  if (description == null || !_hevyMarker.hasMatch(description)) return null;

  final exercises = <ParsedExercise>[];
  String? name;
  var sets = <ParsedSet>[];

  void flush() {
    if (name != null && sets.isNotEmpty) {
      exercises.add(ParsedExercise(name: name!, sets: sets));
    }
    sets = <ParsedSet>[];
  }

  for (final raw in description.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty || _hevyMarker.hasMatch(line)) continue;
    final m = _setLine.firstMatch(line);
    if (m != null) {
      var weight = double.parse(m.group(1)!.replaceAll(',', '.'));
      if (m.group(2)!.toLowerCase().startsWith('lb')) weight *= _lbToKg;
      sets.add(ParsedSet(weightKg: weight, reps: int.parse(m.group(3)!)));
    } else if (line.toLowerCase().startsWith('set ')) {
      continue; // an unreadable set line: skip it, keep the rest
    } else {
      flush();
      name = line;
    }
  }
  flush();
  return ParsedWorkout(exercises: exercises);
}
