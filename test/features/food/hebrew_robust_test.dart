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
      expect(_key(_items('לימון').single), 'lemon');
      expect(_items('שוקו').single.match, isNull);
      expect(_key(_items('אפונה').single), 'peas');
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
      expect(_key(_items('שייק חלבון').single), 'protein_shake');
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

  group('a typo is not read as a prefix plus a food', () {
    const guesses = {
      'שקוקה': 'shakshuka',
      'במבר': 'bamba',
      'ביצי': 'fried_egg',
    };
    guesses.forEach((typo, key) {
      test('"$typo" is a guess at $key', () {
        final r = _items(typo).single;
        expect(_key(r), key);
        expect(r.match!.isConfident, isFalse);
      });
    });

    test('real prefixes still strip', () {
      const ok = {
        'הביצה': 'egg',
        'ובננה': 'banana',
        'חזה העוף': 'chicken_breast',
        'בלחם': 'white_bread',
        'ללחם': 'white_bread',
        'שבננה': 'banana',
      };
      ok.forEach((t, key) {
        final r = _items(t).single;
        expect(_key(r), key, reason: t);
        expect(r.match!.isConfident, isTrue, reason: t);
      });
    });
  });

  group('numbers and fractions', () {
    test('two glued teens are two items', () {
      final r = _items('אחת עשרה ושתים עשרה ביצים');
      expect(r.map((i) => i.quantity), [11, 12]);
      expect(r.map(_key), ['egg', 'egg']);
      expect(
        _engine().parse('אחת עשרה ושתים עשרה ביצים').unrecognized,
        isEmpty,
      );
    });

    test('construct fractions', () {
      for (final t in ['שלושת רבעי כוס חלב', 'שלושה רבעים כוס חלב']) {
        final r = _items(t).single;
        expect(r.quantity, 0.75, reason: t);
        expect(r.unit, MeasureUnit.cup);
      }
      expect(_items('רבעי כוס חלב').single.quantity, 0.25);
      expect(_items('שליש כוס חלב').single.quantity, closeTo(1 / 3, 1e-9));
      expect(_items('חצי קילו עגבניות').single.grams, 500);
      expect(_items('רבע קילו גבינה').single.grams, 250);
    });

    test('thousands', () {
      const grams = {
        'אלף גרם אורז': 1000,
        'אלף ומאתיים גרם אורז': 1200,
        'אלפיים גרם אורז': 2000,
        'שלושת אלפים גרם אורז': 3000,
        'תשע מאות גרם אורז': 900,
      };
      grams.forEach((t, g) => expect(_items(t).single.grams, g, reason: t));
      expect(translateHebrew('תשע מאות'), '900');
      expect(translateHebrew('אלף'), '1000');
    });
  });

  group('casual phrasing', () {
    test('abbreviations with a geresh', () {
      expect(_items('3 כפ׳ סוכר').single.unit, MeasureUnit.tablespoon);
      expect(_items("3 כפ' חומוס").single.quantity, 3);
      expect(_items("2 כ' סוכר").single.unit, MeasureUnit.tablespoon);
      expect(_items("2 פרוס' לחם").single.unit, MeasureUnit.slice);
      expect(_items('2 יח׳ לחם').single.unit, MeasureUnit.piece);
      expect(_items('2 ק"ג תפוחים').single.grams, 2000);
      expect(_items('300 מ״ל חלב').single.unit, MeasureUnit.milliliter);
    });

    test('approximations and fillers do not hide the amount', () {
      for (final t in [
        '~200 גרם אורז',
        '≈200 גרם אורז',
        'כ-200 גרם אורז',
        'בערך 200 גרם אורז',
      ]) {
        expect(_items(t).single.grams, 200, reason: t);
      }
      final r = _items('עד 3 ביצים');
      expect(r, hasLength(1));
      expect(r.single.quantity, 3);
    });

    test('וגם, ועוד and a slash separate items', () {
      for (final t in ['אורז וגם עוף', 'אורז ועוד עוף', 'אורז/עוף']) {
        expect(_items(t).map(_key), [
          'white_rice',
          'chicken_breast',
        ], reason: t);
      }
    });

    test('a food in a bread is two items', () {
      expect(_items('שניצל בפיתה').map(_key), ['schnitzel', 'pita']);
      expect(_items('שניצל בלחמניה').map(_key), ['schnitzel', 'bread_roll']);
      expect(_items('בלחם'), hasLength(1));
    });

    test('multipliers and nikud', () {
      for (final t in [
        'x2 ביצים',
        'ביצים 2x',
        '2x ביצים',
        'שְׁתֵּי בֵּיצִים',
      ]) {
        expect(_items(t).single.quantity, 2, reason: t);
      }
    });
  });

  group('explanation line in Hebrew', () {
    test('units and phrases', () {
      expect(
        hebrewExplanation('5 tbsp × 20 g · typical values'),
        '5 כפות × 20 גרם · ערכים טיפוסיים',
      );
      expect(hebrewExplanation('1 cup ≈ 160 g'), '1 כוס ≈ 160 גרם');
      expect(hebrewExplanation('2 slices × 30 g'), '2 פרוסות × 30 גרם');
      expect(hebrewExplanation('You set 80 g'), 'הגדרת 80 גרם');
      expect(hebrewExplanation('1.5 kg = 1500 g'), '1.5 ק״ג = 1500 גרם');
      expect(
        hebrewExplanation('1 tbsp ≈ ~15 g (rough guess)'),
        '1 כף ≈ ~15 גרם (הערכה גסה)',
      );
    });
  });

  group('meal parsing sweep (Hebrew)', () {
    test('thousands separators', () {
      const grams = {
        '1,000 גרם אורז': 1000.0,
        '1.000 גרם אורז': 1000.0,
        '1,000גרם אורז': 1000.0,
        '1,000 מל חלב': 1000.0,
        '2.500 ק״ג אורז': 2500.0,
        '1,5 ק״ג אורז': 1500.0,
        '0,250 ק״ג אורז': 250.0,
      };
      grams.forEach((text, g) {
        expect(_items(text).single.grams, closeTo(g, 1e-6), reason: text);
      });
    });

    test('hyphenated and glued teens', () {
      const counts = {
        'אחד-עשר ביצים': 11.0,
        'שתים־עשרה ביצים': 12.0,
        'שלושהעשר ביצים': 13.0,
        'אחתעשרה ביצים': 11.0,
        'אחד עשר ביצים': 11.0,
      };
      counts.forEach((text, n) {
        final r = _items(text).single;
        expect(r.quantity, n, reason: text);
        expect(_key(r), 'egg', reason: text);
      });
    });

    test('N אלף', () {
      expect(_items('2 אלף גרם אורז').single.grams, 2000);
      expect(_items('אלפיים גרם אורז').single.grams, 2000);
      expect(_items('אלף גרם אורז').single.grams, 1000);
    });

    test('abbreviation after the food, even at the end', () {
      for (final t in ['סוכר 3 כ׳', "סוכר 3 כ'", 'סוכר 3 כ׳, ביצה']) {
        final r = _items(t).first;
        expect(r.unit, MeasureUnit.tablespoon, reason: t);
        expect(r.quantity, 3, reason: t);
      }
    });

    test('Arabic-Indic and Persian digits', () {
      expect(_items('٣ ביצים').single.quantity, 3);
      expect(_items('۳ ביצים').single.quantity, 3);
      expect(_items('١٫٥ כוסות אורז').single.quantity, 1.5);
      expect(translateHebrew('\u0663 ביצים'), translateHebrew('3 ביצים'));
    });

    test('"או" keeps both items and flags them', () {
      final r = _items('אורז או עוף');
      expect(r, hasLength(2));
      expect(r.every((i) => i.phrase.isAlternative && i.needsLook), isTrue);
      expect(_items('2 או 3 ביצים').single.quantity, 3);
    });

    test('ב before another food is two items', () {
      for (final t in ['פיתה בחומוס', 'אורז בעדשים', '2 פרוסות לחם בגבינה']) {
        expect(_items(t), hasLength(2), reason: t);
      }
      final r = _items('2 פרוסות לחם בגבינה');
      expect(r[0].quantity, 2);
      expect(_key(r[0]), 'white_bread');
      // a food that merely starts with ב is untouched
      expect(_items('במבה'), hasLength(1));
      expect(_items('בשר'), hasLength(1));
      expect(_items('טונה במים'), hasLength(1));
    });

    test('ב before a sauce, topping or cooking word stays one item', () {
      const grams = {
        'עוף ברוטב 200 גרם': 200.0,
        'אורז ברוטב': null,
        'פסטה ברוטב 150 גרם': 150.0,
        'פסטה בשמנת': null,
        'יוגורט בפירות': null,
        'ביצה בעין': null,
        'פירה בחמאה 200 גרם': 200.0,
        'עוף בתנור 200 גרם': 200.0,
        'דג בגריל': null,
        'טונה בשמן': null,
      };
      grams.forEach((t, g) {
        final r = _items(t);
        expect(r, hasLength(1), reason: t);
        if (g != null) expect(r.single.grams, g, reason: t);
      });
      expect(_key(_items('פסטה ברוטב 150 גרם').single), 'pasta');
      expect(_key(_items('עוף ברוטב 200 גרם').single), 'chicken_breast');
    });

    test('ב still splits a carrier or a real side', () {
      expect(_items('שניצל בפיתה').map(_key), ['schnitzel', 'pita']);
      expect(_items('פלאפל בפיתה').map(_key), ['falafel', 'pita']);
      expect(_items('לחם בחמאה').map(_key), ['white_bread', 'butter']);
      expect(_items('2 פיתות בחומוס').map(_key), ['pita', 'hummus']);
      expect(_items('אורז בעדשים'), hasLength(2));
    });

    test('a slice amount after "cheese in bread" goes to the bread', () {
      final r = _items('גבינה בלחם 2 פרוסות');
      expect(r.map(_key), ['yellow_cheese', 'white_bread']);
      expect(r[1].quantity, 2);
      expect(r[0].grams, isNot(r[1].grams));
      final b = _items('לחם בגבינה 2 פרוסות');
      expect(b.map(_key), ['white_bread', 'yellow_cheese']);
      expect(b.first.quantity, 2);
    });

    test('a bare count after "food in carrier" goes to the carrier', () {
      for (final (t, k, n) in [
        ('בשר בפיתה 2', 'pita', 2),
        ('שניצל בפיתה 2', 'pita', 2),
        ('פלאפל בפיתה 3', 'pita', 3),
      ]) {
        final r = _items(t);
        expect(r, hasLength(2), reason: t);
        expect(_key(r[1]), k, reason: t);
        expect(r[1].quantity, n, reason: t);
        expect(r[0].quantity, 1, reason: t);
      }
      final w = _items('עוף בפיתה 200 גרם');
      expect(w[0].grams, 200);
      expect(w[1].quantity, 1);
      final h = _items('פיתה בחומוס 2');
      expect(h.map(_key), ['pita', 'hummus']);
      expect(h[0].quantity, 2);
      final p = _items('אפונה בטחינה 2 יחידות');
      expect(p.first.quantity, 2);
    });

    test('בלי / ללא drop what follows', () {
      expect(_items('קפה בלי סוכר'), hasLength(1));
      expect(_items('קפה ללא סוכר וחלב'), hasLength(2));
    });

    test('bags and packs', () {
      final r = _items('שקית במבה').single;
      expect(r.unit, MeasureUnit.serving);
      expect(_key(r), 'bamba');
    });

    test('cooking word after the amount', () {
      final r = _items('פסטה 200 גרם מבושלת');
      expect(r, hasLength(1));
      expect(r.single.grams, 200);
    });

    test('water', () {
      expect(_key(_items('כוס מים').single), 'water');
      expect(_items('כוס מים').single.grams, 240);
    });

    test('translating twice is the same as once', () {
      for (final t in [
        '1,000 גרם אורז',
        'אחד-עשר ביצים',
        'סוכר 3 כ׳',
        'אורז או עוף בלי סוכר',
        '٣ ביצים',
      ]) {
        final once = translateHebrew(t);
        expect(translateHebrew(once), once, reason: t);
      }
    });
  });

  group('meal parsing sweep 2 (Hebrew)', () {
    test('"ג" is grams, with or without a geresh', () {
      for (final t in ['200 ג חזה עוף', "200 ג' חזה עוף", 'חזה עוף 200 ג']) {
        final r = _items(t).single;
        expect((r.quantity, r.unit), (200.0, MeasureUnit.gram), reason: t);
      }
    });

    test('ranges', () {
      expect(_items('2 עד 3 ביצים').single.quantity, 2.5);
      expect(_items('100-150 גרם אורז').single.grams, 125);
    });

    test('tea', () {
      expect(_key(_items('תה').single), 'tea');
      expect(_items('תה עם סוכר'), hasLength(2));
      expect(_items('תה בלי סוכר'), hasLength(1));
    });

    test('a slash between foods', () {
      expect(_items('אורז/עוף'), hasLength(2));
    });
  });
}
