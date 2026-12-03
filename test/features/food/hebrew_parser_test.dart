import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/food/describe/meal_text_parser.dart';

// Hebrew meal text through the public parser API only (parseMealText and
// parsePhrase). Food words are not asserted exactly here; the engine tests
// check which food each phrase resolves to.

const _g = MeasureUnit.gram;
const _pc = MeasureUnit.piece;
const _cup = MeasureUnit.cup;
const _tbsp = MeasureUnit.tablespoon;
const _slice = MeasureUnit.slice;

ParsedPhrase _one(String text) {
  final p = parsePhrase(text);
  expect(p, isNotNull, reason: 'parsePhrase("$text") returned null');
  return p!;
}

void main() {
  group('Hebrew amounts and units', () {
    test('"אכלתי 2 ביצים ופרוסת לחם" is two items: 2 pieces, then 1 slice', () {
      final parsed = parseMealText('אכלתי 2 ביצים ופרוסת לחם');
      expect(parsed.phrases, hasLength(2));
      expect(parsed.phrases[0].quantity, 2);
      expect(parsed.phrases[0].unit, _pc);
      expect(parsed.phrases[1].quantity, 1);
      expect(parsed.phrases[1].unit, _slice);
    });

    test('"200 גרם חזה עוף" is 200 g', () {
      final p = _one('200 גרם חזה עוף');
      expect(p.quantity, 200);
      expect(p.unit, _g);
      expect(p.foodText, isNotEmpty);
    });

    test('"200גרם חזה עוף" (no space) is also 200 g', () {
      final p = _one('200גרם חזה עוף');
      expect(p.quantity, 200);
      expect(p.unit, _g);
      expect(p.foodText, isNotEmpty);
    });

    test('"חצי אבוקדו" is half an avocado', () {
      final p = _one('חצי אבוקדו');
      expect(p.quantity, 0.5);
      expect(p.foodText, isNotEmpty);
    });

    test('"שתי כפות חומוס" is 2 tablespoons', () {
      final p = _one('שתי כפות חומוס');
      expect(p.quantity, 2);
      expect(p.unit, _tbsp);
      expect(p.foodText, isNotEmpty);
    });

    test('"כוס חלב" is 1 cup', () {
      final p = _one('כוס חלב');
      expect(p.quantity, 1);
      expect(p.unit, _cup);
      expect(p.foodText, isNotEmpty);
    });

    test(
      '"פרוסה אחת לחם" is 1 slice and the food text has no leftover digit',
      () {
        final p = _one('פרוסה אחת לחם');
        expect(p.quantity, 1);
        expect(p.unit, _slice);
        expect(p.foodText, isNotEmpty);
        expect(p.foodText, isNot(contains(RegExp(r'\d'))));
      },
    );
  });

  group('Hebrew splitting', () {
    test('"קפה עם חלב" is one item (coffee with milk)', () {
      final parsed = parseMealText(
        'קפה עם חלב',
        keepTogether: const ['coffee with milk', 'קפה עם חלב'],
      );
      expect(parsed.phrases, hasLength(1));
    });

    test('"ביצה, לחם ושקדים" is three items', () {
      final parsed = parseMealText('ביצה, לחם ושקדים');
      expect(parsed.phrases, hasLength(3));
      for (final p in parsed.phrases) {
        expect(p.foodText, isNotEmpty);
      }
    });

    test(
      '"אכלתי בארוחת בוקר 3 ביצים" is one item of 3 pieces, no meal word',
      () {
        final parsed = parseMealText('אכלתי בארוחת בוקר 3 ביצים');
        expect(parsed.phrases, hasLength(1));
        final p = parsed.phrases.single;
        expect(p.quantity, 3);
        expect(p.unit, _pc);
        expect(p.foodText, isNot(contains('בוקר')));
        expect(p.foodText, isNot(contains('ארוחת')));
        expect(p.foodText, isNot(contains('בארוחת')));
      },
    );

    test('"2 בננות וסלט ישראלי" is two items', () {
      final parsed = parseMealText('2 בננות וסלט ישראלי');
      expect(parsed.phrases, hasLength(2));
      expect(parsed.phrases[0].quantity, 2);
      expect(parsed.phrases[0].foodText, isNotEmpty);
      expect(parsed.phrases[1].foodText, isNotEmpty);
    });
  });

  group('Hebrew prefixes', () {
    test(
      '"הביצה" keeps a food word (the definite article is not the food)',
      () {
        final p = _one('הביצה');
        expect(p.foodText, isNotEmpty);
        expect(p.quantity, 1);
      },
    );

    test('"ובננה" (and banana) keeps a food word', () {
      final p = _one('ובננה');
      expect(p.foodText, isNotEmpty);
      expect(p.quantity, 1);
    });
  });

  group('Mixed English and Hebrew', () {
    test('"2 eggs ולחם" splits into two items', () {
      final parsed = parseMealText('2 eggs ולחם');
      expect(parsed.phrases, hasLength(2));
      expect(parsed.phrases[0].quantity, 2);
      expect(parsed.phrases[0].unit, _pc);
      expect(parsed.phrases[1].foodText, isNotEmpty);
    });
  });

  group('English regression', () {
    test(
      '"2 eggs and a slice of bread with hummus" still splits into three',
      () {
        final parsed = parseMealText('2 eggs and a slice of bread with hummus');
        expect(parsed.phrases, hasLength(3));
        expect(parsed.phrases[0].quantity, 2);
        expect(parsed.phrases[0].unit, _pc);
        expect(parsed.phrases[1].quantity, 1);
        expect(parsed.phrases[1].unit, _slice);
        expect(parsed.phrases[2].quantity, 1);
        expect(parsed.phrases[2].unit, isNull);
      },
    );
  });
}
