/// Turns a meal typed in plain words ("2 eggs and a slice of bread with
/// hummus") into item phrases with a quantity, a unit and the food words.
///
/// Pure Dart: no Flutter or DB imports.
library;

import 'hebrew_text.dart';

/// A unit the user can say. Count words without a unit ("2 eggs") are
/// [piece].
enum MeasureUnit {
  gram,
  kilogram,
  milliliter,
  liter,
  tablespoon,
  teaspoon,
  cup,
  glass,
  slice,
  piece,
  handful,
  bowl,
  plate,
  can,
  scoop,
  serving,
  bottle;

  /// Weight and volume units convert to grams directly; the rest need a
  /// per-food or typical weight.
  bool get isMeasured =>
      this == gram || this == kilogram || this == milliliter || this == liter;

  /// Short label for [quantity] of this unit, e.g. "tbsp", "cups", "g".
  String label(double quantity) {
    final one = quantity > 0 && quantity <= 1;
    return switch (this) {
      gram => 'g',
      kilogram => 'kg',
      milliliter => 'ml',
      liter => 'l',
      tablespoon => 'tbsp',
      teaspoon => 'tsp',
      cup => one ? 'cup' : 'cups',
      glass => one ? 'glass' : 'glasses',
      slice => one ? 'slice' : 'slices',
      piece => one ? 'piece' : 'pieces',
      handful => one ? 'handful' : 'handfuls',
      bowl => one ? 'bowl' : 'bowls',
      plate => one ? 'plate' : 'plates',
      can => one ? 'can' : 'cans',
      scoop => one ? 'scoop' : 'scoops',
      serving => one ? 'serving' : 'servings',
      bottle => one ? 'bottle' : 'bottles',
    };
  }
}

/// One item phrase of the text, e.g. "5 spoons of cottage cheese 5%".
class ParsedPhrase {
  const ParsedPhrase({
    required this.original,
    required this.quantity,
    required this.unit,
    required this.foodText,
    required this.quantityGiven,
    this.numberAfterFood = false,
    this.gramsAssumed = false,
    this.isAlternative = false,
    this.kcalAmount,
  });

  /// The phrase as typed, lowercased and tidied ("200g" -> "200 g"), without
  /// meal words.
  final String original;

  /// How many [unit]s; 1 when nothing was said ("hummus").
  final double quantity;

  /// Null when neither a unit nor a count was said ("some rice").
  final MeasureUnit? unit;

  /// The food words, lowercase, without amounts and filler words, e.g.
  /// "cottage cheese 5%". Empty when the phrase had no food words.
  final String foodText;

  /// False when the amount is a default rather than something the user said.
  final bool quantityGiven;

  /// The amount was a bare number after the food words ("cottage 3"), which
  /// may be a fat % rather than a count.
  final bool numberAfterFood;

  /// [unit] is grams only because a bare number was 20 or more ("25
  /// almonds"); a count may fit better for foods with a piece weight.
  final bool gramsAssumed;

  /// The phrase sat next to an "or" ("rice or chicken"): the user probably
  /// ate one of them, so the item needs a look.
  final bool isAlternative;

  /// The amount was said in calories ("200 kcal chocolate"): [quantity] is
  /// then that number with [unit] gram, until the engine converts it to
  /// grams with the food's calories. Not a unit of its own, so it never
  /// reaches a saved unit weight.
  final double? kcalAmount;

  /// The same phrase with no food words: shown as not understood.
  ParsedPhrase withoutFood() => ParsedPhrase(
    original: original,
    quantity: quantity,
    unit: unit,
    foodText: '',
    quantityGiven: quantityGiven,
    kcalAmount: kcalAmount,
  );

  ParsedPhrase asAlternative() => ParsedPhrase(
    original: original,
    quantity: quantity,
    unit: unit,
    foodText: foodText,
    quantityGiven: quantityGiven,
    numberAfterFood: numberAfterFood,
    gramsAssumed: gramsAssumed,
    isAlternative: true,
    kcalAmount: kcalAmount,
  );

  @override
  String toString() =>
      'ParsedPhrase($quantity ${unit?.name} "$foodText"'
      '${quantityGiven ? '' : ' (default)'})';
}

/// All phrases of a text.
class MealTextParse {
  const MealTextParse({required this.phrases});

  final List<ParsedPhrase> phrases;
}

// ------------------------------------------------------------------- units

const Map<String, MeasureUnit> _unitWords = {
  'g': MeasureUnit.gram,
  'gr': MeasureUnit.gram,
  'grs': MeasureUnit.gram,
  'gm': MeasureUnit.gram,
  'gram': MeasureUnit.gram,
  'grams': MeasureUnit.gram,
  'gramme': MeasureUnit.gram,
  'grammes': MeasureUnit.gram,
  'kg': MeasureUnit.kilogram,
  'kgs': MeasureUnit.kilogram,
  'kilo': MeasureUnit.kilogram,
  'kilos': MeasureUnit.kilogram,
  'kilogram': MeasureUnit.kilogram,
  'kilograms': MeasureUnit.kilogram,
  'ml': MeasureUnit.milliliter,
  'mls': MeasureUnit.milliliter,
  'milliliter': MeasureUnit.milliliter,
  'milliliters': MeasureUnit.milliliter,
  'millilitre': MeasureUnit.milliliter,
  'millilitres': MeasureUnit.milliliter,
  'l': MeasureUnit.liter,
  'ltr': MeasureUnit.liter,
  'liter': MeasureUnit.liter,
  'liters': MeasureUnit.liter,
  'litre': MeasureUnit.liter,
  'litres': MeasureUnit.liter,
  'tbsp': MeasureUnit.tablespoon,
  'tbsps': MeasureUnit.tablespoon,
  'tbs': MeasureUnit.tablespoon,
  'tablespoon': MeasureUnit.tablespoon,
  'tablespoons': MeasureUnit.tablespoon,
  'tablespoonful': MeasureUnit.tablespoon,
  'spoon': MeasureUnit.tablespoon,
  'spoons': MeasureUnit.tablespoon,
  'spoonful': MeasureUnit.tablespoon,
  'spoonfuls': MeasureUnit.tablespoon,
  'tsp': MeasureUnit.teaspoon,
  'tsps': MeasureUnit.teaspoon,
  'teaspoon': MeasureUnit.teaspoon,
  'teaspoons': MeasureUnit.teaspoon,
  'teaspoonful': MeasureUnit.teaspoon,
  'cup': MeasureUnit.cup,
  'cups': MeasureUnit.cup,
  'mug': MeasureUnit.cup,
  'mugs': MeasureUnit.cup,
  'glass': MeasureUnit.glass,
  'glasses': MeasureUnit.glass,
  'slice': MeasureUnit.slice,
  'slices': MeasureUnit.slice,
  'piece': MeasureUnit.piece,
  'pieces': MeasureUnit.piece,
  'pc': MeasureUnit.piece,
  'pcs': MeasureUnit.piece,
  'handful': MeasureUnit.handful,
  'handfuls': MeasureUnit.handful,
  'bowl': MeasureUnit.bowl,
  'bowls': MeasureUnit.bowl,
  'plate': MeasureUnit.plate,
  'plates': MeasureUnit.plate,
  'can': MeasureUnit.can,
  'cans': MeasureUnit.can,
  'bottle': MeasureUnit.bottle,
  'bottles': MeasureUnit.bottle,
  'tin': MeasureUnit.can,
  'tins': MeasureUnit.can,
  'scoop': MeasureUnit.scoop,
  'scoops': MeasureUnit.scoop,
  'serving': MeasureUnit.serving,
  'servings': MeasureUnit.serving,
  'portion': MeasureUnit.serving,
  'portions': MeasureUnit.serving,
};

/// Pack words: said as an amount ("1 bag of bamba") they are a serving, but
/// a label serving named "handy pack" is not one, so [unitFromWord] doesn't
/// know them.
const Map<String, MeasureUnit> _packWords = {
  'bag': MeasureUnit.serving,
  'bags': MeasureUnit.serving,
  'pack': MeasureUnit.serving,
  'packs': MeasureUnit.serving,
  'packet': MeasureUnit.serving,
  'packets': MeasureUnit.serving,
  'package': MeasureUnit.serving,
  'packages': MeasureUnit.serving,
};

/// Two-word units: "big spoon", "small spoon", "table spoon".
const Map<String, MeasureUnit> _twoWordUnits = {
  'big spoon': MeasureUnit.tablespoon,
  'big spoons': MeasureUnit.tablespoon,
  'large spoon': MeasureUnit.tablespoon,
  'large spoons': MeasureUnit.tablespoon,
  'table spoon': MeasureUnit.tablespoon,
  'table spoons': MeasureUnit.tablespoon,
  'soup spoon': MeasureUnit.tablespoon,
  'soup spoons': MeasureUnit.tablespoon,
  'small spoon': MeasureUnit.teaspoon,
  'small spoons': MeasureUnit.teaspoon,
  'little spoon': MeasureUnit.teaspoon,
  'little spoons': MeasureUnit.teaspoon,
  'tea spoon': MeasureUnit.teaspoon,
  'tea spoons': MeasureUnit.teaspoon,
  'coffee spoon': MeasureUnit.teaspoon,
  'coffee spoons': MeasureUnit.teaspoon,
};

/// Calorie words: an amount in these ("200 kcal chocolate") is converted to
/// grams from the food's calories. Not [MeasureUnit]s (the grams they give
/// depend on the food, and units are saved by name in the learned weights).
const Set<String> _kcalWords = {
  'kcal',
  'kcals',
  'cal',
  'cals',
  'calorie',
  'calories',
  'kilocalorie',
  'kilocalories',
};

/// The unit named by [word] alone, if it is one.
MeasureUnit? unitFromWord(String word) => _unitWords[word.toLowerCase()];

// -------------------------------------------------------------- quantities

const Map<String, double> _numberWords = {
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fifty': 50,
  'sixty': 60,
  'seventy': 70,
  'eighty': 80,
  'ninety': 90,
  'hundred': 100,
  'dozen': 12,
  'half': 0.5,
  'third': 1 / 3,
  'quarter': 0.25,
  'couple': 2,
  'few': 3,
};

final _number = RegExp(r'^\d+(?:[.,]\d+)?$');
final _fraction = RegExp(r'^(\d+)/(\d+)$');

/// No amount is read as bigger than this: a typo like "99999999999" or a
/// 400-digit paste stays a number a screen can show, and the item gets a
/// "check this" hint from its calories.
const double maxQuantity = 1000000;

double _clampQuantity(double v) =>
    v.isNaN ? 1 : (v > maxQuantity ? maxQuantity : v);

/// The value of a number token ("2", "1.5", "1,5", "1/2", "two"), or null.
double? _numberValue(String token) {
  if (_number.hasMatch(token)) {
    final v = double.tryParse(token.replaceAll(',', '.'));
    return v == null ? null : _clampQuantity(v);
  }
  final f = _fraction.firstMatch(token);
  if (f != null) {
    final n = double.tryParse(f.group(1)!);
    final d = double.tryParse(f.group(2)!);
    if (n == null || d == null || d == 0) return null;
    return _clampQuantity(n / d);
  }
  return _numberWords[token];
}

/// Words that describe a food's state, and may follow its amount: "pasta
/// 200g cooked".
const _foodModifiers = {
  'cooked',
  'raw',
  'boiled',
  'grilled',
  'fried',
  'baked',
  'roasted',
  'steamed',
  'dry',
  'dried',
  'uncooked',
  'fresh',
  'frozen',
  'drained',
  'מבושל',
  'מבושלת',
  'מבושלים',
  'נא',
  'מטוגן',
  'מטוגנת',
  'צלוי',
  'צלויה',
  'אפוי',
  'אפויה',
  'יבש',
  'יבשה',
  'טרי',
  'טרייה',
  'קפוא',
  'קפואה',
};

/// Words dropped from the food text.
const _fillers = {
  'of',
  'some',
  'about',
  'around',
  'approx',
  'approximately',
  'roughly',
  'like',
  'my',
  'the',
  'a',
  'an',
  'i',
  'had',
  'have',
  'ate',
  'eaten',
  'eat',
  'drank',
  'drink',
  'just',
  'also',
  'then',
  'maybe',
  'another',
  'more',
  'extra',
  'little',
  'bit',
  'lot',
  'today',
  '~',
};

// ------------------------------------------------------------- meal words

final _mealWords = RegExp(
  r'\b(?:(?:for|at|as|during|in|on|with)\s+)?(?:(?:my|a|the|our)\s+)?'
  r'(breakfast|brunch|lunch|dinner|supper|snacks?)\b',
);

// ---------------------------------------------------------------- parsing

/// Splits on newlines, ';', '+', '&', '.', ' and ', ' with ', ' plus ' and
/// commas that aren't decimal commas ("1,5").
final _separators = RegExp(
  r'\n|;|\+|&|\.(?=\s|$)|(?<!\d),|,(?!\d)|\band\b|\bwith\b|\bplus\b',
);

final Map<String, String> _translatedNames = {};

/// Parses [text] into phrases. Food names in [keepTogether] (lowercase, e.g.
/// "coffee with milk") are not split at their "and"/"with".
MealTextParse parseMealText(
  String text, {
  Iterable<String> keepTogether = const [],
}) {
  final typedHebrew = hasHebrew(text);
  var t = _normalize(_stripListMarkers(text))
      .replaceAll(RegExp(r'[ \t]+'), ' ');

  // The meal comes from where the user tapped, so "for breakfast" is just
  // dropped rather than read as a food.
  t = t.replaceAll(_mealWords, ' , ');

  // "with no sugar" is "without sugar"; "fat free yogurt" is "0% yogurt".
  t = t
      .replaceAll(RegExp(r'\bwith\s+(?:no|without)\b'), ' without ')
      .replaceAll(
        RegExp(r'\b(?:fat[\s-]?free|non[\s-]?fat|zero[\s-]?fat)\b'),
        ' 0% ',
      )
      .replaceAllMapped(
        RegExp(r'\b(no|without)-([a-z]+)(?:-([a-z]+))?\b'),
        (m) => '${m[1]} ${m[2]}${m[3] == null ? '' : ' ${m[3]}'}',
      );

  // Protect "coffee with milk" and similar names from the separators.
  for (final raw in keepTogether) {
    final name = _translatedNames[raw] ??= translateHebrew(raw);
    if (!name.contains(' and ') && !name.contains(' with ')) continue;
    // \b doesn't see Hebrew letters as word characters.
    final pattern = hasHebrew(name)
        ? RegExp('(?<![^\\s,.;])${RegExp.escape(name)}(?![^\\s,.;])')
        : RegExp('\\b${RegExp.escape(name)}\\b');
    // '_' is a word character, so the "with" separator can't match inside.
    t = t.replaceAllMapped(pattern, (m) => m.group(0)!.replaceAll(' ', '_'));
  }

  final phrases = <ParsedPhrase>[];
  // "rice or chicken": both are parsed, and the two next to the "or" are
  // flagged, because the user probably ate only one.
  final groups = t.split(_orWord);
  for (var g = 0; g < groups.length; g++) {
    final group = <ParsedPhrase>[];
    for (final raw in groups[g].split(_separators)) {
      // "coffee without sugar", "no salt": the negated words are not eaten.
      final negated = _dropNegated(raw);
      var any = false;
      for (final run in _splitRuns(negated.kept)) {
        final p = parsePhrase(
          run.replaceAll('_', ' '),
          typedHebrew: typedHebrew,
        );
        if (p != null) {
          group.add(p);
          any = true;
        }
      }
      // Nothing left but the negated words ("בלי בצל"): show the phrase as
      // not understood rather than losing it.
      if (!any && negated.dropped) {
        final p = parsePhrase(
          raw.replaceAll('_', ' '),
          typedHebrew: typedHebrew,
        );
        if (p != null) group.add(p.withoutFood());
      }
    }
    if (groups.length > 1 && group.isNotEmpty) {
      if (g > 0) group[0] = group.first.asAlternative();
      if (g < groups.length - 1) {
        group[group.length - 1] = group.last.asAlternative();
      }
    }
    phrases.addAll(group);
  }
  return MealTextParse(phrases: phrases);
}

final _orWord = RegExp(r'\bor\b');

final _listStart = RegExp(r'^\s*\d{1,2}[.)]');
final _listMarker = RegExp(
  r'(^|[\n;,])[ \t]*\d{1,2}(?:\.(?=[ \t]+\S)|\)[ \t]*)',
  multiLine: true,
);
final _inlineListMarker = RegExp(
  r'(?<=\s)\d{1,2}(?:\.(?=[ \t]+[^\d\s])|\)[ \t]*)',
);

/// Removes list numbering: "1. egg", "2) bread", and "1. egg 2. toast" typed
/// on one line. "1 egg" and "1.5 cups" are amounts and stay.
String _stripListMarkers(String t) {
  final inline = _listStart.hasMatch(t);
  t = t.replaceAllMapped(_listMarker, (m) => '${m[1]} ');
  if (inline) t = t.replaceAll(_inlineListMarker, ' ');
  return t;
}

/// Removes what a "without"/"no" clause negates from [part]: "coffee
/// without sugar 2 cups" keeps "coffee 2 cups", so an amount after the
/// negated words still belongs to the food before them. A part that starts
/// with the negation ("no sugar added yogurt", "without salt 2 eggs") drops
/// just the negated word and keeps the food that follows. A negated "fat"
/// leaves "0%" behind ("yogurt without fat" -> "yogurt 0%"). [dropped] is
/// true when anything was removed.
({String kept, bool dropped}) _dropNegated(String part) {
  final toks = [
    for (final w in part.trim().split(RegExp(r'\s+')))
      if (w.isNotEmpty) w,
  ];
  String edge(int i) => toks[i].replaceAll(_tokenEdge, '');
  bool neg(int i) => edge(i) == 'without' || edge(i) == 'no';
  if (!toks.indexed.any((e) => neg(e.$1))) return (kept: part, dropped: false);

  bool isAmountStart(int i) {
    final t = edge(i);
    return _numberValue(t) != null || t == 'x';
  }

  bool hasFood(List<String> words) => words.any((w) {
    final t = w.replaceAll(_tokenEdge, '');
    return t.isNotEmpty &&
        _numberValue(t) == null &&
        !_fillers.contains(t) &&
        t != 'x' &&
        !_kcalWords.contains(t) &&
        !_unitWords.containsKey(t);
  });

  final kept = <String>[];
  var i = 0;
  while (i < toks.length) {
    if (!neg(i)) {
      kept.add(toks[i++]);
      continue;
    }
    final clauseStart = ++i;
    if (!hasFood(kept)) {
      // Leading: "no sugar added yogurt": the negated word is one noun
      // (with "added" around it), and the food follows.
      if (i < toks.length && isAmountStart(i)) {
        i = toks.length; // "without 2 eggs": all of it is negated
      } else {
        if (i < toks.length && edge(i) == 'added') i++;
        if (i < toks.length && !neg(i)) i++;
        if (i < toks.length && edge(i) == 'added') i++;
      }
    } else {
      // After a food: the negated words run to the next amount or negation.
      while (i < toks.length && !isAmountStart(i) && !neg(i)) {
        i++;
      }
    }
    if (toks
        .sublist(clauseStart, i)
        .any((w) => const {'fat', 'שומן'}.contains(w))) {
      kept.add('0%');
    }
  }
  return (kept: kept.join(' '), dropped: true);
}

/// Count words for the parts of a food ("garlic 3 cloves"): after a number at
/// the end they belong to the food before them. They still match the food on
/// their own ("3 cloves" is garlic).
const _partWords = {'clove', 'cloves'};

const _cannedFoods = {
  'tuna',
  'sardine',
  'sardines',
  'salmon',
  'anchovy',
  'anchovies',
  'mackerel',
  'herring',
};

/// Splits a part with several foods and no separator between them: "2
/// bananas 1 apple" before the "1", "eggs 3 toast 2" before "toast". Written
/// amount-first, a number right after a food word starts the next item;
/// written food-first (the part starts with a food and ends with an
/// amount), a food word right after an amount does. A piece left without
/// food words ("1 cup milk 3") stays with the one before.
List<String> _splitRuns(String part) {
  final raw = [
    for (final t in part.trim().split(RegExp(r'\s+')))
      if (t.isNotEmpty) t,
  ];
  if (raw.length < 3) return [part];
  final tokens = [for (final r in raw) r.replaceAll(_tokenEdge, '')];
  bool isNum(int i) => _isDigits(tokens[i]) || _fraction.hasMatch(tokens[i]);
  bool isFood(int i) {
    final t = tokens[i];
    return t.isNotEmpty &&
        _numberValue(t) == null &&
        !_fillers.contains(t) &&
        t != 'x' &&
        !_unitWords.containsKey(t) &&
        !_kcalWords.contains(t) &&
        _readUnit(tokens, i) == null;
  }

  var lastNum = -1;
  for (var i = tokens.length - 1; i > 0; i--) {
    if (isNum(i)) {
      lastNum = i;
      break;
    }
  }
  final foodFirst =
      isFood(0) &&
      lastNum > 0 &&
      _readAmount(tokens, lastNum)?.end == tokens.length;

  // "pasta 200g cooked": only a cooking word after the amount, so it
  // belongs to the food and isn't a new item.
  if (!foodFirst && isFood(0) && lastNum > 0) {
    final a = _readAmount(tokens, lastNum);
    if (a != null &&
        a.unit != null &&
        a.end < tokens.length &&
        tokens.sublist(a.end).every(_foodModifiers.contains)) {
      return [part];
    }
    // "pasta 200g in oil": the food and the oil are two items, unless the
    // food comes in it ("tuna 100g in oil").
    if (a != null &&
        a.unit != null &&
        a.end + 1 < tokens.length &&
        tokens[a.end] == 'in') {
      if (_cannedFoods.contains(tokens[lastNum - 1])) return [part];
      return [raw.sublist(0, a.end).join(' '), raw.sublist(a.end).join(' ')];
    }
  }

  final starts = <int>[0];
  var segHasFood = false;
  var afterAmount = false;
  for (var i = 0; i < tokens.length; i++) {
    if (isNum(i)) {
      // "garlic 3 cloves": a count of the food's own parts, not a new item.
      final countsParts =
          i + 2 == tokens.length && _partWords.contains(tokens[i + 1]);
      if (!foodFirst && i > 0 && segHasFood && isFood(i - 1) && !countsParts) {
        starts.add(i);
        segHasFood = false;
      }
      if (foodFirst && segHasFood) {
        final end = _readAmount(tokens, i)?.end ?? i + 1;
        afterAmount = true;
        i = end - 1;
      }
      continue;
    }
    if (!isFood(i)) continue;
    if (foodFirst && afterAmount) {
      starts.add(i);
      afterAmount = false;
    }
    segHasFood = true;
  }
  if (starts.length == 1) return [part];

  final runs = <List<String>>[];
  for (var s = 0; s < starts.length; s++) {
    final end = s + 1 < starts.length ? starts[s + 1] : tokens.length;
    final hasFood = [for (var i = starts[s]; i < end; i++) isFood(i)]
        .any((f) => f);
    final words = raw.sublist(starts[s], end);
    // A leftover "200 kcal" is its own (unrecognized) part, not an amount
    // to swallow: "2 eggs 200 kcal" keeps the eggs and shows the calories.
    final calories = words.any((w) => _kcalWords.contains(w.toLowerCase()));
    if (!hasFood && runs.isNotEmpty && !calories) {
      runs.last.addAll(words);
    } else {
      runs.add(words);
    }
  }
  return [for (final r in runs) r.join(' ')];
}

// Emoji, dingbats and the ellipsis: noise that would stick to a word.
final _symbols = RegExp(
  '[!?"()\\[\\]{}:\u2026\u{1F000}-\u{1FAFF}\u2600-\u27BF\uFE0F]',
  unicode: true,
);

/// Lowercases and rewrites the forms the tokenizer doesn't handle: unicode
/// fractions, "5 %", "and a half", "200g", "x2".
String _normalize(String text) {
  var t = translateHebrew(text).toLowerCase().replaceAll('\u00d7', 'x');
  const vulgar = {
    '\u00bd': '1/2',
    '\u00bc': '1/4',
    '\u00be': '3/4',
    '\u2153': '1/3',
    '\u2154': '2/3',
  };
  vulgar.forEach((k, v) {
    // "1 and a half" as a vulgar fraction -> "1 1/2"
    t = t.replaceAllMapped(RegExp('(\\d)?$k'), (m) {
      return m.group(1) == null ? ' $v ' : '${m.group(1)} $v ';
    });
  });
  t = t
      .replaceAll(_symbols, ' ')
      .replaceAll(RegExp('[\u2013\u2014\u2212]'), '-')
      // "w/ milk", "w/o sugar", "chicken/rice": a slash that isn't a fraction
      .replaceAllMapped(RegExp(r'(\d)\s+/\s+(\d)'), (m) => '${m[1]}/${m[2]}')
      .replaceAll(RegExp(r'\bw/o\b'), ' without ')
      .replaceAll(RegExp(r'\bw/(?=\s|[a-z])'), ' with ')
      .replaceAll(RegExp(r'(?<!\d)/|/(?!\d)'), ' , ')
      // "200gchicken": a weight or volume glued to the food
      .replaceAllMapped(
        RegExp(r'\b(\d+(?:[.,]\d+)?)(kg|ml|g)([a-z]{3,})\b'),
        (m) => _unitWords.containsKey('${m[2]}${m[3]}')
            ? m[0]!
            : '${m[1]} ${m[2]} ${m[3]}',
      )
      // "1-2 eggs", "2 to 3 eggs": the middle
      .replaceAllMapped(
        RegExp(
          r'(?<![\d.,/-])(\d+(?:[.,]\d+)?)\s*(?:-|\bto\b)\s*(\d+(?:[.,]\d+)?)(?![\d/])',
        ),
        (m) {
          final a = double.parse(m[1]!.replaceAll(',', '.'));
          final b = double.parse(m[2]!.replaceAll(',', '.'));
          return '${(a + b) / 2}';
        },
      )
      // list bullets, and "3 * 100g" as a times sign
      .replaceAllMapped(RegExp(r'(?<=\d)\s*\*\s*(?=\d)'), (_) => ' x ')
      .replaceAll(RegExp('[*\u2022\u00b7\u25cf\u25aa\u25e6\u2023]'), ' ')
      // "1/0": no amount
      .replaceAll(RegExp(r'(?<![\d/])\d+/0+(?![\d/])'), ' ')
      // ".5 cup" is 0.5
      .replaceAllMapped(RegExp(r'(?<![\w.,])\.(?=\d)'), (_) => '0.')
      // "2 or 3 eggs": the later number
      .replaceAll(RegExp(r'\b\d+(?:[.,]\d+)?\s+or\s+(?=\d)'), '')
      .replaceAllMapped(
        RegExp(
          r'\b(twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)[\s-]+'
          r'(one|two|three|four|five|six|seven|eight|nine)\b',
        ),
        (m) => '${(_numberWords[m[1]]! + _numberWords[m[2]]!).round()}',
      )
      .replaceAllMapped(
        RegExp(r'\b(one|two|three|four|five|six|seven|eight|nine)\s+hundred\b'),
        (m) => '${(_numberWords[m[1]]! * 100).round()}',
      )
      .replaceAllMapped(RegExp(r'\b(one|two|three)\s+(quarters?|thirds?)\b'), (
        m,
      ) {
        final n = _numberWords[m[1]]!.round();
        final d = m[2]!.startsWith('q') ? 4 : 3;
        return n >= d ? '1' : '$n/$d';
      })
      .replaceAllMapped(RegExp(r'(\d)\s*(?:%|percent\b)'), (m) => '${m[1]}% ')
      .replaceAllMapped(
        RegExp(
          r'\b(\d+|one|two|three|four|five|six|seven|eight|nine|ten)'
          r'\s+and\s+a\s+half\b',
        ),
        (m) => '${m[1]} 1/2',
      )
      .replaceAllMapped(RegExp(r'\ban?\s+half\b'), (_) => 'half')
      .replaceAllMapped(RegExp(r'\bhalf\s+an?\b'), (_) => 'half')
      .replaceAllMapped(
        RegExp(r'\b(?:a\s+)?(?:little\s+)?bit\s+of\b'),
        (_) => ' ',
      )
      .replaceAllMapped(RegExp(r'\ba\s+(?:little|lot\s+of)\b'), (_) => ' ')
      .replaceAllMapped(
        RegExp(r'\ba\s+(couple|few|dozen|quarter|third|hundred)\b'),
        (m) {
          return m[1]!;
        },
      )
      // "200g" -> "200 g", "2x" -> "2 x"; keeps "5%" and "1.5" whole.
      .replaceAllMapped(RegExp(r'(\d)([a-z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(RegExp(r'(?<![a-z])x(?=\d)'), (_) => 'x ');
  return _thousands(t);
}

// "1,000", "12.500", "1.000.000" (not "0,250"), with the word after it.
final _thousandsRe = RegExp(
  r'(?<![\d.,])([1-9]\d{0,2}(?:[.,]\d{3})+)(?![\d]|[.,]\d)(\s*[a-z]+)?',
);

/// Reads "1,000" / "1.000" / "1,000,000" as a thousands separator. A lone
/// separator before exactly three digits is ambiguous with a decimal ("2.500
/// kg"), so it only counts as thousands where that value is plausible: in
/// grams or ml, or with no unit, or before a food word ("1,000 g rice",
/// "1.000 ml milk"). Before any other unit it stays a decimal ("2.500 kg",
/// "1,250 l", "1.250 cups"). "1,5", "1.5" and "0,250" are always decimals.
String _thousands(String t) => t.replaceAllMapped(_thousandsRe, (m) {
  final number = m[1]!;
  final word = m[2];
  final separators = RegExp(r'[.,]').allMatches(number).length;
  if (separators == 1 && word != null) {
    final unit = _unitWords[word.trim()];
    final measured = unit == MeasureUnit.gram || unit == MeasureUnit.milliliter;
    if (unit != null && !measured) return m[0]!.replaceFirst(',', '.');
  }
  return '${number.replaceAll(RegExp(r'[.,]'), '')}${word ?? ''}';
});

final _tokenEdge = RegExp(r"^[.'\-/]+|[.'\-/]+$");

/// A minus glued to the number that opens a phrase: "-2 eggs".
final _gluedMinus = RegExp(r'^-\d');

/// Parses one phrase ("5 spoons of cottage cheese 5%"). Returns null when it
/// holds neither food words nor an amount (e.g. "and", "i had").
ParsedPhrase? parsePhrase(String phrase, {bool typedHebrew = false}) {
  var original = untranslateHebrew(
    translateHebrew(phrase).trim().replaceAll(RegExp(r'\s+'), ' '),
  );
  final normalized = _normalize(phrase);
  // "-2 eggs" is not "2 eggs". A dash set apart from the number ("- 2 eggs",
  // "rice - 200g") is a bullet or separator and is dropped as before.
  if (_gluedMinus.hasMatch(normalized.trimLeft())) {
    return ParsedPhrase(
      original: original,
      quantity: 1,
      unit: null,
      foodText: '',
      quantityGiven: false,
    );
  }
  final tokens = [
    for (final raw in normalized.split(RegExp(r'\s+')))
      if (raw.replaceAll(_tokenEdge, '') case final t when t.isNotEmpty) t,
  ];
  // "i had 2 eggs", "about 200g chicken": skip leading filler words ("a" and
  // "an" are amounts).
  while (tokens.isNotEmpty &&
      _fillers.contains(tokens.first) &&
      tokens.first != 'a' &&
      tokens.first != 'an') {
    tokens.removeAt(0);
  }
  if (tokens.isEmpty) return null;

  double? quantity;
  MeasureUnit? unit;
  double? kcalAmount;

  // "x2" / "2x" anywhere: a count.
  for (var i = 0; i < tokens.length; i++) {
    if (tokens[i] != 'x') continue;
    // "100 g x 3 chicken": an amount with a unit, times a count.
    final lead = _readAmount(tokens, 0);
    if (lead != null &&
        lead.unit != null &&
        lead.end == i &&
        i + 1 < tokens.length &&
        _isDigits(tokens[i + 1])) {
      quantity = _clampQuantity(lead.quantity * _numberValue(tokens[i + 1])!);
      unit = lead.unit;
      tokens.removeRange(0, i + 2);
      break;
    }
    // "3 x 100 g chicken": a count times an amount.
    if (i == 1 && _isDigits(tokens[0]) && !tokens[0].contains(RegExp('[.,]'))) {
      final a = _readAmount(tokens, 2);
      if (a != null) {
        quantity = _clampQuantity(_numberValue(tokens[0])! * a.quantity);
        unit = a.unit;
        if (a.kcal) kcalAmount = quantity;
        tokens.removeRange(0, a.end);
        break;
      }
    }
    final after = i + 1 < tokens.length ? _numberValue(tokens[i + 1]) : null;
    final before = i > 0 ? _numberValue(tokens[i - 1]) : null;
    if (after != null && _isDigits(tokens[i + 1])) {
      quantity = after;
      tokens.removeRange(i, i + 2);
      break;
    }
    if (before != null && _isDigits(tokens[i - 1])) {
      quantity = before;
      tokens.removeRange(i - 1, i + 1);
      break;
    }
  }

  // Amount at the start: "5 spoons of", "a cup of", "half an", "1 1/2 cups".
  if (quantity == null) {
    final lead = _readAmount(tokens, 0);
    if (lead != null) {
      quantity = lead.quantity;
      unit = lead.unit;
      if (lead.kcal) kcalAmount = lead.quantity;
      final bareUnit = lead.unit != null && _numberValue(tokens[0]) == null;
      tokens.removeRange(0, lead.end);
      // "bottle water 2": a unit word with no number of its own takes the
      // count that trails the food.
      if (bareUnit &&
          tokens.length >= 2 &&
          _isDigits(tokens.last) &&
          !tokens.last.contains(RegExp('[.,]'))) {
        quantity = _numberValue(tokens.removeLast());
      } else if (bareUnit &&
          tokens.length == 1 &&
          _isDigits(tokens.first) &&
          !tokens.first.contains(RegExp('[.,]'))) {
        // "bottle 2": a count and no food. Not understood, shown as typed.
        tokens.clear();
      }
    }
  } else if (unit == null) {
    final u = _readUnit(tokens, 0);
    if (u != null) {
      unit = u.$1;
      tokens.removeRange(0, u.$2);
    }
  }

  // Amount after the food: "rice 1 cup", "chicken breast 200g", "eggs 2".
  var numberAfterFood = false;
  if (quantity == null && unit == null) {
    for (var i = 1; i < tokens.length; i++) {
      if (!_isDigits(tokens[i]) && !_fraction.hasMatch(tokens[i])) continue;
      final a = _readAmount(tokens, i);
      if (a == null) continue;
      final countsParts =
          a.unit == null &&
          a.end + 1 == tokens.length &&
          _partWords.contains(tokens[a.end]);
      if (a.unit != null || a.kcal || a.end == tokens.length || countsParts) {
        quantity = a.quantity;
        unit = a.unit;
        if (a.kcal) kcalAmount = a.quantity;
        numberAfterFood = a.unit == null && !a.kcal;
        tokens.removeRange(i, a.end);
        break;
      }
    }
  }

  // "wine bottle", "beer bottle": the bottle after the food is one bottle.
  if (quantity == null &&
      unit == null &&
      tokens.length >= 2 &&
      _unitWords[tokens.last] == MeasureUnit.bottle) {
    quantity = 1;
    unit = MeasureUnit.bottle;
    tokens.removeLast();
  }

  final food = [
    for (final t in tokens)
      if (!_fillers.contains(t)) t,
  ].join(' ');

  if (food.isEmpty && quantity == null && unit == null) return null;
  // A lone Hebrew unit word ("בקבוק") was translated away before this
  // phrase got here: show it the way it was typed.
  if (food.isEmpty &&
      typedHebrew &&
      (!original.contains(' ') || unit != null && kcalAmount == null)) {
    original = untranslateHebrew(original, typedHebrew: true);
  }

  final given = quantity != null;
  var gramsAssumed = false;
  if (kcalAmount != null) {
    // Grams come from the food's calories (see DescribeEngine); until then
    // the number rides in [quantity].
    return ParsedPhrase(
      original: original,
      quantity: kcalAmount,
      unit: MeasureUnit.gram,
      foodText: food,
      quantityGiven: true,
      kcalAmount: kcalAmount,
    );
  }
  if (quantity != null && unit == null) {
    // "rice 150" means grams; "2 eggs" means pieces.
    gramsAssumed = quantity >= 20;
    unit = gramsAssumed ? MeasureUnit.gram : MeasureUnit.piece;
  }
  return ParsedPhrase(
    original: original,
    quantity: quantity ?? 1,
    unit: unit,
    foodText: food,
    quantityGiven: given,
    numberAfterFood: numberAfterFood,
    gramsAssumed: gramsAssumed,
  );
}

bool _isDigits(String t) => _number.hasMatch(t);

typedef _Amount = ({double quantity, MeasureUnit? unit, int end, bool kcal});

/// Reads "[number] [fraction] [x] [unit] [of]" starting at [start]. A bare
/// unit ("cup of coffee") counts as 1. Returns null when there's no amount.
_Amount? _readAmount(List<String> tokens, int start) {
  var i = start;
  double? q;
  if (i < tokens.length && (tokens[i] == 'a' || tokens[i] == 'an')) {
    // "a banana", "a cup of"; "a" alone isn't an amount.
    if (i + 1 < tokens.length) {
      q = 1;
      i++;
      final n = _numberValue(tokens[i]);
      if (n != null && !_isDigits(tokens[i])) {
        // "a couple of", "a dozen"
        q = n;
        i++;
      }
    }
  } else if (i < tokens.length) {
    final n = _numberValue(tokens[i]);
    if (n != null) {
      q = n;
      i++;
      // mixed fraction "1 1/2"
      if (i < tokens.length && _fraction.hasMatch(tokens[i])) {
        q += _numberValue(tokens[i])!;
        i++;
      }
      if (i < tokens.length && tokens[i] == 'x') i++;
    }
  }
  // "200 kcal chocolate": calories, not a unit.
  if (q != null &&
      i < tokens.length &&
      _kcalWords.contains(tokens[i]) &&
      _readUnit(tokens, i) == null) {
    i++;
    if (i < tokens.length && tokens[i] == 'of') i++;
    return (quantity: q, unit: null, end: i, kcal: true);
  }
  final u = _readUnit(tokens, i);
  if (u != null) {
    i = u.$2;
    q ??= 1;
  }
  if (q == null) return null;
  if (i < tokens.length && tokens[i] == 'of') i++;
  return (quantity: q, unit: u?.$1, end: i, kcal: false);
}

/// The unit at [i] (one or two words) and the index after it.
(MeasureUnit, int)? _readUnit(List<String> tokens, int i) {
  if (i >= tokens.length) return null;
  if (i + 1 < tokens.length) {
    final two = _twoWordUnits['${tokens[i]} ${tokens[i + 1]}'];
    if (two != null) return (two, i + 2);
  }
  final one = _unitWords[tokens[i]] ?? _packWords[tokens[i]];
  return one == null ? null : (one, i + 1);
}

// ------------------------------------------------------------ normalizing

const _pluralExceptions = {
  'hummus',
  'houmous',
  'humus',
  'couscous',
  'asparagus',
  'bus',
  'glass',
  'grass',
  'swiss',
  'cheese',
  'bissli',
  'series',
  'species',
  'molasses',
};

/// Singular form of a lowercase word, good enough for matching food names
/// (eggs -> egg, tomatoes -> tomato, berries -> berry, slices -> slice).
String singularize(String word) {
  final w = word;
  if (w.length <= 3 || _pluralExceptions.contains(w)) return w;
  if (w.endsWith('ies')) return '${w.substring(0, w.length - 3)}y';
  if (w.endsWith('oes')) return w.substring(0, w.length - 2);
  if (RegExp(r'(?:ss|x|ch|sh)es$').hasMatch(w)) {
    return w.substring(0, w.length - 2);
  }
  if (w.endsWith('ss') || w.endsWith('us') || w.endsWith('is')) return w;
  if (w.endsWith('s')) return w.substring(0, w.length - 1);
  return w;
}
