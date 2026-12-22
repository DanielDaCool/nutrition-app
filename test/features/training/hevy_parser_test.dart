import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/training/hevy_parser.dart';

// SAMPLE 1 (Legs)
const sample1 = '''Logged with hevyapp.com

Calf Extension (Machine)
Set 1: 90 kg x 7
Set 2: 90 kg x 5

Lying Leg Curl (Machine)
Set 1: 55 kg x 7
Set 2: 55 kg x 5

Leg Extension (Machine)
Set 1: 112.5 kg x 6
Set 2: 11.5 kg x 4

Crunch (Machine)
Set 1: 45 kg x 5
Set 2: 40 kg x 6

Back Extension (Weighted Hyperextension)
Set 1: 20 kg x 9
Set 2: 20 kg x 6
''';

// SAMPLE 2 (SHARMS)
const sample2 = '''Logged with hevyapp.com

Single Arm Triceps Pushdown (Cable)
Set 1: 22.5 kg x 5
Set 2: 20 kg x 7

Reverse Curl (Cable)
Set 1: 25 kg x 8
Set 2: 25 kg x 5

Lateral Raise (Cable)
Set 1: 12.5 kg x 5
Set 2: 10 kg x 7

Single Arm Preacher
Set 1: 22.5 kg x 8
Set 2: 22.5 kg x 5

Triceps Extension (Barbell)
Set 1: 33 kg x 7
Set 2: 33 kg x 5
''';

void main() {
  test('sample 1 (legs) parses all exercises and sets', () {
    final w = parseHevyDescription(sample1)!;
    expect(w.exercises.map((e) => e.name), [
      'Calf Extension (Machine)',
      'Lying Leg Curl (Machine)',
      'Leg Extension (Machine)',
      'Crunch (Machine)',
      'Back Extension (Weighted Hyperextension)',
    ]);
    expect(w.exercises.every((e) => e.sets.length == 2), isTrue);
    final ext = w.exercises[2];
    expect(ext.sets[0].weightKg, 112.5);
    expect(ext.sets[0].reps, 6);
    // the 11.5 kg set is kept as written
    expect(ext.sets[1].weightKg, 11.5);
    expect(ext.sets[1].reps, 4);
    expect(
      w.volumeKg,
      closeTo(
        90 * 12 + 55 * 12 + 112.5 * 6 + 11.5 * 4 + 45 * 5 + 40 * 6 + 20 * 15,
        1e-9,
      ),
    );
  });

  test('sample 2 (sharms) parses', () {
    final w = parseHevyDescription(sample2)!;
    expect(w.exercises.length, 5);
    expect(w.exercises.first.name, 'Single Arm Triceps Pushdown (Cable)');
    expect(w.exercises.last.sets[0].weightKg, 33);
    expect(w.exercises.last.sets[1].reps, 5);
  });

  test('epley one rep max and volume', () {
    const s = ParsedSet(weightKg: 90, reps: 6);
    expect(s.estimatedOneRepMaxKg, closeTo(108, 1e-9));
    expect(s.volumeKg, 540);
    expect(const ParsedSet(weightKg: 100, reps: 1).estimatedOneRepMaxKg, 100);
    final e = parseHevyDescription(sample1)!.exercises.first;
    expect(e.bestOneRepMaxKg, closeTo(90 * (1 + 7 / 30), 1e-9));
  });

  test('lb units convert to kg', () {
    final w = parseHevyDescription(
      'Logged with hevyapp.com\n\nBench Press (Barbell)\nSet 1: 135 lbs x 5',
    )!;
    expect(w.exercises.single.sets.single.weightKg, closeTo(61.234, 1e-3));
    expect(w.exercises.single.sets.single.reps, 5);
  });

  test('unreadable line is skipped and the rest kept', () {
    final w = parseHevyDescription(
      'Logged with hevyapp.com\n\nSquat\nSet 1: 100 kg x 5\n'
      'Set 2: bodyweight x ?\nSet 3: 100 kg x 3\n\nCurl\nSet 1: 10 kg x 10',
    )!;
    expect(w.exercises.length, 2);
    expect(w.exercises[0].sets.length, 2);
    expect(w.exercises[1].name, 'Curl');
  });

  test('empty description is not hevy, marker-only has no exercises', () {
    expect(parseHevyDescription(''), isNull);
    expect(parseHevyDescription(null), isNull);
    expect(parseHevyDescription('Logged with hevyapp.com')!.exercises, isEmpty);
  });

  test('non-hevy description returns null', () {
    expect(parseHevyDescription('Easy morning run, felt great'), isNull);
  });
}
