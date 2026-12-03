import 'package:nutrition_app/features/food/describe/food_matcher.dart';
import 'package:nutrition_app/features/food/describe/describe_memory.dart';
import 'package:nutrition_app/features/food/describe/describe_engine.dart';
import 'package:nutrition_app/features/food/describe/builtin_foods.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/food/describe/meal_text_parser.dart';

typedef _P = (double quantity, MeasureUnit? unit, String food);

const _tbsp = MeasureUnit.tablespoon;
const _tsp = MeasureUnit.teaspoon;
const _g = MeasureUnit.gram;
const _pc = MeasureUnit.piece;
const _cup = MeasureUnit.cup;

void main() {
  // text -> expected phrases (quantity, unit, food words)
  final cases = <String, List<_P>>{
    '5 spoons of cottage cheese 5%': [(5, _tbsp, 'cottage cheese 5%')],
    '2 eggs and a slice of bread with hummus': [
      (2, _pc, 'eggs'),
      (1, MeasureUnit.slice, 'bread'),
      (1, null, 'hummus'),
    ],
    'chicken breast 200g, 1 cup rice': [
      (200, _g, 'chicken breast'),
      (1, _cup, 'rice'),
    ],
    'rice 1 cup': [(1, _cup, 'rice')],
    'chicken breast 200 g': [(200, _g, 'chicken breast')],
    '200gr chicken': [(200, _g, 'chicken')],
    '0.5kg yogurt': [(0.5, MeasureUnit.kilogram, 'yogurt')],
    '250ml milk 3%': [(250, MeasureUnit.milliliter, 'milk 3%')],
    '1/2 avocado': [(0.5, _pc, 'avocado')],
    '1 1/2 cups of milk': [(1.5, _cup, 'milk')],
    '½ avocado': [(0.5, _pc, 'avocado')],
    '1½ pita': [(1.5, _pc, 'pita')],
    '¾ cup oats': [(0.75, _cup, 'oats')],
    'half an avocado': [(0.5, _pc, 'avocado')],
    'half a pita': [(0.5, _pc, 'pita')],
    'a couple of eggs': [(2, _pc, 'eggs')],
    'a few dates': [(3, _pc, 'dates')],
    'a quarter of a pizza': [(0.25, _pc, 'pizza')],
    'one and a half cups oats': [(1.5, _cup, 'oats')],
    'three slices of bread': [(3, MeasureUnit.slice, 'bread')],
    'a banana': [(1, _pc, 'banana')],
    'an apple': [(1, _pc, 'apple')],
    'egg x2': [(2, _pc, 'egg')],
    '2x eggs': [(2, _pc, 'eggs')],
    '1,5 cups rice': [(1.5, _cup, 'rice')],
    '1.5 cups rice': [(1.5, _cup, 'rice')],
    'eggs 2': [(2, _pc, 'eggs')],
    'rice 150': [(150, _g, 'rice')],
    'cottage 5 %': [(1, null, 'cottage 5%')],
    'cottage 5 percent': [(1, null, 'cottage 5%')],
    'some rice': [(1, null, 'rice')],
    'i had 2 eggs': [(2, _pc, 'eggs')],
    'about 200g chicken': [(200, _g, 'chicken')],
    'a bit of tahini': [(1, null, 'tahini')],
    'a cup of coffee': [(1, _cup, 'coffee')],
    'glass of milk': [(1, MeasureUnit.glass, 'milk')],
    '2 big spoons of hummus + 3 small spoons honey': [
      (2, _tbsp, 'hummus'),
      (3, _tsp, 'honey'),
    ],
    '1 tsp sugar; 2 tbsp oil & a handful of almonds': [
      (1, _tsp, 'sugar'),
      (2, _tbsp, 'oil'),
      (1, MeasureUnit.handful, 'almonds'),
    ],
    'coffee plus cookie\n2 dates': [
      (1, null, 'coffee'),
      (1, null, 'cookie'),
      (2, _pc, 'dates'),
    ],
    'a scoop of whey, a can of tuna': [
      (1, MeasureUnit.scoop, 'whey'),
      (1, MeasureUnit.can, 'tuna'),
    ],
    '2 pcs schnitzel. bowl of salad': [
      (2, _pc, 'schnitzel'),
      (1, MeasureUnit.bowl, 'salad'),
    ],
    'A Plate Of Pasta': [(1, MeasureUnit.plate, 'pasta')],
    'one serving of granola': [(1, MeasureUnit.serving, 'granola')],
    'tahini 2 spoons': [(2, _tbsp, 'tahini')],
    // Several foods with no comma or "and" between them.
    '2 bananas 1 apple': [(2, _pc, 'bananas'), (1, _pc, 'apple')],
    'eggs 3 toast 2': [(3, _pc, 'eggs'), (2, _pc, 'toast')],
    '2 eggs 1 slice bread 1 tbsp hummus': [
      (2, _pc, 'eggs'),
      (1, MeasureUnit.slice, 'bread'),
      (1, _tbsp, 'hummus'),
    ],
    'rice 1 cup chicken 200g': [(1, _cup, 'rice'), (200, _g, 'chicken')],
    '3 eggs 200g cottage 5% 1/2 avocado': [
      (3, _pc, 'eggs'),
      (200, _g, 'cottage 5%'),
      (0.5, _pc, 'avocado'),
    ],
    'cottage cheese 5% 2 eggs': [
      (1, null, 'cottage cheese 5%'),
      (2, _pc, 'eggs'),
    ],
    '2 eggs, bread 2 pita 1': [
      (2, _pc, 'eggs'),
      (2, _pc, 'bread'),
      (1, _pc, 'pita'),
    ],
    // A trailing number with no food after it stays with its food.
    '1 cup milk 3': [(1, _cup, 'milk 3')],
    'chicken breast 2 pieces': [(2, _pc, 'chicken breast')],
  };

  for (final MapEntry(key: text, value: expected) in cases.entries) {
    test('parses "${text.replaceAll('\n', r'\n')}"', () {
      final phrases = parseMealText(text).phrases;
      expect([
        for (final p in phrases) (p.quantity, p.unit, p.foodText),
      ], expected);
    });
  }

  test('amounts that were not said are marked as defaults', () {
    final p = parseMealText('hummus and 2 eggs').phrases;
    expect(p[0].quantityGiven, isFalse);
    expect(p[1].quantityGiven, isTrue);
  });

  test('meal words are dropped, not read as food', () {
    final cases = {
      '2 eggs for breakfast': 'breakfast',
      'at lunch i had rice': 'lunch',
      'pasta for dinner': 'dinner',
      'supper: soup': 'supper',
      'apple as a snack': 'snack',
    };
    cases.forEach((text, word) {
      final r = parseMealText(text);
      expect(r.phrases, isNotEmpty, reason: text);
      for (final p in r.phrases) {
        expect(p.foodText, isNot(contains(word)), reason: text);
      }
    });
  });

  test('keeps named foods with "with" together', () {
    final r = parseMealText(
      'coffee with milk and a cookie',
      keepTogether: ['coffee with milk'],
    );
    expect(
      [for (final p in r.phrases) p.foodText],
      ['coffee with milk', 'cookie'],
    );
  });

  test('junk and filler-only text', () {
    expect(parseMealText('').phrases, isEmpty);
    expect(parseMealText(' , and ; with ').phrases, isEmpty);
    expect(parseMealText('i had').phrases, isEmpty);
    final junk = parseMealText('asdkjh').phrases.single;
    expect(junk.foodText, 'asdkjh');
    expect(junk.quantityGiven, isFalse);
    final noFood = parseMealText('200g').phrases.single;
    expect(noFood.foodText, isEmpty);
    expect(noFood.unit, MeasureUnit.gram);
  });

  test('singularize', () {
    const words = {
      'eggs': 'egg',
      'tomatoes': 'tomato',
      'slices': 'slice',
      'berries': 'berry',
      'glasses': 'glass',
      'peaches': 'peach',
      'hummus': 'hummus',
      'couscous': 'couscous',
      'oats': 'oat',
      'egg': 'egg',
    };
    words.forEach((plural, single) => expect(singularize(plural), single));
  });

  group('meal parsing sweep (English)', () {
    final engine = DescribeEngine([
      for (final b in builtinFoods) FoodCandidate.builtin(b),
    ], DescribeMemory.empty);
    ParsedItem one(String t) => engine.parse(t).items.single;

    test('thousands separators', () {
      const grams = {
        '1,000 g rice': 1000.0,
        '1.000 g rice': 1000.0,
        '1,000ml milk': 1000.0,
        '12,500 g rice': 12500.0,
        '1.000.000 g rice': 1000000.0,
        'rice 1,000': 1000.0,
        // a lone separator before kg / l / cups is a decimal
        '2.500 kg rice': 2500.0,
        '1,250 l milk': 1250.0,
        // decimals stay decimals
        '1,5 kg rice': 1500.0,
        '1.5 kg rice': 1500.0,
        '0,250 kg rice': 250.0,
        '0.250 kg rice': 250.0,
      };
      grams.forEach((text, g) {
        expect(one(text).grams, closeTo(g, 1e-6), reason: text);
      });
      expect(parsePhrase('1.250 cups rice')!.quantity, 1.25);
      expect(parsePhrase('1,5 cups rice')!.quantity, 1.5);
    });

    test('non-ASCII digits', () {
      expect(parsePhrase('\u0663 eggs')!.quantity, 3);
      expect(parsePhrase('\u06F3 eggs')!.quantity, 3);
      expect(parsePhrase('\uFF13 eggs')!.quantity, 3);
      expect(parsePhrase('\u0661\u066B\u0665 cups rice')!.quantity, 1.5);
    });

    test('count times amount', () {
      for (final t in [
        '3 x 100g chicken',
        '3*100g chicken',
        '100g x 3 chicken',
      ]) {
        final p = parsePhrase(t)!;
        expect((p.quantity, p.unit), (300.0, MeasureUnit.gram), reason: t);
        expect(p.foodText, 'chicken', reason: t);
      }
      expect(one('3 x 2 eggs').quantity, 6);
      expect(parsePhrase('2x eggs')!.quantity, 2);
      expect(parsePhrase('eggs x3')!.quantity, 3);
    });

    test('"or" keeps both items but flags them', () {
      final r = engine.parse('rice or chicken').items;
      expect(r, hasLength(2));
      expect(r.every((i) => i.phrase.isAlternative && i.needsLook), isTrue);
      final mixed = engine.parse('2 eggs, rice or chicken').items;
      expect(mixed.map((i) => i.phrase.isAlternative), [false, true, true]);
      // "2 or 3 eggs" is one item
      expect(one('2 or 3 eggs').quantity, 3);
    });

    test('"without" drops what follows', () {
      expect(
        parseMealText('coffee without sugar').phrases.single.foodText,
        'coffee',
      );
      // a lone "no salt" is shown as not understood, not lost
      final lone = parseMealText('2 eggs, no salt').phrases;
      expect(lone, hasLength(2));
      expect(lone.last.foodText, isEmpty);
      expect(
        parseMealText('coffee without sugar and a banana').phrases,
        hasLength(2),
      );
    });

    test('".5", 1/0, bullets, number words', () {
      expect(parsePhrase('.5 cup rice')!.quantity, 0.5);
      expect(parsePhrase('1/0 cup rice')!.foodText, 'rice');
      expect(parseMealText('* 2 eggs').phrases, hasLength(1));
      expect(parsePhrase('twenty eggs')!.quantity, 20);
      expect(parsePhrase('twenty five almonds')!.quantity, 25);
      expect(parsePhrase('two hundred g rice')!.quantity, 200);
      expect(parsePhrase('a third of a cake')!.quantity, closeTo(1 / 3, 1e-9));
      expect(parsePhrase('three quarters of a pizza')!.quantity, 0.75);
    });

    test('bags are servings', () {
      final p = parsePhrase('bamba 1 bag')!;
      expect((p.quantity, p.unit), (1.0, MeasureUnit.serving));
      expect(p.foodText, 'bamba');
    });

    test('a cooking word after the amount stays with the food', () {
      final r = parseMealText('pasta 200g cooked').phrases;
      expect(r, hasLength(1));
      expect(r.single.quantity, 200);
      expect(parseMealText('yogurt 2 tbsp honey').phrases, hasLength(2));
    });

    test('water is a food', () {
      expect(one('1.5l water').match!.candidate.builtinKey, 'water');
      expect(one('water').grams, 240);
    });

    test('zero, tiny and huge amounts get a look', () {
      expect(one('0 eggs').needsLook, isTrue);
      expect(one('almonds').needsLook, isTrue);
      final huge = one('99999999999 g rice');
      expect(huge.grams, 1000000);
      expect(huge.needsLook, isTrue);
      final inf = one('${'9' * 400} g rice');
      expect(inf.grams!.isFinite, isTrue);
      expect(inf.macros!.kcal.isFinite, isTrue);
    });

    test('odd input never throws', () {
      for (final t in [
        '',
        ' ',
        ',,,',
        '1/0',
        '0/0 eggs',
        '-',
        '- - -',
        '.',
        '%',
        '5%',
        'x',
        'x x x',
        '1,000,',
        '1,,000 g rice',
        'a ' * 5000,
        '1,' * 3000,
        'rice and ' * 2000,
        '9' * 5000,
      ]) {
        final r = engine.parse(t);
        for (final i in r.items) {
          expect(i.quantity.isNaN, isFalse, reason: t);
          expect(i.grams?.isFinite ?? true, isTrue, reason: t);
        }
      }
    });

    test('parsing twice gives the same keys', () {
      const t = '2 eggs, rice or chicken, 1,000 g rice, coffee without sugar';
      expect(
        [for (final i in engine.parse(t).items) i.key],
        [for (final i in engine.parse(t).items) i.key],
      );
    });
  });

  group('meal parsing sweep 2 (English)', () {
    test('ranges take the middle', () {
      expect(parsePhrase('1-2 eggs')!.quantity, 1.5);
      expect(parsePhrase('2 to 3 eggs')!.quantity, 2.5);
      expect(parsePhrase('100-200 g rice')!.quantity, 150);
      expect(parsePhrase('1/2 cup rice')!.quantity, 0.5);
    });

    test('slashes between foods separate them', () {
      expect(parseMealText('chicken 100g/rice 150g').phrases, hasLength(2));
      expect(parseMealText('coffee w/o sugar').phrases, hasLength(1));
      expect(parseMealText('toast w/ butter').phrases, hasLength(2));
    });

    test('a weight glued to the food, symbols, "in oil"', () {
      final p = parsePhrase('200gchicken')!;
      expect(
        (p.quantity, p.unit, p.foodText),
        (200.0, MeasureUnit.gram, 'chicken'),
      );
      expect(parsePhrase('100grams chicken')!.quantity, 100);
      expect(parseMealText('\u{1F600}').phrases, isEmpty);
      expect(parsePhrase('2 eggs\u2026')!.foodText, 'eggs');
      final tuna = parseMealText('tuna 1 can in oil').phrases;
      expect(tuna, hasLength(1));
      expect(tuna.single.foodText, 'tuna in oil');
    });

    test('tea is a food', () {
      final engine = DescribeEngine([
        for (final b in builtinFoods) FoodCandidate.builtin(b),
      ], DescribeMemory.empty);
      expect(
        engine.parse('green tea').items.single.match!.candidate.builtinKey,
        'tea',
      );
      expect(engine.parse('2 cups tea').items.single.grams, 480);
    });
  });

  group('negation, "in" and carriers keep what was said', () {
    final engine = DescribeEngine([
      for (final b in builtinFoods) FoodCandidate.builtin(b),
    ], DescribeMemory.empty);
    String? key(ParsedItem i) => i.match?.candidate.builtinKey;

    test('an amount after "without/no" stays with the food before it', () {
      const grams = {
        'bread without gluten 2 slices': 60,
        'chicken without skin 200g': 200,
        'פסטה בלי רוטב 200 גרם': 200,
        'קפה בלי סוכר 2 כוסות': 480,
        'cereal no milk 40g': 40,
        'rice w/o sauce 200g': 200,
        'milk no sugar 200 ml': 200,
        'חלב ללא לקטוז 200 מל': 200,
        'עוף בלי עור 200 גרם': 200,
      };
      grams.forEach((text, g) {
        final r = engine.parse(text);
        expect(r.items, hasLength(1), reason: text);
        expect(r.items.single.grams, g, reason: text);
      });
      expect(
        key(engine.parse('coffee without sugar 2 cups').items.single),
        'coffee_black',
      );
    });

    test('a phrase that starts with the negation keeps the food after it', () {
      const foods = {
        'no sugar added yogurt': 'yogurt',
        'no-sugar-added yogurt': 'yogurt',
        'no bake cookies': 'cookie',
        'without sugar coffee': 'coffee_black',
      };
      foods.forEach((text, k) {
        final r = engine.parse(text);
        expect(r.items.map(key), [k], reason: text);
      });
      expect(engine.parse('without salt 2 eggs').items.single.grams, 100);
      // fat-free yogurt: the 0% one
      for (final t in ['no fat yogurt', 'no-fat yogurt', 'fat free yogurt']) {
        expect(key(engine.parse(t).items.single), 'greek_yogurt_0', reason: t);
      }
      // no 0% milk: the plain milk, flagged
      final milk = engine.parse('fat free milk 200ml').items.single;
      expect(key(milk), startsWith('milk'));
      expect(milk.needsLook, isTrue);
    });

    test('nothing left after the negation is reported as unrecognized', () {
      for (final t in ['בלי בצל', 'no sugar', 'without', 'w/o sugar']) {
        final r = engine.parse(t);
        expect(r.items, isEmpty, reason: t);
        expect(r.unrecognized, hasLength(1), reason: t);
      }
    });

    test('"in oil" is a second item unless the food comes in it', () {
      for (final t in [
        'pasta 200 grams in oil',
        'pasta 200g in olive oil',
        'potatoes 200g in oil',
      ]) {
        final r = engine.parse(t);
        expect(r.items, hasLength(2), reason: t);
        expect(r.items.first.grams, 200, reason: t);
        expect(key(r.items.last), 'olive_oil', reason: t);
      }
      expect(engine.parse('cheese 2 slices in bread').items.map(key), [
        'yellow_cheese',
        'white_bread',
      ]);
      expect(
        engine.parse('2 slices of cheese in a roll').items.first.match,
        isNotNull,
      );
      for (final t in [
        'tuna 100g in oil',
        'tuna in oil',
        'tuna 1 can in oil',
      ]) {
        expect(engine.parse(t).items.map(key), ['tuna_oil'], reason: t);
      }
    });

    test(
      'a trailing amount after a Hebrew carrier belongs to the first food',
      () {
        final bread = engine.parse('לחם בחמאה 2 פרוסות').items;
        expect(bread.map(key), ['white_bread', 'butter']);
        expect(bread.first.grams, 60);
        final pita = engine.parse('פיתה בחומוס 2').items;
        expect(pita.map(key), ['pita', 'hummus']);
        expect(pita.first.quantity, 2);
      },
    );

    test('"mint" alone is not silently tea', () {
      final r = engine.parse('mint');
      expect(r.items.single.match, isNull);
    });

    test('a very long run of one letter is cheap', () {
      final sw = Stopwatch()..start();
      parseMealText('ב' * 5000);
      expect(sw.elapsedMilliseconds, lessThan(500));
    });

    test('"coffee w/ milk" stays one item', () {
      expect(engine.parse('coffee w/ milk').items.map(key), ['coffee_milk']);
    });
  });
}
