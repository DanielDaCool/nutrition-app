/// Puts the parser, matcher, unit weights and memory together: text in,
/// items with a food, grams and nutrition out.
///
/// Pure Dart: no Flutter or DB imports.
library;

import '../../../domain/models.dart';
import '../nutrition_math.dart';
import 'compound_guard.dart';
import 'describe_memory.dart';
import 'food_matcher.dart';
import 'food_text.dart';
import 'hebrew_text.dart' show hasHebrew;
import 'meal_text_parser.dart';
import 'unit_weights.dart';

/// One understood (or not understood) item of the text.
class ParsedItem {
  const ParsedItem({
    required this.key,
    required this.phrase,
    required this.matches,
    this.match,
    this.estimate,
    this.countedAsPieces = false,
  });

  /// Stable while the phrase's text stays the same, so edits to this item
  /// survive re-parsing as the user keeps typing.
  final String key;
  final ParsedPhrase phrase;

  /// Ranked foods for the phrase, best first (may be empty).
  final List<FoodMatch> matches;

  /// The food used, or null when nothing fit well enough.
  final FoodMatch? match;

  /// Grams for [match]; null when there is no match.
  final GramsEstimate? estimate;

  /// A bare number the parser took as grams ("25 almonds") was counted as
  /// pieces for [match] instead; [unit] says so.
  final bool countedAsPieces;

  String get originalText => phrase.original;
  double get quantity => phrase.quantity;

  /// The unit [estimate] used: what was said, or pieces when counted so.
  MeasureUnit? get unit => countedAsPieces ? MeasureUnit.piece : phrase.unit;
  String get foodPhrase => phrase.foodText;
  double? get grams => estimate?.grams;
  String? get gramsExplanation => estimate?.explanation;

  /// Worth a second look: no confident food, a guessed weight, or an amount
  /// big enough that it's probably misread ("10 bamba" as ten bags), an
  /// amount of zero, one side of an "or", or a food with no amount that came
  /// out as a few grams ("almonds" as one nut).
  bool get needsLook =>
      match == null ||
      !match!.isConfident ||
      estimate?.confidence == WeightConfidence.guess ||
      (macros?.kcal ?? 0) > suspiciousKcal ||
      phrase.isAlternative ||
      (phrase.quantityGiven && phrase.quantity <= 0) ||
      (!phrase.quantityGiven && (grams ?? double.infinity) < 10);

  /// One item above this many kcal gets a "check this" hint.
  static const suspiciousKcal = 1000.0;

  /// Nutrition of [grams] of the matched food.
  Macros? get macros => match == null || estimate == null
      ? null
      : macrosForGrams(match!.candidate.per100g, estimate!.grams);
}

/// The whole text, understood.
class ParseResult {
  const ParseResult({required this.items, this.unrecognized = const []});

  static const empty = ParseResult(items: []);

  final List<ParsedItem> items;

  /// Parts with an amount but no food words, e.g. "200g".
  final List<String> unrecognized;
}

/// Parses meal descriptions against a fixed set of foods and memory.
class DescribeEngine {
  DescribeEngine(List<FoodCandidate> candidates, this.memory)
    : matcher = FoodMatcher(candidates),
      _keepTogether = {
        for (final c in candidates)
          for (final n in [c.name, ...c.aliases])
            if (n.contains(' with ') ||
                n.contains(' and ') ||
                n.contains(' עם '))
              n.toLowerCase(),
      };

  final FoodMatcher matcher;
  final DescribeMemory memory;
  final Set<String> _keepTogether;

  /// Understands [text].
  ParseResult parse(String text) {
    final parsed = parseMealText(text, keepTogether: _keepTogether);
    final items = <ParsedItem>[];
    final unrecognized = <String>[];
    final seen = <String, int>{};
    for (final phrase in parsed.phrases) {
      for (final p in _splitFoodList(phrase)) {
        if (p.foodText.isEmpty) {
          unrecognized.add(p.original);
          continue;
        }
        final base = normalizePhrase(p.original);
        final n = seen[base] = (seen[base] ?? 0) + 1;
        items.add(_item('$base#$n', p));
      }
    }
    return ParseResult(items: items, unrecognized: unrecognized);
  }

  /// "banana apple orange" with no amount and no separator: when every word
  /// alone is a different food, and no food's name holds two of them (that
  /// would be "olive oil", "cottage cheese", "peanut butter jam"), these are
  /// separate items. Anything less sure is left as one phrase: an invented
  /// split is worse than a flagged guess.
  List<ParsedPhrase> _splitFoodList(ParsedPhrase p) {
    if (p.quantityGiven || p.isAlternative || p.kcalAmount != null) return [p];
    final words = p.foodText.split(' ');
    if (words.length < 2 || words.length > 6) return [p];
    if (words.length == 2 && words.any(_saladWords.contains)) return [p];
    if (blocksFoodListSplit(p.foodText)) return [p];
    // "lemon pepper chicken": seasonings in front of a main dish describe it.
    if (_flavourWords.containsAll(words.take(words.length - 1)) &&
        _mainDishWords.contains(words.last)) {
      return [
        ParsedPhrase(
          original: p.original,
          quantity: p.quantity,
          unit: p.unit,
          foodText: words.last,
          quantityGiven: p.quantityGiven,
          numberAfterFood: p.numberAfterFood,
          gramsAssumed: p.gramsAssumed,
        ),
      ];
    }
    // "red onion", "בצל אדום", "hot pepper": a colour or an adjective
    // describes the food next to it; read as a food of its own it would add
    // a wrong item (red wine, lettuce, hot dog).
    // ("orange" last is the fruit: "banana apple orange".)
    if (words.any(_modifierWords.contains) ||
        words.take(words.length - 1).contains('orange')) {
      return [p];
    }
    final letters = RegExp(r'^[a-z\u0590-\u05ff]{3,}$');
    if (words.any((w) => !letters.hasMatch(w) || _dishWords.contains(w))) {
      return [p];
    }
    final tokens = foodTokens(p.foodText);
    if (tokens.length != words.length || matcher.hasNameWith(tokens)) {
      return [p];
    }
    final whole = matcher.rank(p.foodText, limit: 1);
    if (whole.isNotEmpty && whole.first.isConfident) return [p];
    final foods = <String>{};
    for (final w in words) {
      final top = matcher.rank(w, limit: 1);
      if (top.isEmpty || !top.first.isConfident) return [p];
      // Two words that are the same food ("egg eggs") are one item.
      if (!foods.add(top.first.candidate.key)) return [p];
    }
    return [
      for (final w in words)
        ParsedPhrase(
          original: w,
          quantity: 1,
          unit: null,
          foodText: w,
          quantityGiven: false,
        ),
    ];
  }

  /// Colours and adjectives (English and Hebrew, singular, feminine and
  /// plural): a phrase holding one is never split into a food list.
  static const _modifierWords = {
    'red',
    'green',
    'black',
    'white',
    'yellow',
    'brown',
    'purple',
    'pink',
    'blue',
    'golden',
    'gold',
    'dark',
    'light',
    'hot',
    'spicy',
    'sweet',
    'plain',
    'raw',
    'fresh',
    'dry',
    'dried',
    'fried',
    'baked',
    'boiled',
    'grilled',
    'roasted',
    'smoked',
    'frozen',
    'canned',
    'whole',
    'low',
    'diet',
    'big',
    'small',
    'large',
    'mini',
    'cooked',
    'sour',
    'salty',
    'unsweetened',
    'natural',
    'regular',
    'organic',
    'lean',
    'fat',
    'free',
    'mild',
    'wild',
    'sliced',
    'chopped',
    'mashed',
    'steamed',
    'אדום',
    'אדומה',
    'אדומים',
    'אדומות',
    'ירוק',
    'ירוקה',
    'ירוקים',
    'ירוקות',
    'שחור',
    'שחורה',
    'שחורים',
    'שחורות',
    'לבן',
    'לבנה',
    'לבנים',
    'לבנות',
    'צהוב',
    'צהובה',
    'צהובים',
    'צהובות',
    'סגול',
    'סגולה',
    'סגולים',
    'סגולות',
    'חום',
    'חומה',
    'חומים',
    'חומות',
    'כתום',
    'כתומה',
    'כתומים',
    'כתומות',
    'ורוד',
    'ורודה',
    'כחול',
    'כחולה',
    'זהוב',
    'חריף',
    'חריפה',
    'חריפים',
    'חריפות',
    'מתוק',
    'מתוקה',
    'מתוקים',
    'טרי',
    'טרייה',
    'טריים',
    'יבש',
    'יבשה',
    'יבשים',
    'מטוגן',
    'מטוגנת',
    'מטוגנים',
    'אפוי',
    'אפויה',
    'אפויים',
    'מבושל',
    'מבושלת',
    'מבושלים',
    'צלוי',
    'צלויה',
    'צלויים',
    'מעושן',
    'מעושנת',
    'קפוא',
    'קפואה',
    'קפואים',
    'שלם',
    'שלמה',
    'שלמים',
    'גדול',
    'גדולה',
    'גדולים',
    'קטן',
    'קטנה',
    'קטנים',
    'דיאט',
    'לייט',
    'רגיל',
    'רגילה',
    'טבעי',
    'טבעית',
    'חי',
    'חיה',
    'כבוש',
    'כבושים',
    'כבושה',
    'מעורב',
    'פרוס',
    'קצוץ',
    'טחון',
    'מרוסק',
    'מאודה',
    'חמוץ',
    'חמוצים',
    'מלוח',
    'עדין',
  };

  /// Words that name a dish built from other foods ("tuna sandwich",
  /// "cheese pizza"): next to another food word they are one item.
  static const _dishWords = {
    'sandwich',
    'burger',
    'hamburger',
    'cheeseburger',
    'pizza',
    'soup',
    'cake',
    'toast',
    'wrap',
    'shake',
    'sushi',
    'pie',
    'burekas',
    'cookie',
    'cookies',
    'bar',
    'noodles',
    'עוגיות',
    'עוגיה',
    'עוגייה',
    'עוגיית',
    'כריך',
    'סנדוויץ',
    'המבורגר',
    'בורגר',
    'פיצה',
    'מרק',
    'עוגה',
    'עוגת',
    'טוסט',
    'שייק',
    'סושי',
    'פשטידה',
    'בורקס',
    'לאפה',
    'טורטיה',
    // How a food is cooked or what kind it is: "fried rice", "dark beer".
    'fried',
    'baked',
    'grilled',
    'roasted',
    'boiled',
    'steamed',
    'smoked',
    'crispy',
    'crispies',
    'krispies',
    'sparkling',
    'dark',
    'light',
    'craft',
    // How a food is served or made, not a second food: "lemon juice",
    // "עוף ברוטב", "ביצה בעין".
    'juice',
    'sauce',
    'oil',
    'cream',
    'powder',
    'drink',
    'מיץ',
    'רוטב',
    'שמן',
    'שמנת',
    'עין',
    'מים',
    'תבלינים',
    'ציפוי',
    'גריל',
    'תנור',
    'סיר',
    'צלי',
    'אפייה',
  };

  /// A main dish word at the end of a phrase: what the words before it, when
  /// they are all seasonings, flavour.
  static const _mainDishWords = {
    'chicken',
    'fish',
    'steak',
    'salmon',
    'rice',
    'pasta',
    'potato',
    'potatoes',
    'beef',
    'turkey',
    'shrimp',
    'tofu',
    'cod',
    'lamb',
    'pork',
    'schnitzel',
    'noodles',
    'עוף',
    'דג',
    'סלמון',
    'אורז',
    'פסטה',
    'סטייק',
    'בשר',
    'הודו',
    'שניצל',
    'טופו',
  };

  /// Seasonings and flavours that go in front of a main dish.
  static const _flavourWords = {
    'lemon',
    'lime',
    'garlic',
    'pepper',
    'herb',
    'herbs',
    'paprika',
    'onion',
    'bbq',
    'teriyaki',
    'honey',
    'mustard',
    'ginger',
    'chili',
    'spicy',
    'curry',
    'rosemary',
    'thyme',
    'oregano',
    'basil',
    'parsley',
    'cumin',
    'soy',
    'cajun',
    'sesame',
    'לימון',
    'שום',
    'פלפל',
    'תבלינים',
    'פפריקה',
    'בצל',
    'דבש',
    'חרדל',
    'צילי',
    'כמון',
    'רוזמרין',
    'בזיליקום',
    'פטרוזיליה',
    'קארי',
    'טריאקי',
    'ברביקיו',
  };

  /// "tuna salad" is a dish; in a longer list ("אורז עוף סלט") a salad is
  /// one more item.
  static const _saladWords = {'salad', 'סלט'};

  ParsedItem _item(String key, ParsedPhrase p) {
    if (p.kcalAmount != null) return _kcalItem(key, p);
    final percent = _asPercent(p);
    if (percent != null) return _item(key, percent);

    var matches = _rank(p.foodText);
    // "fat free milk" -> "0% milk": with no 0% food to pick, match the plain
    // food but flag it, rather than picking something unrelated.
    if (_zeroPct.hasMatch(p.foodText) &&
        !(matches.isNotEmpty && _mentions0(matches.first.candidate))) {
      final plain = p.foodText.replaceAll(_zeroPct, ' ').trim();
      if (plain.isNotEmpty) {
        return _item(
          key,
          ParsedPhrase(
            original: p.original,
            quantity: p.quantity,
            unit: p.unit,
            foodText: plain,
            quantityGiven: p.quantityGiven,
            numberAfterFood: p.numberAfterFood,
            gramsAssumed: p.gramsAssumed,
            isAlternative: true,
            kcalAmount: p.kcalAmount,
          ),
        );
      }
    }
    final top = matches.isEmpty ? null : matches.first;
    final match = top != null && top.score >= FoodMatcher.acceptScore
        ? top
        : null;
    final est = match == null ? null : estimatePhrase(match.candidate, p);
    return ParsedItem(
      key: key,
      phrase: p,
      matches: matches,
      match: match,
      estimate: est?.estimate,
      countedAsPieces: est != null && est.unit != p.unit,
    );
  }

  /// "200 kcal chocolate": grams from the food's calories. A guess (the
  /// calories of "typical" foods vary), so it is flagged and explained. With
  /// no food, or a food with no calories to divide by, nothing is converted
  /// and the item stays not understood.
  ParsedItem _kcalItem(String key, ParsedPhrase p) {
    final matches = _rank(p.foodText);
    final top = matches.isEmpty ? null : matches.first;
    final usable =
        top != null &&
        top.score >= FoodMatcher.acceptScore &&
        top.candidate.per100g.kcal >= minKcalPer100gForAmount;
    if (!usable) {
      return ParsedItem(key: key, phrase: p, matches: matches);
    }
    final est = _kcalEstimate(top.candidate, p.kcalAmount!);
    return ParsedItem(
      key: key,
      phrase: ParsedPhrase(
        original: p.original,
        quantity: est.grams,
        unit: MeasureUnit.gram,
        foodText: p.foodText,
        quantityGiven: true,
        isAlternative: p.isAlternative,
        kcalAmount: p.kcalAmount,
      ),
      matches: matches,
      match: top,
      estimate: est,
    );
  }

  /// Foods with fewer kcal per 100 g than this (coffee, cucumber, diet cola)
  /// give absurd amounts from calories, so none is worked out for them.
  static const minKcalPer100gForAmount = 20.0;

  /// The most grams a calorie amount is turned into.
  static const maxKcalGrams = 3000.0;

  List<FoodMatch> _rank(String foodText) => guardCompound(
    foodText,
    matcher.rank(foodText, learnedKey: memory.foodFor(foodText), limit: 12),
  ).take(8).toList();

  /// [kcal] of [food] as grams.
  static GramsEstimate _kcalEstimate(FoodCandidate food, double kcal) {
    final per100 = food.per100g.kcal;
    if (per100 < minKcalPer100gForAmount) {
      return const GramsEstimate(
        grams: 0,
        confidence: WeightConfidence.guess,
        explanation:
            'Too few calories in this food to work out an amount from them',
      );
    }
    final raw = kcal / per100 * 100;
    final capped = raw > maxKcalGrams;
    final grams = capped ? maxKcalGrams : raw;
    String n(double v) => v >= 10
        ? v.round().toString()
        : v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    return GramsEstimate(
      grams: grams,
      confidence: WeightConfidence.guess,
      explanation:
          '${n(kcal)} kcal ÷ ${n(per100)} kcal per 100 g ≈ ${n(grams)} g '
          '${capped ? '(capped, check the amount)' : '(rough guess)'}',
    );
  }

  static bool _mentions0(FoodCandidate c) =>
      [c.name, ...c.aliases].any(_zeroPct.hasMatch);

  static final _zeroPct = RegExp(r'(?<![\d.,])0%');

  /// "cottage 3" / "milk 1": a bare number after the food is its fat % when
  /// a food with that % exists, e.g. "Cottage cheese 3%".
  ParsedPhrase? _asPercent(ParsedPhrase p) {
    if (!p.numberAfterFood || p.foodText.contains('%')) return null;
    final n = p.quantity;
    if (n <= 0 || n > 40) return null;
    final pct = '${n == n.roundToDouble() ? n.round() : n}%';
    final text = '${p.foodText} $pct';
    final ranked = matcher.rank(text, learnedKey: memory.foodFor(text));
    if (ranked.isEmpty || !ranked.first.isConfident) return null;
    if (!ranked.first.candidate.name.toLowerCase().contains(pct)) return null;
    return ParsedPhrase(
      original: p.original,
      quantity: 1,
      unit: null,
      foodText: text,
      quantityGiven: false,
    );
  }

  /// Grams of [food] for what [p] said, and the unit that was used: "25
  /// almonds" counts pieces when the food has a known piece weight,
  /// otherwise a bare number of 20+ stays grams. Used again when the user
  /// picks another food for the phrase.
  ({GramsEstimate estimate, MeasureUnit? unit}) estimatePhrase(
    FoodCandidate food,
    ParsedPhrase p,
  ) {
    // Picking another food for "200 kcal chocolate" converts again.
    if (p.kcalAmount != null) {
      return (
        estimate: _kcalEstimate(food, p.kcalAmount!),
        unit: MeasureUnit.gram,
      );
    }
    if (p.gramsAssumed && !p.numberAfterFood && _looksPlural(p.foodText)) {
      final pieces = gramsFor(food, p.quantity, MeasureUnit.piece);
      if (pieces.confidence != WeightConfidence.guess) {
        return (estimate: pieces, unit: MeasureUnit.piece);
      }
    }
    return (estimate: gramsFor(food, p.quantity, p.unit), unit: p.unit);
  }

  static bool _looksPlural(String foodText) {
    final last = foodText.split(' ').last;
    // Hebrew plurals: ביצים, עגבניות.
    if (hasHebrew(last)) {
      return last.length > 3 && (last.endsWith('ים') || last.endsWith('ות'));
    }
    return last.length > 3 &&
        last.endsWith('s') &&
        !last.endsWith('ss') &&
        !last.endsWith('us') &&
        singularize(last) != last;
  }

  /// Grams for [quantity] [unit] of [food], using what the user taught.
  GramsEstimate gramsFor(
    FoodCandidate food,
    double quantity,
    MeasureUnit? unit,
  ) => estimateGrams(
    quantity: quantity,
    unit: unit,
    food: food.weightInfo,
    learnedGramsPerUnit: memory.gramsPerUnit(food.key, unit),
  );

  /// Foods for a typed search in the food picker, best first.
  List<FoodMatch> search(String query, {int limit = 20}) =>
      matcher.rank(query, learnedKey: memory.foodFor(query), limit: limit);
}
