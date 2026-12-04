import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/food/describe/builtin_foods.dart';
import 'package:nutrition_app/features/food/describe/describe_engine.dart';
import 'package:nutrition_app/features/food/describe/describe_memory.dart';
import 'package:nutrition_app/features/food/describe/food_matcher.dart';
import 'package:nutrition_app/features/food/describe/hebrew_text.dart';
import 'package:nutrition_app/features/food/describe/meal_text_parser.dart';
import 'package:nutrition_app/features/food/describe/unit_weights.dart';

// More built-in foods, amounts in calories, list numbering, a minus sign and
// unseparated food lists.

final _engine = DescribeEngine([
  for (final b in builtinFoods) FoodCandidate.builtin(b),
], DescribeMemory.empty);

ParseResult _parse(String t) => _engine.parse(t);
List<ParsedItem> _items(String t) => _parse(t).items;
String? _key(ParsedItem i) => i.match?.candidate.builtinKey;
List<String?> _keys(String t) => _items(t).map(_key).toList();

void main() {
  group('more built-in foods', () {
    const foods = {
      'beer': 'beer',
      'red wine': 'red_wine',
      'wine': 'red_wine',
      'white wine': 'white_wine',
      'sushi': 'sushi',
      'sushi roll': 'sushi',
      'cake': 'cake',
      'chocolate cake': 'cake',
      'burger': 'burger',
      'hamburger': 'burger',
      'sandwich': 'sandwich',
      'vegetable soup': 'vegetable_soup',
      'soup': 'vegetable_soup',
      'chicken soup': 'chicken_soup',
      'bissli': 'bissli',
      'burekas': 'burekas',
      'ketchup': 'ketchup',
      'corn': 'corn',
      'peas': 'peas',
      'cabbage': 'cabbage',
      'eggplant': 'eggplant',
      'garlic': 'garlic',
      'lemon': 'lemon',
      'sunflower seeds': 'sunflower_seeds',
      'protein shake': 'protein_shake',
      'בירה': 'beer',
      'יין': 'red_wine',
      'יין אדום': 'red_wine',
      'יין לבן': 'white_wine',
      'סושי': 'sushi',
      'עוגה': 'cake',
      'עוגת שוקולד': 'cake',
      'המבורגר': 'burger',
      'כריך': 'sandwich',
      "סנדוויץ'": 'sandwich',
      'מרק ירקות': 'vegetable_soup',
      'מרק': 'vegetable_soup',
      'מרק עוף': 'chicken_soup',
      'ביסלי': 'bissli',
      'בורקס': 'burekas',
      'בורקס גבינה': 'burekas',
      'קטשופ': 'ketchup',
      'תירס': 'corn',
      'אפונה': 'peas',
      'כרוב': 'cabbage',
      'חציל': 'eggplant',
      'שום': 'garlic',
      'לימון': 'lemon',
      'גרעיני חמניה': 'sunflower_seeds',
      'שייק חלבון': 'protein_shake',
      'טופו': 'tofu',
      'סוכר': 'sugar',
      'חמאה': 'butter',
    };
    foods.forEach((said, key) {
      test('"$said" is $key', () {
        final items = _items(said);
        expect(items, hasLength(1));
        expect(_key(items.single), key);
      });
    });

    test('typical servings and a beer by the can', () {
      expect(_items('2 beers').single.grams, 660);
      expect(_items('glass of wine').single.grams, 150);
      expect(_items('2 cloves garlic').single.grams, 6);
      expect(_items('2 לימונים').single.match, isNotNull);
    });

    test('wine, beer and soup do not take their neighbours', () {
      expect(_key(_items('red wine').single), isNot('bell_pepper'));
      expect(_key(_items('vegetable soup').single), isNot('canola_oil'));
      expect(_key(_items('sushi roll').single), isNot('bread_roll'));
    });

    test('whey powder is not a ready protein shake', () {
      expect(_keys('whey'), ['whey']);
      expect(_keys('אבקת חלבון'), ['whey']);
      expect(_keys('protein shake'), ['protein_shake']);
    });
  });

  group('wrong matches', () {
    test('cake is cake, not a rice cake', () {
      expect(_keys('cake'), ['cake']);
      expect(_items('cake').single.match!.isConfident, isTrue);
      expect(_keys('rice cake'), ['rice_cake']);
      expect(_keys('2 rice cakes'), ['rice_cake']);
      expect(_keys('lemon cake'), isNot(['rice_cake']));
    });

    test('milk 5% is not milk chocolate', () {
      for (final t in ['milk 5%', 'milk 2%', 'milk 5 %']) {
        final item = _items(t).single;
        expect(_key(item), 'milk_3', reason: t);
        // No 5% milk exists: a guess to look at.
        expect(item.match!.isConfident, isFalse, reason: t);
        expect(item.needsLook, isTrue, reason: t);
      }
      expect(_keys('milk 3%'), ['milk_3']);
      expect(_keys('milk 1%'), ['milk_1']);
      expect(_keys('milk chocolate'), ['milk_chocolate']);
      expect(_keys('dark chocolate 70%'), ['dark_chocolate']);
      expect(_keys('yogurt 3%'), ['yogurt']);
    });

    test('big mac is not a confident match', () {
      final item = _items('big mac').single;
      expect(item.match?.isConfident ?? false, isFalse);
      expect(item.needsLook, isTrue);
      expect(_key(item), isNot('burger'));
    });

    test(
      'a word that is only the start of an alias never matches confidently',
      () {
        expect(_keys('ham'), ['ham']);
        expect(_keys('turkey ham'), ['ham']);
        expect(_keys('hamburger'), ['burger']);
        for (final t in ['mac', 'hamb']) {
          for (final item in _items(t)) {
            expect(item.match?.isConfident ?? false, isFalse, reason: t);
          }
        }
      },
    );

    test('lemon and pomegranate stay apart', () {
      expect(_keys('לימון'), ['lemon']);
      expect(_keys('רימון'), ['pomegranate']);
      expect(_keys('2 לימונים'), ['lemon']);
      expect(_keys('לימונים'), ['lemon']);
    });

    test('a food with the word in its name still prefixes in Hebrew', () {
      expect(_keys('בכרוב'), ['cabbage']);
      expect(_keys('ולימון'), ['lemon']);
      expect(_keys('ביצים ובירה'), ['egg', 'beer']);
    });
  });

  group('amounts in calories', () {
    void expectKcal(String text, String key, double kcal) {
      final item = _items(text).single;
      expect(_key(item), key, reason: text);
      final per100 = builtinByKey(key)!.kcal;
      expect(item.grams, closeTo(kcal / per100 * 100, 0.001), reason: text);
      expect(item.macros!.kcal, closeTo(kcal, 0.001), reason: text);
      expect(item.estimate!.confidence, WeightConfidence.guess);
      expect(item.gramsExplanation, contains('kcal'));
      expect(item.gramsExplanation, contains('rough guess'));
      // Flagged as an estimate.
      expect(item.needsLook, isTrue, reason: text);
      expect(item.unit, MeasureUnit.gram, reason: text);
    }

    test('English, before and after the food', () {
      expectKcal('200 kcal chocolate', 'milk_chocolate', 200);
      expectKcal('chocolate 200 kcal', 'milk_chocolate', 200);
      expectKcal('200 calories chocolate', 'milk_chocolate', 200);
      expectKcal('200cal chocolate', 'milk_chocolate', 200);
      expectKcal('chocolate 200 calories', 'milk_chocolate', 200);
      expectKcal('300 calories rice', 'white_rice', 300);
      expectKcal('200 kcal of rice', 'white_rice', 200);
      expectKcal('200 KCAL bread', 'white_bread', 200);
      expectKcal('2 x 100 kcal bread', 'white_bread', 200);
    });

    test('Hebrew', () {
      expectKcal('300 קלוריות שוקולד', 'milk_chocolate', 300);
      expectKcal('שוקולד 200 קלוריות', 'milk_chocolate', 200);
      expectKcal("150 קל' לחם", 'white_bread', 150);
      expectKcal('150 קל לחם', 'white_bread', 150);
      expectKcal("שוקולד 150 קל'", 'milk_chocolate', 150);
    });

    test('the explanation is shown in Hebrew too', () {
      final e = _items('200 קלוריות שוקולד').single.gramsExplanation!;
      final he = hebrewExplanation(e);
      expect(he, contains('קלוריות'));
      expect(he, contains('הערכה גסה'));
      expect(he, isNot(contains('kcal')));
    });

    test('a calorie amount is not a unit', () {
      expect(unitFromWord('kcal'), isNull);
      expect(unitFromWord('cal'), isNull);
      for (final u in MeasureUnit.values) {
        expect(u.name, isNot(contains('cal')));
      }
    });

    test('no food or a food with no calories stays not understood', () {
      for (final t in ['200 kcal', '100 cal', '100 קלוריות']) {
        final r = _parse(t);
        expect(r.items, isEmpty, reason: t);
        expect(r.unrecognized, hasLength(1), reason: t);
      }
      final water = _items('100 kcal water').single;
      expect(water.match, isNull);
      expect(water.needsLook, isTrue);
      expect(_items('100 kcal unknownfood').single.match, isNull);
      expect(_items('100 קלוריות מים').single.match, isNull);
    });

    test('another food converts again', () {
      final item = _items('200 kcal chocolate').single;
      final rice = FoodCandidate.builtin(builtinByKey('white_rice')!);
      final r = _engine.estimatePhrase(rice, item.phrase);
      expect(r.unit, MeasureUnit.gram);
      expect(r.estimate.grams, closeTo(200 / 130 * 100, 0.5));
    });

    test('grams, cups and a bare "קל" keep their meaning', () {
      expect(_items('200 g rice').single.grams, 200);
      expect(_items('1 cup rice').single.grams, 160);
      expect(_items('rice 200').single.grams, 200);
      expect(_parse('2 קל').items, isEmpty);
      expect(_items('קולה קל').single.phrase.kcalAmount, isNull);
    });
  });

  group('a minus sign', () {
    test('glued to the first number the amount is not read as positive', () {
      for (final t in [
        '-2 eggs',
        '-3 apples',
        '-200g rice',
        '-2.5 cups rice',
      ]) {
        final r = _parse(t);
        expect(r.items, isEmpty, reason: t);
        expect(r.unrecognized, [isNotEmpty], reason: t);
      }
    });

    test('a separator or bullet stays one', () {
      expect(_items('rice - 200g').single.grams, 200);
      expect(_items('rice -200g').single.grams, 200);
      expect(_items('- 2 eggs').single.quantity, 2);
      expect(_items('1-2 eggs').single.quantity, 1.5);
      expect(_items('rice - 200 g, chicken - 100 g').map((i) => i.grams), [
        200,
        100,
      ]);
    });

    test('a negative item among others does not hide them', () {
      final r = _parse('2 eggs, -3 toast');
      expect(r.items, hasLength(1));
      expect(r.items.single.quantity, 2);
      expect(r.unrecognized, ['-3 toast']);
    });
  });

  group('list numbering', () {
    test('a marker is dropped, not read as an item or an amount', () {
      for (final t in ['1. egg', '1) egg', '1)egg']) {
        final r = _parse(t);
        expect(r.unrecognized, isEmpty, reason: t);
        final i = r.items.single;
        expect(_key(i), 'egg', reason: t);
        expect(i.phrase.quantityGiven, isFalse, reason: t);
        expect(i.grams, 50, reason: t);
      }
      final h = _parse('2. לחם');
      expect(h.unrecognized, isEmpty);
      expect(_key(h.items.single), 'white_bread');
      expect(h.items.single.phrase.quantityGiven, isFalse);
      expect(_parse('2) chicken').items.single.quantity, 1);
    });

    test('numbered lines and one-line lists', () {
      for (final t in [
        '1. rice\n2. chicken\n3. salad',
        '1. rice 2. chicken 3. salad',
        '1) rice; 2) chicken; 3) salad',
      ]) {
        final r = _parse(t);
        expect(r.unrecognized, isEmpty, reason: t);
        expect(_keys(t), ['white_rice', 'chicken_breast', 'israeli_salad']);
        expect(r.items.every((i) => !i.phrase.quantityGiven), isTrue);
      }
      expect(_items('1. 2 eggs').single.quantity, 2);
      expect(_items('10. banana').single.quantity, 1);
    });

    test('amounts are unchanged', () {
      expect(_items('1 egg').single.quantity, 1);
      expect(_items('1.5 cups rice').single.grams, 240);
      expect(_items('1,5 cups rice').single.grams, 240);
      expect(_items('2 eggs. 3 toast').map((i) => i.quantity), [2, 3]);
      expect(_items('rice 200. chicken 100').map((i) => i.grams), [200, 100]);
    });
  });

  group('unseparated food lists', () {
    test('every word a different food: separate items', () {
      expect(_keys('banana apple orange'), ['banana', 'apple', 'orange']);
      expect(_keys('apple banana'), ['apple', 'banana']);
      expect(_keys('אורז עוף סלט'), [
        'white_rice',
        'chicken_breast',
        'israeli_salad',
      ]);
      expect(_keys('אורז עוף'), ['white_rice', 'chicken_breast']);
      expect(_keys('תפוח בננה תפוז'), ['apple', 'banana', 'orange']);
      expect(_keys('rice chicken salad'), [
        'white_rice',
        'chicken_breast',
        'israeli_salad',
      ]);
      expect(_keys('banana, apple orange'), ['banana', 'apple', 'orange']);
      expect(_keys('לחם גבינה'), ['white_bread', 'yellow_cheese']);
    });

    test('the split items have default amounts and own keys', () {
      final items = _items('banana apple orange');
      expect(items.map((i) => i.phrase.quantityGiven), everyElement(isFalse));
      expect(items.map((i) => i.key).toSet(), hasLength(3));
      expect(items.map((i) => i.foodPhrase), ['banana', 'apple', 'orange']);
    });

    test('multi-word foods are never split', () {
      const names = {
        'cottage cheese': 'cottage_5',
        'olive oil': 'olive_oil',
        'peanut butter': 'peanut_butter',
        'sweet potato': 'sweet_potato',
        'ice cream': 'ice_cream',
        'egg white': 'egg_white',
        'hot dog': 'hot_dog',
        'cream cheese': 'cream_cheese',
        'almond milk': 'almond_milk',
        'milk chocolate': 'milk_chocolate',
        'brown rice': 'brown_rice',
        'חזה עוף': 'chicken_breast',
        'אורז מלא': 'brown_rice',
        'שמן זית': 'olive_oil',
        'חמאת בוטנים': 'peanut_butter',
        'גבינה לבנה': 'white_cheese_5',
        'גבינת שמנת': 'cream_cheese',
        'שוקולד חלב': 'milk_chocolate',
        'תפוח אדמה': 'potato',
        'מרק עוף': 'chicken_soup',
        'מרק ירקות': 'vegetable_soup',
        'ביצה קשה': 'egg',
        'קפה הפוך': 'coffee_milk',
      };
      names.forEach((said, key) {
        final items = _items(said);
        expect(items, hasLength(1), reason: said);
        expect(_key(items.single), key, reason: said);
      });
    });

    test('names that hold two of the words, and dishes, stay whole', () {
      expect(_items('peanut butter jam'), hasLength(1));
      expect(_items('chocolate milk'), hasLength(1));
      expect(_items('tuna salad'), hasLength(1));
      expect(_items('סלט טונה'), hasLength(1));
      expect(_items('chicken sandwich'), hasLength(1));
      expect(_items('cheese pizza'), hasLength(1));
      expect(_items('tomato soup'), hasLength(1));
      expect(_items('lemon juice'), hasLength(1));
      expect(_items('עוף ברוטב'), hasLength(1));
      expect(_items('ביצה בעין'), hasLength(1));
      expect(_items('garlic bread'), hasLength(1));
      expect(_items('עוגיות שוקולד'), hasLength(1));
      expect(_items('banana cake'), hasLength(1));
      expect(_items('sweet potato fries'), hasLength(1));
    });

    test('an amount, an or, or an unknown word keeps one phrase', () {
      expect(_items('2 banana apple'), hasLength(1));
      expect(_items('banana apple 2'), hasLength(1));
      expect(_items('banana or apple'), hasLength(2));
      expect(_items('apple xyzfood'), hasLength(1));
      expect(_items('white rice chicken'), hasLength(1));
      expect(_items('אורז לבן עוף'), hasLength(1));
      expect(_items('eggs eggs'), hasLength(1));
    });
  });

  group('snack brands with a flavour stay the snack', () {
    test('bissli and bamba with a flavour are one item', () {
      for (final t in [
        'ביסלי בצל',
        'ביסלי גריל',
        'ביסלי פיצה',
        'ביסלי בטטה',
        'bissli onion',
        'bissli pizza',
        'onion bissli',
      ]) {
        final items = _items(t);
        expect(items, hasLength(1), reason: t);
        expect(_key(items.single), 'bissli', reason: t);
      }
      expect(_keys('במבה בצל'), ['bamba']);
    });
  });

  group('compound names keep their head word', () {
    void one(String text, String? key) {
      final items = _items(text);
      expect(items, hasLength(1), reason: text);
      expect(_key(items.single), key, reason: text);
    }

    test('the flavour or ingredient food does not win', () {
      one('corn tortilla', 'tortilla');
      one('tomato ketchup', 'ketchup');
      one('lemon cake', 'cake');
      one('burger bun', 'bread_roll');
      one('garlic powder', 'garlic');
      one('lemon tea', 'tea');
      one('sunflower butter', 'butter');
      one('sunflower seed oil', 'olive_oil');
      one('corn chips', 'fries');
      one('pea protein', 'whey');
      one('veggie burger', 'burger');
      one('קטשופ עגבניות', 'ketchup');
      one('עוגת לימון', 'cake');
      one('אבקת שום', 'garlic');
      one('לחמניית המבורגר', 'bread_roll');
    });

    test('names of no known food are flagged, not the modifier', () {
      for (final t in [
        'red wine vinegar',
        'white wine vinegar',
        'wine gum',
        'rice wine',
        'ginger beer',
        'root beer',
        'beer battered fish',
        'lemon curd',
        'corn syrup',
        'יין אורז',
        'חומץ יין',
        'חומץ יין אדום',
      ]) {
        final items = _items(t);
        expect(items, hasLength(lessThanOrEqualTo(1)), reason: t);
        for (final i in items) {
          expect(
            {'red_wine', 'white_wine', 'beer', 'white_rice', 'corn', 'lemon'},
            isNot(contains(_key(i))),
            reason: t,
          );
          expect(i.needsLook, isTrue, reason: t);
        }
      }
    });

    test('a flavour food that does not fit leaves the rest alone', () {
      one('protein powder scoop', 'whey');
      one('דג בלימון', 'salmon');
      one('אבקת קקאו', 'whey');
    });

    test('soups made of one vegetable are flagged, not silently converted', () {
      for (final t in [
        'tomato soup',
        'onion soup',
        'lentil soup',
        'מרק עדשים',
      ]) {
        final items = _items(t);
        expect(items, hasLength(1), reason: t);
        expect(items.single.needsLook, isTrue, reason: t);
      }
    });

    test('lemon water is not lemon plus water', () {
      final items = _items('lemon water');
      expect(items, hasLength(1));
      expect(_key(items.single), isNot('lemon'));
    });

    test('plain wine, beer, corn and lemon still match', () {
      expect(_keys('red wine'), ['red_wine']);
      expect(_keys('beer'), ['beer']);
      expect(_keys('corn'), ['corn']);
      expect(_keys('lemon'), ['lemon']);
      expect(_keys('lemon juice 200 ml'), isNot(contains('lemon')));
    });
  });

  group('calories for foods with almost none', () {
    test('coffee, tea, diet cola and cucumber get no absurd amount', () {
      for (final t in [
        '200 kcal coffee',
        '100 kcal cola zero',
        '200 kcal tea',
        '200 kcal cucumber',
        'קפה 100 קל',
      ]) {
        final items = _items(t);
        expect(items, hasLength(1), reason: t);
        expect(items.single.match, isNull, reason: t);
        expect(items.single.grams, isNull, reason: t);
        expect(items.single.needsLook, isTrue, reason: t);
      }
    });

    test('picking another food for it does not divide by almost nothing', () {
      final item = _items('200 kcal chocolate').single;
      final coffee = FoodCandidate.builtin(builtinByKey('coffee_black')!);
      expect(_engine.estimatePhrase(coffee, item.phrase).estimate.grams, 0);
    });

    test('kcal-derived grams are capped and flagged', () {
      final item = _items('90000 kcal olive oil').single;
      expect(item.grams, lessThanOrEqualTo(DescribeEngine.maxKcalGrams));
      expect(item.needsLook, isTrue);
      expect(item.gramsExplanation, contains('capped'));
    });
  });

  group('a calorie number next to an amount is shown, not dropped', () {
    test('2 eggs 200 kcal keeps the eggs and shows the calories', () {
      for (final t in [
        '2 eggs 200 kcal',
        '3 slices bread 250 kcal',
        '200 g chicken 300 kcal',
        '2 ביצים 200 קל',
      ]) {
        final r = _parse(t);
        expect(r.items, hasLength(1), reason: t);
        expect(r.unrecognized, hasLength(1), reason: t);
        expect(r.unrecognized.single, contains('kcal'), reason: t);
      }
      expect(_items('2 eggs 200 kcal').single.grams, 100);
    });
  });

  group('bottles, seasoned dishes and clove counts', () {
    void one(String text, String key, double grams) {
      final items = _items(text);
      expect(items, hasLength(1), reason: text);
      expect(_key(items.single), key, reason: text);
      expect(items.single.grams, grams, reason: text);
    }

    test('a bottle of wine is wine, never beer', () {
      for (final t in [
        'בקבוק יין',
        'bottle of wine',
        'wine bottle',
        'wine 1 bottle',
      ]) {
        one(t, 'red_wine', 750);
      }
      expect(_keys('בקבוק יין'), isNot(contains('beer')));
    });

    test('a bottle of beer is one 330 g beer', () {
      for (final t in ['בקבוק בירה', 'bottle of beer', 'beer bottle']) {
        one(t, 'beer', 330);
      }
      one('two bottles of beer', 'beer', 660);
      one('שני בקבוקי בירה', 'beer', 660);
    });

    test('בקבוק alone is not a food', () {
      expect(_items('בקבוק').where((i) => i.match != null), isEmpty);
    });

    test('seasonings before a main dish stay one item', () {
      for (final t in [
        'lemon pepper chicken',
        'garlic lemon chicken',
        'lemon garlic chicken',
        'lemon pepper salmon',
        'honey garlic chicken',
      ]) {
        expect(_items(t), hasLength(1), reason: t);
      }
      expect(_keys('banana apple orange'), hasLength(3));
    });

    test('a clove count after the food belongs to it', () {
      for (final t in ['garlic 3 cloves', 'שום 3 שיניים']) {
        one(t, 'garlic', 9);
      }
      one('garlic 1 clove', 'garlic', 3);
      one('3 cloves', 'garlic', 9);
    });

    test('other count units after a food stay one item', () {
      for (final t in [
        'bread 2 slices',
        'eggs 2 pieces',
        'rice 1 bowl',
        'salad 1 plate',
        'cola 1 can',
        'יוגורט 2 כוסות',
        'לחם 2 פרוסות',
      ]) {
        expect(_items(t), hasLength(1), reason: t);
      }
    });
  });

  group('nutrition values add up', () {
    test('lemon and protein shake kcal match their macros', () {
      for (final key in ['lemon', 'protein_shake']) {
        final f = builtinByKey(key)!;
        final fromMacros = f.proteinG * 4 + f.carbsG * 4 + f.fatG * 9;
        expect(f.kcal, closeTo(fromMacros, 3), reason: key);
      }
    });
  });

  group('colour and adjective words are not foods in a list', () {
    const single = {
      'red onion': 'onion',
      'בצל אדום': 'onion',
      'red apple': 'apple',
      'תפוח אדום': 'apple',
      'green apple lettuce': 'apple',
      'green beans': null,
      'black pepper coffee': null,
      'פלפל שחור': null,
      'פלפל ירוק': 'bell_pepper',
      'ענבים שחורים': 'grapes',
      'ענבים ירוקים': 'grapes',
      'white beans': null,
      'hot pepper': null,
      'yellow pepper': 'bell_pepper',
      'plain yogurt': 'yogurt',
      'raw carrot': 'carrot',
      'sweet potato': null,
    };
    single.forEach((text, key) {
      test(text, () {
        final items = _items(text);
        expect(items.length, lessThanOrEqualTo(1), reason: text);
        if (key != null) expect(_key(items.single), key);
      });
    });

    test('intended splits still work', () {
      expect(_items('banana apple orange'), hasLength(3));
      expect(_items('תפוח בננה תפוז'), hasLength(3));
      expect(_items('אורז עוף סלט'), hasLength(3));
      expect(_items('לחם גבינה'), hasLength(2));
      expect(_items('rice chicken salad'), hasLength(3));
      expect(_items('burger and fries'), hasLength(2));
    });
  });

  group('bottle', () {
    test('a lone bottle shows the typed word', () {
      expect(_parse('בקבוק').unrecognized, ['בקבוק']);
      expect(_parse('bottle').unrecognized, ['bottle']);
    });

    test('a trailing count goes with a leading bottle', () {
      expect(_items('bottle water 2').single.grams, 1000);
      expect(_items('בקבוק מים 2').single.grams, 1000);
    });

    test('the Hebrew label exists', () {
      expect(hebrewUnitLabel('bottle', 1), 'בקבוק');
      expect(hebrewUnitLabel('bottles', 2), 'בקבוקים');
    });
  });

  group('plant milks and nut butters stay one item', () {
    test('a plant compound is never split into its words', () {
      for (final t in [
        'oat milk',
        'milk oat',
        'soy milk',
        'coconut milk',
        'hazelnut milk',
        'cashew milk',
        'pea milk',
        'oat drink',
        'oat cream',
        'soy yogurt',
        'coconut yogurt',
        'peanut butter',
        'almond butter',
        'cashew butter',
        'hazelnut butter',
        'sunflower butter',
        'coconut oil',
        'peanut oil',
        'oat flour',
        'חלב שיבולת שועל',
        'חלב אורז',
        'חלב סויה',
        'חלב קוקוס',
        'חלב אגוזים',
        'יוגורט סויה',
        'חמאת בוטנים',
        'חמאת קשיו',
        'שמן קוקוס',
      ]) {
        expect(_items(t), hasLength(1), reason: t);
        expect(_parse(t).unrecognized, isEmpty, reason: t);
      }
    });

    test('an oat milk guess is flagged, not exact', () {
      final i = _items('oat milk').single;
      expect(i.needsLook, isTrue);
      expect(i.grams, 100);
    });

    test('an existing food still matches', () {
      expect(_keys('almond milk'), ['almond_milk']);
      expect(_keys('חלב שקדים'), ['almond_milk']);
    });

    test('inside a longer list the compound stays whole', () {
      expect(_items('sweet potato + oat milk'), hasLength(2));
      expect(_items('oat milk banana'), hasLength(1));
      expect(_items('banana oat milk'), hasLength(1));
    });

    test('a bare unit and a count shows as typed', () {
      expect(_parse('bottle 2').items, isEmpty);
      expect(_parse('bottle 2').unrecognized, ['bottle 2']);
      expect(_parse('בקבוק 2').unrecognized, ['בקבוק 2']);
      expect(_items('bottle water 2').single.grams, 1000);
    });
  });
}
