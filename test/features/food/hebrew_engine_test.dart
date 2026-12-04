import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/food/describe/builtin_foods.dart';
import 'package:nutrition_app/features/food/describe/describe_engine.dart';
import 'package:nutrition_app/features/food/describe/describe_memory.dart';
import 'package:nutrition_app/features/food/describe/food_matcher.dart';
import 'package:nutrition_app/features/food/describe/meal_text_parser.dart';

// Hebrew meal text through DescribeEngine.parse, with the built-in foods and
// no learned memory. Where a built-in has a default size, the expectation is
// taken from the equivalent English line parsed by the same engine, so the
// test does not hard-code unit weights.

final _builtins = [for (final b in builtinFoods) FoodCandidate.builtin(b)];

DescribeEngine _engine() => DescribeEngine(_builtins, DescribeMemory.empty);

String? _key(ParsedItem item) => item.match?.candidate.builtinKey;

/// The single item the English [text] resolves to, for comparisons.
ParsedItem _englishSingle(String text) {
  final items = _engine().parse(text).items;
  expect(items, hasLength(1), reason: 'English "$text" should be one item');
  return items.single;
}

void main() {
  _reviewRegressions();
  group('Hebrew foods resolve', () {
    test('"אכלתי 2 ביצים ופרוסת לחם" -> 2 eggs, then 1 slice of bread', () {
      final items = _engine().parse('אכלתי 2 ביצים ופרוסת לחם').items;
      expect(items, hasLength(2));

      expect(_key(items[0]), 'egg');
      expect(items[0].quantity, 2);
      expect(items[0].unit, MeasureUnit.piece);
      expect(items[0].grams, closeTo(_englishSingle('2 eggs').grams!, 1e-9));

      expect(_key(items[1]), 'white_bread');
      expect(items[1].quantity, 1);
      expect(items[1].unit, MeasureUnit.slice);
      expect(
        items[1].grams,
        closeTo(_englishSingle('a slice of bread').grams!, 1e-9),
      );
    });

    test('"200 גרם חזה עוף" -> chicken breast, 200 g', () {
      final items = _engine().parse('200 גרם חזה עוף').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'chicken_breast');
      expect(items.single.grams, 200);
    });

    test('"200גרם חזה עוף" (no space) -> same as with a space', () {
      final items = _engine().parse('200גרם חזה עוף').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'chicken_breast');
      expect(items.single.grams, 200);
    });

    test('"חצי אבוקדו" -> avocado, quantity 0.5', () {
      final items = _engine().parse('חצי אבוקדו').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'avocado');
      expect(items.single.quantity, 0.5);
      expect(
        items.single.grams,
        closeTo(_englishSingle('half an avocado').grams!, 1e-9),
      );
    });

    test('"שתי כפות חומוס" -> hummus, 2 tablespoons', () {
      final items = _engine().parse('שתי כפות חומוס').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'hummus');
      expect(items.single.unit, MeasureUnit.tablespoon);
      expect(items.single.quantity, 2);
      expect(
        items.single.grams,
        closeTo(_englishSingle('2 tablespoons of hummus').grams!, 1e-9),
      );
    });

    test('"כוס חלב" -> milk, 1 cup, same food as English "milk"', () {
      final english = _englishSingle('milk');
      final englishKey = _key(english);
      expect(englishKey, anyOf('milk_1', 'milk_3'));

      final items = _engine().parse('כוס חלב').items;
      expect(items, hasLength(1));
      expect(_key(items.single), englishKey);
      expect(items.single.unit, MeasureUnit.cup);
      expect(items.single.quantity, 1);
      expect(
        items.single.grams,
        closeTo(_englishSingle('1 cup of milk').grams!, 1e-9),
      );
    });

    test('"פרוסה אחת לחם" -> white bread, 1 slice, no leftover digit', () {
      final items = _engine().parse('פרוסה אחת לחם').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'white_bread');
      expect(items.single.quantity, 1);
      expect(items.single.unit, MeasureUnit.slice);
      expect(items.single.phrase.foodText, isNot(contains(RegExp(r'\d'))));
      expect(
        items.single.grams,
        closeTo(_englishSingle('a slice of bread').grams!, 1e-9),
      );
    });

    test('"קוטג 5%" -> cottage cheese 5%', () {
      final items = _engine().parse('קוטג 5%').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'cottage_5');
      expect(items.single.match!.candidate.name, 'Cottage cheese 5%');
    });

    test('"גבינה לבנה" -> white cheese', () {
      final items = _engine().parse('גבינה לבנה').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'white_cheese_5');
    });

    test('"שניצל" -> schnitzel', () {
      final items = _engine().parse('שניצל').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'schnitzel');
    });

    test('"במבה" -> bamba', () {
      final items = _engine().parse('במבה').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'bamba');
    });

    test('"פלאפל" -> falafel', () {
      final items = _engine().parse('פלאפל').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'falafel');
    });
  });

  group('Hebrew prefixes and lists', () {
    test('"הביצה" (the egg) -> egg', () {
      final items = _engine().parse('הביצה').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'egg');
    });

    test('"ובננה" (and banana) -> banana', () {
      final items = _engine().parse('ובננה').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'banana');
    });

    test('"2 בננות וסלט ישראלי" -> 2 bananas and an Israeli salad', () {
      final items = _engine().parse('2 בננות וסלט ישראלי').items;
      expect(items, hasLength(2));
      expect(_key(items[0]), 'banana');
      expect(items[0].quantity, 2);
      expect(_key(items[1]), 'israeli_salad');
    });

    test('"קפה עם חלב" -> one item, coffee with milk', () {
      final items = _engine().parse('קפה עם חלב').items;
      expect(items, hasLength(1));
      expect(_key(items.single), 'coffee_milk');
      expect(_key(_englishSingle('coffee with milk')), 'coffee_milk');
    });

    test('"ביצה, לחם ושקדים" -> three items: egg, bread, almonds', () {
      final items = _engine().parse('ביצה, לחם ושקדים').items;
      expect(items, hasLength(3));
      expect(_key(items[0]), 'egg');
      expect(_key(items[1]), 'white_bread');
      expect(_key(items[2]), 'almonds');
    });

    test('"אכלתי בארוחת בוקר 3 ביצים" -> 3 eggs, meal word is not a food', () {
      final result = _engine().parse('אכלתי בארוחת בוקר 3 ביצים');
      expect(result.items, hasLength(1));
      final item = result.items.single;
      expect(_key(item), 'egg');
      expect(item.quantity, 3);
      expect(item.unit, MeasureUnit.piece);
      expect(item.phrase.foodText, isNot(contains('בוקר')));
      expect(item.phrase.foodText, isNot(contains('ארוחת')));
      expect(result.unrecognized, isEmpty);
      expect(item.grams, closeTo(_englishSingle('3 eggs').grams!, 1e-9));
    });
  });

  group('English regression', () {
    test('"2 eggs and a slice of bread with hummus" keeps its three items', () {
      final items = _engine()
          .parse('2 eggs and a slice of bread with hummus')
          .items;
      expect(items, hasLength(3));
      expect(_key(items[0]), 'egg');
      expect(items[0].quantity, 2);
      expect(_key(items[1]), 'white_bread');
      expect(items[1].unit, MeasureUnit.slice);
      expect(_key(items[2]), 'hummus');
    });

    test('"2 eggs ולחם" (mixed) -> two items: egg and bread', () {
      final items = _engine().parse('2 eggs ולחם').items;
      expect(items, hasLength(2));
      expect(_key(items[0]), 'egg');
      expect(items[0].quantity, 2);
      expect(_key(items[1]), 'white_bread');
    });
  });
}

void _reviewRegressions() {
  group('Hebrew review regressions', () {
    List<ParsedItem> items(String t) => _engine().parse(t).items;

    test('bidi marks do not break translation', () {
      final r = items('‏2 ביצים‎');
      expect(r, hasLength(1));
      expect(_key(r.single), 'egg');
      expect(r.single.quantity, 2);
    });

    test('unknown food after ו is a separate item', () {
      for (final t in ['2 ביצים וסשימי', 'ביצה וכנאפה']) {
        final r = items(t);
        expect(r, hasLength(2), reason: t);
        expect(_key(r[0]), 'egg', reason: t);
        expect(r[0].quantity, t.startsWith('2') ? 2 : 1, reason: t);
        expect(r[1].match, isNull, reason: t);
      }
    });

    test('סודה, לימון and שוקו do not match another food', () {
      expect(items('סודה').firstOrNull?.match?.candidate.builtinKey, isNull);
      // לימון is lemon, never the pomegranate (רימון) it differs from by one
      // letter.
      expect(items('לימון').firstOrNull?.match?.candidate.builtinKey, 'lemon');
      expect(
        items('2 לימונים').firstOrNull?.match?.candidate.builtinKey,
        'lemon',
      );
      expect(
        items('רימון').firstOrNull?.match?.candidate.builtinKey,
        'pomegranate',
      );
      expect(items('שוקו').firstOrNull?.match?.candidate.builtinKey, isNull);
    });

    test('"וחצי" folds into the count', () {
      expect(items('ביצה וחצי').single.quantity, 1.5);
      expect(items('בננה וחצי').single.quantity, 1.5);
      expect(items('3 ביצים וחצי').single.quantity, 3.5);
    });

    test('separators without spaces', () {
      final a = items('2 ביצים,ופרוסת לחם');
      expect(a.map(_key), ['egg', 'white_bread']);
      final b = items('ביצה ,ולחם');
      expect(b.map(_key), ['egg', 'white_bread']);
    });

    test('non-breaking spaces and ב before a digit', () {
      final a = items('2 ביצים ולחם');
      expect(a.map(_key), ['egg', 'white_bread']);
      final r = _engine().parse('ב2 ביצים');
      expect(r.items, hasLength(1));
      expect(r.unrecognized, isEmpty);
      expect(r.items.single.quantity, 2);
    });
  });
}
