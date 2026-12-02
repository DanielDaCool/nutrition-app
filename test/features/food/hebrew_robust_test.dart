import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/food/describe/builtin_foods.dart';
import 'package:nutrition_app/features/food/describe/describe_engine.dart';
import 'package:nutrition_app/features/food/describe/describe_memory.dart';
import 'package:nutrition_app/features/food/describe/food_matcher.dart';
import 'package:nutrition_app/features/food/describe/hebrew_foods.dart';
import 'package:nutrition_app/features/food/describe/hebrew_text.dart';
import 'package:nutrition_app/features/food/describe/meal_text_parser.dart';

// Robustness of sloppy Hebrew input: stray ו, typos, number words, display
// names, bidi marks and the hand-picked reviewer cases.

final _builtins = [for (final b in builtinFoods) FoodCandidate.builtin(b)];
DescribeEngine _engine() => DescribeEngine(_builtins, DescribeMemory.empty);
List<ParsedItem> _items(String t) => _engine().parse(t).items;
String? _key(ParsedItem i) => i.match?.candidate.builtinKey;

void main() {
  group('stray ו is not an "and"', () {
    for (final t in ['גבינה ורודה', 'חזה עוף ורוד', 'ביצה וופל', 'קפה ויסקי']) {
      test('"$t" is one phrase', () {
        expect(parseMealText(t).phrases, hasLength(1));
        expect(_items(t), hasLength(1));
      });
    }

    test('real "and" still splits, known or unknown food', () {
      for (final t in ['2 ביצים וסשימי', 'ביצה וכנאפה', 'ביצה ולימון']) {
        expect(parseMealText(t).phrases, hasLength(2), reason: t);
      }
      final r = _items('2 ביצים וסשימי');
      expect(_key(r[0]), 'egg');
      expect(r[0].quantity, 2);
      expect(r[1].match, isNull);
      expect(_key(_items('ביצה ולחם')[1]), 'white_bread');
    });
  });

  group('typo tolerance', () {
    const typos = {
      'חומוז': 'hummus',
      'שנצל': 'schnitzel',
      'בננא': 'banana',
      'בנאנה': 'banana',
      'אבוקדוו': 'avocado',
      'פיתא': 'pita',
      'חומוסים': 'hummus',
    };
    typos.forEach((typo, key) {
      test('"$typo" -> $key, as a guess', () {
        final r = _items('2 $typo').single;
        expect(_key(r), key);
        expect(r.match!.isConfident, isFalse);
        expect(r.needsLook, isTrue);
      });
    });

    test('an exact word beats a typo of the same food', () {
      final exact = _engine().matcher.rank('חומוס').first;
      final typo = _engine().matcher.rank('חומוז').first;
      expect(exact.score, greaterThan(typo.score));
      expect(typo.score, lessThan(FoodMatcher.confidentScore));
    });

    test('a typo in a longer phrase is still not confident', () {
      final m = _engine().matcher.rank('חזה עופ').first;
      expect(m.candidate.builtinKey, 'chicken_breast');
      expect(m.isConfident, isFalse);
    });

    test('false friends never match each other', () {
      const pairs = {
        'לימון': 'pomegranate',
        'שוקו': 'milk_chocolate',
        'אפונה': 'sweet_potato',
        'מנגל': 'mango',
        'חציל': 'zucchini',
        'פלפל': 'falafel',
      };
      pairs.forEach((said, key) {
        final m = _engine().matcher.rank(said);
        expect(
          m
              .where((x) => x.score >= FoodMatcher.acceptScore)
              .map((x) => x.candidate.builtinKey),
          isNot(contains(key)),
          reason: said,
        );
      });
      expect(_items('לימון').single.match, isNull);
      expect(_items('שוקו').single.match, isNull);
      expect(_items('אפונה').single.match, isNull);
    });

    test('isHebrewTypoOf guards', () {
      expect(isHebrewTypoOf('חומוז', 'חומוס'), isTrue);
      expect(isHebrewTypoOf('חומס', 'חומוס'), isTrue); // deletion
      expect(isHebrewTypoOf('חמוס', 'חומוס'), isTrue); // swap
      expect(isHebrewTypoOf('אבט', 'אבטיח'), isFalse); // too short
      expect(isHebrewTypoOf('לימון', 'רימון'), isFalse); // known word
      expect(isHebrewTypoOf('שוקו', 'שוקולד'), isFalse);
      expect(isHebrewTypoOf('תפוד', 'תפוח'), isTrue);
      // two edits need 5+ letters with the same first two
      expect(isHebrewTypoOf('אבוקדוסס', 'אבוקדו'), isTrue);
      expect(isHebrewTypoOf('גרנולאה', 'צ' * 7), isFalse);
    });
  });

  group('number words', () {
    String t(String s) => translateHebrew(s);
    test('11-19 in both genders', () {
      expect(t('אחת עשרה ביצים'), '11 ביצים');
      expect(t('אחד עשר גרם'), '11 g');
      expect(t('שתים עשרה כפות חומוס'), '12 tbsp חומוס');
      expect(t('שנים עשר'), '12');
      expect(t('שלוש עשרה'), '13');
      expect(t('ארבע עשרה'), '14');
      expect(t('חמישה עשר'), '15');
      expect(t('תשע עשרה'), '19');
    });
    test('tens, compounds, hundreds', () {
      expect(t('עשרים'), '20');
      expect(t('שלושים גרם'), '30 g');
      expect(t('ארבעים'), '40');
      expect(t('חמישים'), '50');
      expect(t('שישים'), '60');
      expect(t('עשרים וחמש גרם'), '25 g');
      expect(t('שלושים ושתיים'), '32');
      expect(t('מאה גרם'), '100 g');
      expect(t('מאתיים גרם'), '200 g');
      expect(t('שלוש מאות גרם'), '300 g');
      expect(t('מאה וחמישים גרם'), '150 g');
      expect(t('מאה ועשרים וחמש'), '125');
    });
    test('fractions', () {
      expect(t('שליש כוס'), '1/3 cup');
      expect(t('שלושה רבעים כוס'), '3/4 cup');
      expect(t('שני שלישים כוס'), '2/3 cup');
    });
    test('small numbers stay as before', () {
      expect(t('שתי כפות חומוס'), '2 tbsp חומוס');
      expect(t('פרוסה אחת לחם'), 'slice לחם');
      expect(t('שלוש ביצים'), '3 ביצים');
    });
    test('through the engine', () {
      var r = _items('עשרים וחמש גרם שקדים').single;
      expect(_key(r), 'almonds');
      expect(r.grams, 25);
      r = _items('שתים עשרה ביצים').single;
      expect(r.quantity, 12);
      r = _items('שלוש מאות גרם אורז').single;
      expect(r.grams, 300);
      r = _items('שלושה רבעים כוס חלב').single;
      expect(r.quantity, 0.75);
    });
  });

  group('Hebrew display names', () {
    test('every built-in food has a Hebrew name', () {
      for (final b in builtinFoods) {
        expect(hebrewNames[b.key], isNotNull, reason: b.key);
        expect(hebrewNames[b.key], isNotEmpty);
        expect(hasHebrew(hebrewNames[b.key]!), isTrue, reason: b.key);
      }
      expect(hebrewNames.keys.toSet(), builtinFoods.map((b) => b.key).toSet());
    });

    test('Hebrew names find their own food', () {
      for (final b in builtinFoods) {
        final r = _engine().matcher.rank(translateHebrew(hebrewNames[b.key]!));
        expect(r, isNotEmpty, reason: b.key);
        // Some names are shared (cottage 3/5); the food must at least be
        // among the best matches.
        expect(
          r.take(3).map((m) => m.candidate.builtinKey),
          contains(b.key),
          reason: b.key,
        );
      }
    });

    test('untranslate pluralizes the unit after a number above 1', () {
      expect(parsePhrase('2 כף חומוס')!.original, '2 כפות חומוס');
      expect(
        parseMealText('2 כף חומוס').phrases.single.original,
        '2 כפות חומוס',
      );
      expect(parseMealText('כף חומוס').phrases.single.original, 'כף חומוס');
      expect(parseMealText('3 כוס חלב').phrases.single.original, '3 כוסות חלב');
      expect(
        parseMealText('1.5 כוס חלב').phrases.single.original,
        '1.5 כוסות חלב',
      );
      expect(untranslateHebrew('2 tbsp חומוס'), '2 כפות חומוס');
      expect(untranslateHebrew('1 tbsp חומוס'), '1 כף חומוס');
    });
  });

  group('bidi marks and extras', () {
    test('bidi marks are stripped from English-only text', () {
      expect(translateHebrew('\u200E2 eggs\u200F'), '2 eggs');
      final p = parsePhrase('\u200E2 eggs\u200F')!;
      expect(p.quantity, 2);
      expect(p.foodText, 'eggs');
      expect(
        parseMealText('\u200F2 eggs\u200E and \u202Abread\u202C').phrases,
        hasLength(2),
      );
    });

    test('plain English text is unchanged', () {
      expect(
        translateHebrew('2 eggs, and a slice of bread'),
        '2 eggs, and a slice of bread',
      );
    });

    test('אבוקדואים (plural) is avocado', () {
      expect(_key(_items('2 אבוקדואים').single), 'avocado');
    });

    test('וניל alone is not ice cream; גלידת וניל is', () {
      expect(_items('וניל').single.match, isNull);
      expect(_key(_items('גלידת וניל').single), 'ice_cream');
      expect(_key(_items('כדור גלידה').single), 'ice_cream');
    });

    test('חלבון: egg white by count, powder after a weight or scoop', () {
      expect(_key(_items('2 חלבונים').single), 'egg_white');
      expect(_key(_items('חלבון').single), 'egg_white');
      expect(_key(_items('3 חלבון').single), 'egg_white');
      expect(_key(_items('30 גרם חלבון').single), 'whey');
      expect(_items('30 גרם חלבון').single.grams, 30);
      expect(_key(_items('סקופ חלבון').single), 'whey');
      expect(_key(_items('30 חלבון').single), 'whey');
      expect(_key(_items('אבקת חלבון').single), 'whey');
      expect(_key(_items('שייק חלבון').single), 'whey');
      expect(_key(_items('100 גרם חלבון ביצה').single), 'egg_white');
      expect(
        translateHebrew(translateHebrew('30 גרם חלבון')),
        translateHebrew('30 גרם חלבון'),
      );
    });

    test('ארוחת ילדים is ignored like a meal word', () {
      final r = _items('ארוחת ילדים 2 ביצים');
      expect(r, hasLength(1));
      expect(_key(r.single), 'egg');
      expect(_items('אכלתי בארוחת עשר 2 ביצים'), hasLength(1));
    });
  });

  group('review round 2', () {
    test('a real "and" before a short unknown noun splits', () {
      for (final t in [
        'ביצה ומים',
        'קפה ומים',
        'ביצה ושום',
        'ביצה וירק',
        'ביצה ויין',
        'ביצה ויטמין',
        'ביצה וודקה',
        'ביצה ויין לבן',
      ]) {
        expect(parseMealText(t).phrases, hasLength(2), reason: t);
        expect(_items(t), hasLength(2), reason: t);
      }
      expect(_key(_items('ביצה ומים').first), 'egg');
    });

    test('modifiers still stay whole', () {
      for (final t in [
        'גבינה ורודה',
        'חזה עוף ורוד',
        'ביצה וופל',
        'קפה ויסקי',
        'גלידת וניל',
      ]) {
        expect(parseMealText(t).phrases, hasLength(1), reason: t);
      }
    });

    test('known words do not typo-match; swap beats substitution', () {
      for (final w in ['פירה', 'סופר', 'אורן']) {
        expect(isKnownHebrewWord(w), isTrue, reason: w);
      }
      expect(_key(_items('2 פסתה').single), 'pasta');
      for (final w in ['שקרים', 'אגוזם', 'עגבים']) {
        for (final m in _engine().matcher.rank(w)) {
          expect(m.isConfident, isFalse, reason: w);
        }
      }
    });

    test('more number words', () {
      String t(String s) => translateHebrew(s);
      expect(t('אחת עשרה ושתים עשרה'), '11 and 12');
      expect(t('מאה חמישים גרם'), '150 g');
      expect(t('שלושה שלישים כוס'), '1 cup');
      expect(t('שלושת רבעים כוס'), '3/4 cup');
      expect(t('שני שליש כוס'), '2/3 cup');
    });

    test('a big count of a plural Hebrew food is pieces, not grams', () {
      final r = _items('20 ביצים').single;
      expect(r.unit, MeasureUnit.piece);
      expect(_items('עשרים ביצים').single.unit, MeasureUnit.piece);
      expect(_items('200 אורז').single.unit, MeasureUnit.gram);
    });

    test('a bare adjective is never a confident match', () {
      for (final w in ['לבן', 'חלבי', 'שמנת']) {
        final r = _engine().matcher.rank(w);
        for (final m in r) {
          expect(m.isConfident, isFalse, reason: w);
        }
      }
      expect(_engine().matcher.rank('לחם לבן').first.isConfident, isTrue);
    });
  });
}
