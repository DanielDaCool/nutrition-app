/// A pre-pass that lets the English meal parser read Hebrew: it rewrites
/// Hebrew function words (numbers, units, "and", "with", fillers, meal words)
/// to the English tokens the parser knows and leaves Hebrew food words as
/// they are, to be matched against the Hebrew aliases in `hebrew_foods.dart`.
///
/// Pure Dart: no Flutter or DB imports.
library;

import 'hebrew_foods.dart';

const _letters = r'\u05D0-\u05EA';
final _hebrewLetter = RegExp('[$_letters]');

/// True when [text] has a Hebrew letter.
bool hasHebrew(String text) => _hebrewLetter.hasMatch(text);

// ----------------------------------------------------------------- tables

const Map<String, String> _numbers = {
  'אחד': '1',
  'אחת': '1',
  'שני': '2',
  'שתי': '2',
  'שניים': '2',
  'שנים': '2',
  'שתים': '2',
  'שתיים': '2',
  'שלוש': '3',
  'שלושה': '3',
  'ארבע': '4',
  'ארבעה': '4',
  'חמש': '5',
  'חמישה': '5',
  'שש': '6',
  'שישה': '6',
  'שבע': '7',
  'שבעה': '7',
  'שמונה': '8',
  'תשע': '9',
  'תשעה': '9',
  'עשר': '10',
  'עשרה': '10',
  'עשרים': '20',
  'שלושים': '30',
  'ארבעים': '40',
  'חמישים': '50',
  'שישים': '60',
  'שבעים': '70',
  'שמונים': '80',
  'תשעים': '90',
  'מאה': '100',
  'מאתיים': '200',
  'שליש': '1/3',
  'תריסר': 'dozen',
  'חצי': 'half',
  'רבע': 'quarter',
  'רבעי': 'quarter',
  'זוג': '2',
  'כמה': 'few',
};

const Map<String, String> _units = {
  'גרם': 'g',
  'גרמים': 'g',
  'גר': 'g',
  'גרמ': 'g',
  'ג': 'g',
  'יח': 'piece',
  'קג': 'kg',
  'קילו': 'kg',
  'קילוגרם': 'kg',
  'מל': 'ml',
  'מיליליטר': 'ml',
  'ליטר': 'l',
  'ליטרים': 'l',
  'כף': 'tbsp',
  'כפות': 'tbsp',
  'כפ': 'tbsp',
  'כפית': 'tsp',
  'כפיות': 'tsp',
  'כוס': 'cup',
  'כוסות': 'cups',
  'פרוסה': 'slice',
  'פרוסות': 'slices',
  'פרוסת': 'slice',
  'יחידה': 'piece',
  'יחידות': 'pieces',
  'חתיכה': 'piece',
  'חתיכות': 'pieces',
  'חתיכת': 'piece',
  'מנה': 'serving',
  'מנות': 'servings',
  'מנת': 'serving',
  'קערה': 'bowl',
  'קערת': 'bowl',
  'צלחת': 'plate',
  'חופן': 'handful',
  'קופסה': 'can',
  'קופסת': 'can',
  'פחית': 'can',
  'פחיות': 'cans',
  'קופסאות': 'cans',
  'סקופ': 'scoop',
  'שיניים': 'cloves',
  'שן': 'clove',
  'בקבוק': 'bottle',
  'בקבוקי': 'bottle',
  'בקבוקים': 'bottles',
  'שקית': 'serving',
  'שקיות': 'servings',
  'חבילה': 'serving',
  'חבילות': 'servings',
  'חבילת': 'serving',
  'אריזה': 'serving',
  'אריזות': 'servings',
  'אריזת': 'serving',
};

final Set<String> _unitTokens = _units.values.toSet();

const _fillerWords = [
  'אכלתי',
  'אכלנו',
  'שתיתי',
  'שתינו',
  'אני',
  'היום',
  'בערך',
  'כ',
  'קצת',
  'עוד',
  'עד',
  'גם',
  'של',
  'את',
  'כמו',
  'בבוקר',
  'בצהריים',
  'בצהרים',
  'בערב',
];

const Map<String, String> _separators = {
  'ו': 'and',
  'וגם': 'and',
  'ועוד': 'and',
  'עם': 'with',
  'ועם': 'with',
  'פלוס': 'plus',
  'ופלוס': 'plus',
  'ארוחת': ',',
  'או': 'or',
  'בלי': 'without',
  'ללא': 'without',
};

final Map<String, String> _function = {
  ..._numbers,
  ..._units,
  for (final f in _fillerWords) f: '',
  ..._separators,
};

/// Hebrew words of the food names; a token with one of the prefix letters
/// stripped has to land on one of these (or a function word) to be split.
final Set<String> _foodWords = {
  for (final names in hebrewAliases.values)
    for (final n in names)
      for (final w in n.split(RegExp(r'\s+')))
        if (hasHebrew(w)) w,
};

const _prefixLetters = 'והבלמשכ';

/// Breads a food can come in: "שניצל בפיתה" is a schnitzel and a pita.
const _carriers = {
  'פיתה',
  'פיתות',
  'לחמניה',
  'לחמניות',
  'לאפה',
  'טורטיה',
  'בגט',
  'לחם',
  'חלה',
  'טוסט',
};

/// Words after a ב that describe how the food is made or served, not a
/// second food: "עוף ברוטב", "ביצה בעין", "פירה בחמאה" stay one item.
const _modifierAfterB = {
  'רוטב',
  'שמנת',
  'פירות',
  'עין',
  'שמן',
  'מים',
  'תבלינים',
  'ציפוי',
  'גריל',
  'תנור',
  'סיר',
  'צלי',
  'אפייה',
};

/// Foods that are a real second item when they follow "X ב" ("אורז בעדשים").
/// Other foods after a ב split only when the first food is a bread ("לחם
/// בחמאה"): when ambiguous one item beats an invented extra row.
const _sideAfterB = {
  'עדשים',
  'אפונה',
  'שעועית',
  'אורז',
  'פסטה',
  'קוסקוס',
  'חומוס',
  'טחינה',
};

/// Whether a ב-prefixed word after a food is a second food.
bool _splitsAfterB(String rest, bool isFood, List<String> out) {
  if (_modifierAfterB.contains(rest)) return false;
  if (_carriers.contains(rest)) return true;
  if (!isFood) return false;
  if (out.isNotEmpty && _carriers.contains(out.last)) return true;
  return _sideAfterB.contains(rest);
}

// ---------------------------------------------------------------- pre-pass

// Bidi marks and zero-width characters, which the text may carry from an RTL
// keyboard or a paste; they would otherwise stick to a word.
final _invisible = RegExp(
  '[\u200B-\u200F\u061C\u202A-\u202E\u2066-\u2069\uFEFF]',
);
final _unicodeSpace = RegExp(
  '[\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]',
);
// A comma or semicolon glued to a word; not the comma inside "1,5".
final _gluedComma = RegExp('(?<!\\d),|,(?!\\d)|;');

final _niqqud = RegExp('[\u0591-\u05BD\u05BF-\u05C7]');
final _betweenQuotes = RegExp(
  '(?<=[$_letters])["\u05F4\u201C\u201D\'\u05F3\u2019](?=[$_letters])',
);
final _trailingGeresh = RegExp(
  '(?<=[$_letters])[\'\u05F3\u2019](?=\\s|\$|[,.;!?])',
);
final _rangeTo = RegExp('(\\d)\\s+עד\\s+(?=\\d)');
final _percentWord = RegExp('(\\d)\\s*\u05D0\u05D7\u05D5\u05D6');
final _andBeforeDigit = RegExp('(?<![$_letters])\u05D5-?(?=\\d)');
final _prefixBeforeDigit = RegExp('(?<![$_letters\\d])[בלמשכה]-?(?=\\d)');
final _prefixHyphen = RegExp(
  '(?<![$_letters])([$_prefixLetters])-(?=[$_letters])',
);
final _digitThenLetter = RegExp('(?<=\\d)(?=[$_letters])');
final _letterThenDigit = RegExp('(?<=[$_letters])(?=\\d)');
final _mealWord = RegExp(
  '(?<![$_letters])[בלמ]?\u05D0\u05E8\u05D5\u05D7\u05EA\\s+\u05D4?'
  '(?:בוקר|צהריים|צהרים|ערב|ביניים|ילדים|עשר)(?![$_letters])',
);
final _trailingPunct = RegExp(r'^(.*?)([,;.!?]+)$');

// Abbreviations that end in a geresh ("כפ׳", "פרוס'", "יח׳"): spelled out
// before the geresh is dropped.
final _abbreviations = <(RegExp, String)>[
  (RegExp('(?<=\\d)\\s*כ[\'׳’](?=\\s|\$|[,.;!?])'), ' כף'),
  (RegExp('(?<![$_letters])כפ[\'׳’]'), 'כף'),
  (RegExp('(?<![$_letters])פרוס[\'׳’]'), 'פרוסה'),
  // Calories: "קל" alone is "light", so the short form needs a number.
  (RegExp('(?<=\\d)\\s*קל[\'׳’]?(?![$_letters])'), ' kcal '),
  (RegExp('(?<![$_letters])קלורי(?:ות|ה|ים)(?![$_letters])'), 'kcal'),
];
final _approx = RegExp('[~≈]');
final _slashBetween = RegExp('(?<=[$_letters])/(?=[$_letters])');

String _preClean(String text) {
  var t = text
      .replaceAll(_invisible, '')
      .replaceAll(_unicodeSpace, ' ')
      .replaceAll('\u05BE', '-')
      .replaceAll(_niqqud, '');
  for (final (re, to) in _abbreviations) {
    t = t.replaceAll(re, to);
  }
  t = t.replaceAll(_approx, ' ').replaceAll(_slashBetween, ' , ');
  t = t
      .replaceAll(_betweenQuotes, '')
      .replaceAll(_trailingGeresh, '')
      .replaceAll(RegExp(r'[()\[\]{}":]'), ' ')
      .replaceAllMapped(_gluedComma, (m) => ' ${m[0]} ')
      .replaceAllMapped(_rangeTo, (m) => '${m[1]} to ')
      .replaceAllMapped(_percentWord, (m) => '${m[1]}%')
      .replaceAll(_andBeforeDigit, ' and ')
      .replaceAll(_prefixBeforeDigit, ' ')
      .replaceAllMapped(_prefixHyphen, (m) => m[1]!)
      .replaceAll(_digitThenLetter, ' ')
      .replaceAll(_letterThenDigit, ' ')
      .replaceAll(_mealWord, ' , ');
  return _splitNumberWords(t);
}

/// "אחד-עשר" / "שתים־עשרה" / "שלושהעשר" (a hyphen or nothing between the
/// parts of a number) become separate words, which the number folding
/// reads: "אחד עשר" -> 11.
String _splitNumberWords(String t) {
  bool isNumberWord(String w) {
    final bare = w.startsWith('ו') ? w.substring(1) : w;
    return _isNumberWord(w) || _isNumberWord(bare);
  }

  return t
      .replaceAllMapped(RegExp('[$_letters]+(?:-[$_letters]+)+'), (m) {
        final parts = m[0]!.split('-');
        return parts.every(isNumberWord) ? parts.join(' ') : m[0]!;
      })
      .replaceAllMapped(_gluedTeen, (m) => '${m[1]} ${m[2]}');
}

bool _isNumberWord(String w) =>
    _digitWords.containsKey(w) ||
    _tensWords.containsKey(w) ||
    _constructDigits.containsKey(w) ||
    const {
      'עשר',
      'עשרה',
      'מאה',
      'מאות',
      'מאתיים',
      'אלף',
      'אלפים',
      'אלפיים',
    }.contains(w);

// A digit word and "עשר/עשרה" written as one word: "שלושהעשר", "אחתעשרה".
final _gluedTeen = RegExp(
  '(?<![$_letters])(אחד|אחת|שני|שתי|שניים|שנים|שתים|שתיים|שלוש|שלושה|ארבע|'
  'ארבעה|חמש|חמישה|שש|שישה|שבע|שבעה|שמונה|תשע|תשעה)(עשרה|עשר)'
  '(?![$_letters])',
);

// -------------------------------------------------------------- translation

/// Rewrites the Hebrew function words of [text] to English tokens ("2 ביצים
/// ופרוסת לחם" -> "2 ביצים and slice לחם"). Text without Hebrew is returned
/// unchanged, and translating twice gives the same result as once.
String translateHebrew(String text) {
  text = normalizeDigits(text);
  if (!hasHebrew(text)) return text.replaceAll(_invisible, '');
  // No Hebrew word is this long; a paste of one repeated letter would
  // otherwise cost a full comparison per letter.
  text = text.replaceAllMapped(
    RegExp(r'\S{41,}'),
    (m) => hasHebrew(m[0]!) ? m[0]!.substring(0, 40) : m[0]!,
  );
  return [for (final line in _preClean(text).split('\n')) _line(line)]
      .join('\n');
}

final _nonAsciiDigit = RegExp('[\u0660-\u0669\u06F0-\u06F9\uFF10-\uFF19]');

/// Arabic-Indic (٣), Persian (۳) and full-width (３) digits as ASCII digits,
/// and the Arabic decimal and thousands marks as "." and ",".
String normalizeDigits(String text) {
  if (!_nonAsciiDigit.hasMatch(text) &&
      !text.contains('\u066B') &&
      !text.contains('\u066C')) {
    return text;
  }
  return text
      .replaceAll('\u066B', '.')
      .replaceAll('\u066C', ',')
      .replaceAllMapped(_nonAsciiDigit, (m) {
        final c = m[0]!.codeUnitAt(0);
        final base = c >= 0xFF10
            ? 0xFF10
            : c >= 0x06F0
            ? 0x06F0
            : 0x0660;
        return '${c - base}';
      });
}

String _line(String line) {
  final entries = <(String, String)>[];
  for (final tok in line.split(RegExp(r'[ \t]+'))) {
    if (tok.isEmpty) continue;
    if (!hasHebrew(tok)) {
      entries.add((tok, ''));
      continue;
    }
    var stem = tok;
    var punct = '';
    final m = _trailingPunct.firstMatch(tok);
    if (m != null && m[1]!.isNotEmpty) {
      stem = m[1]!;
      punct = m[2]!;
    }
    entries.add((stem, punct));
  }
  final out = <String>[];
  final carrierWith = <int>[];
  for (final (stem, punct) in _foldNumbers(entries)) {
    if (!hasHebrew(stem)) {
      out.add(stem);
    } else {
      final before = out.length;
      _word(stem, out);
      // A "with" that came from a ב prefix ("בחמאה"), not from "עם".
      if (out.length > before && out[before] == 'with' && stem != 'עם') {
        carrierWith.add(before);
      }
    }
    for (final p in punct.split('')) {
      out.add(p);
    }
  }
  for (final at in carrierWith) {
    _moveAmountBeforeCarrier(out, at);
  }
  _proteinPowder(out);
  _foldHalves(out);
  _shareFood(out);
  return out.join(' ');
}

/// "לחם בחמאה 2 פרוסות" is "לחם with חמאה 2 slices": the amount at the end
/// belongs to the first food, so it moves in front of the "with" at [at]
/// ("לחם 2 slices with חמאה"). Left alone when the first food already has
/// an amount or the second is only an amount.
void _moveAmountBeforeCarrier(List<String> t, int at) {
  var end = at + 1;
  while (end < t.length && !_isBoundary(t[end])) {
    end++;
  }
  var start = at;
  while (start > 0 && !_isBoundary(t[start - 1])) {
    start--;
  }
  if (t.sublist(start, at).any(_hasNumber)) return;
  // "גבינה בלחם 2 פרוסות", "בשר בפיתה 2": a bare count or a count unit at
  // the end belongs to the carrier; only a weight or volume ("עוף בפיתה
  // 200 גרם") belongs to the first food.
  if (at + 1 < t.length &&
      _carriers.contains(t[at + 1]) &&
      end > at + 2 &&
      !_measureUnits.contains(t[end - 1])) {
    return;
  }
  // number + optional unit at the end of the second segment
  var j = end;
  if (j > at + 1 && _unitTokens.contains(t[j - 1])) j--;
  if (j <= at + 1 || !_isNumber(t[j - 1])) return;
  j--;
  if (j <= at + 1) return;
  final amount = t.sublist(j, end);
  t.removeRange(j, end);
  t.insertAll(at, amount);
}

const _measureUnits = {'g', 'kg', 'ml', 'l'};

bool _isNumber(String s) => RegExp(r'^\d+(?:[.,]\d+)?$').hasMatch(s);

/// "11 and 12 ביצים" (from two glued number words): the food belongs to both
/// numbers, so "11 ביצים and 12 ביצים". Only when the first number stands
/// alone between boundaries.
void _shareFood(List<String> t) {
  for (var i = 0; i + 3 < t.length; i++) {
    if (!_isDigits(t[i]) || t[i + 1] != 'and' || !_isDigits(t[i + 2])) continue;
    if (i > 0 && !_isBoundary(t[i - 1])) continue;
    var end = i + 3;
    while (end < t.length && !_isBoundary(t[end])) {
      end++;
    }
    final tail = t.sublist(i + 3, end);
    if (tail.isEmpty || !tail.any(hasHebrew)) continue;
    t.insertAll(i + 1, tail);
    i += tail.length;
  }
}

bool _isDigits(String s) => RegExp(r'^\d+$').hasMatch(s);

void _word(String stem, List<String> out) {
  if (stem == 'אחת' || stem == 'אחד') {
    // "פרוסה אחת לחם": one slice, the "one" is already in the unit.
    if (out.isNotEmpty && _unitTokens.contains(out.last)) return;
  }
  final mapped = _function[stem];
  if (mapped != null) {
    if (mapped.isNotEmpty) out.add(mapped);
    return;
  }
  if (_foodWords.contains(stem) ||
      hebrewModifierWords.contains(stem) ||
      !RegExp('^[$_letters]+\$').hasMatch(stem)) {
    out.add(stem);
    return;
  }
  // A close typo of another food word beats a prefix reading: "שקוקה" is a
  // misspelled שקשוקה, not ש + קוקה; "במבר" is במבה, not ב + מ + בר.
  final typoOf = [
    for (final w in _foodWords)
      if (isHebrewTypoOf(stem, w)) w,
  ];
  for (var k = 1; k <= 2; k++) {
    if (stem.length - k < 2) break;
    final prefix = stem.substring(0, k);
    if (prefix.split('').any((c) => !_prefixLetters.contains(c))) break;
    final rest = stem.substring(k);
    final isFunction = _function.containsKey(rest);
    final isFood = _foodWords.contains(rest);
    if (typoOf.any((w) => w != rest) && !isFunction) continue;
    // Two prefix letters leave a real word of 3+ letters ("במבר" is not
    // ב + מ + בר).
    if (k == 2 && isFood && !isFunction && rest.length < 3) continue;
    if (isFunction ||
        isFood ||
        (prefix == 'ו' && hebrewKnownWords.contains(rest))) {
      if (prefix.startsWith('ו')) out.add('and');
      // "שניצל בפיתה", "פיתה בחומוס": the food in or on another food is two
      // items, not one phrase with a dropped ב.
      if (prefix == 'ב' &&
          _splitsAfterB(rest, isFood && !isFunction, out) &&
          out.isNotEmpty &&
          hasHebrew(out.last) &&
          isKnownHebrewWord(out.last)) {
        out.add('with');
      }
      _word(rest, out);
      return;
    }
  }
  // An unknown word glued to "and" after a food word ("ביצים וסשימי", "ביצה
  // ומים"): the food is a new item, not part of the previous one. A dropped
  // item is worse than a phantom row, so when ambiguous this splits; only
  // the never-split modifiers ("ורוד", "וופל", "ויסקי": see
  // hebrewModifierWords) and words under 4 letters stay whole.
  if (stem.startsWith('ו') && stem.length >= 4 && out.isNotEmpty) {
    final prev = out.last;
    final rest = stem.substring(1);
    if (hasHebrew(prev) && !hebrewModifierWords.contains(rest)) {
      out.add('and');
      // "וודקה" / "ויטמין" are the whole word after the "and".
      out.add(hebrewKnownWords.contains(stem) ? stem : rest);
      return;
    }
  }
  out.add(stem);
}

// ------------------------------------------------------------ number words

const Map<String, int> _digitWords = {
  'אחד': 1,
  'אחת': 1,
  'שני': 2,
  'שתי': 2,
  'שניים': 2,
  'שתיים': 2,
  'שנים': 2,
  'שתים': 2,
  'שלוש': 3,
  'שלושה': 3,
  'ארבע': 4,
  'ארבעה': 4,
  'חמש': 5,
  'חמישה': 5,
  'שש': 6,
  'שישה': 6,
  'שבע': 7,
  'שבעה': 7,
  'שמונה': 8,
  'תשע': 9,
  'תשעה': 9,
};

const Map<String, int> _tensWords = {
  'עשרים': 20,
  'שלושים': 30,
  'ארבעים': 40,
  'חמישים': 50,
  'שישים': 60,
  'שבעים': 70,
  'שמונים': 80,
  'תשעים': 90,
};

enum _Kind { unit, ten, teen, tens, hundreds, thousands }

typedef _Part = ({int value, int end, _Kind kind});

/// One number word group at [i]: "חמש", "עשר", "שלוש עשרה", "עשרים",
/// "מאה", "מאתיים", "שלוש מאות". With [vav] the word must carry the "and"
/// prefix ("וחמש"), which is stripped.
_Part? _part(List<String> t, int i, {required bool vav}) {
  if (i >= t.length) return null;
  var w = t[i];
  if (vav) {
    if (!w.startsWith('ו')) return null;
    w = w.substring(1);
  }
  if (w == 'אלף') return (value: 1000, end: i + 1, kind: _Kind.thousands);
  if (w == 'אלפיים') return (value: 2000, end: i + 1, kind: _Kind.thousands);
  final nextWord = i + 1 < t.length ? t[i + 1] : '';
  if (nextWord == 'אלפים' || nextWord == 'אלף') {
    final k = _digitWords[w] ?? _constructDigits[w];
    if (k != null) {
      return (value: k * 1000, end: i + 2, kind: _Kind.thousands);
    }
  }
  if (w == 'מאה') return (value: 100, end: i + 1, kind: _Kind.hundreds);
  if (w == 'מאתיים') return (value: 200, end: i + 1, kind: _Kind.hundreds);
  final tens = _tensWords[w];
  if (tens != null) return (value: tens, end: i + 1, kind: _Kind.tens);
  if (w == 'עשר' || w == 'עשרה') {
    return (value: 10, end: i + 1, kind: _Kind.ten);
  }
  final d = _digitWords[w];
  if (d == null) return null;
  final next = i + 1 < t.length ? t[i + 1] : '';
  if (next == 'עשר' || next == 'עשרה') {
    return (value: 10 + d, end: i + 2, kind: _Kind.teen);
  }
  if (next == 'מאות') return (value: d * 100, end: i + 2, kind: _Kind.hundreds);
  return (value: d, end: i + 1, kind: _Kind.unit);
}

({int value, int end})? _readNumber(List<String> t, int i) {
  final first = _part(t, i, vav: false);
  if (first == null) return null;
  var total = first.value;
  var end = first.end;
  var kind = first.kind;
  while (kind == _Kind.hundreds ||
      kind == _Kind.tens ||
      kind == _Kind.thousands) {
    var next = _part(t, end, vav: true);
    // "מאה חמישים": hundreds and tens may follow without the "and".
    if (next == null && (kind == _Kind.hundreds || kind == _Kind.thousands)) {
      final bare = _part(t, end, vav: false);
      if (bare != null &&
          (bare.kind == _Kind.tens ||
              (kind == _Kind.thousands && bare.kind == _Kind.hundreds))) {
        next = bare;
      }
    }
    if (next == null) break;
    final ok = switch (kind) {
      _Kind.thousands => next.kind != _Kind.thousands,
      _Kind.hundreds =>
        next.kind != _Kind.hundreds && next.kind != _Kind.thousands,
      _ => next.kind == _Kind.unit,
    };
    if (!ok) break;
    total += next.value;
    end = next.end;
    kind = next.kind;
  }
  return (value: total, end: end);
}

/// Folds multi-word numbers into one token: "אחת עשרה" -> "11", "עשרים
/// וחמש" -> "25", "שלוש מאות" -> "300", "שלושה רבעים" -> "3/4". A lone
/// small number word is left to the single-word table.
List<(String, String)> _foldNumbers(List<(String, String)> entries) {
  final stems = [for (final e in entries) e.$1];
  final out = <(String, String)>[];
  var i = 0;
  while (i < entries.length) {
    // A word with trailing punctuation ends a number.
    int limit(int end) {
      for (var k = i; k < end - 1; k++) {
        if (entries[k].$2.isNotEmpty) return k + 1;
      }
      return end;
    }

    // "2 אלף" -> 2000.
    if (i + 1 < entries.length &&
        entries[i].$2.isEmpty &&
        _isDigits(stems[i]) &&
        stems[i].length <= 6 &&
        (stems[i + 1] == 'אלף' || stems[i + 1] == 'אלפים')) {
      out.add(('${int.parse(stems[i]) * 1000}', entries[i + 1].$2));
      i += 2;
      continue;
    }

    final fr = _readFraction(stems, i);
    if (fr != null && entries[i].$2.isEmpty) {
      out.add((fr.text, entries[i + 1].$2));
      i += 2;
      continue;
    }
    // "אחת עשרה ושתים עשרה": a teen glued to "and" is its own number.
    if (i > 0 && stems[i].startsWith('ו')) {
      final t = _part(stems, i, vav: true);
      if (t != null && t.kind == _Kind.teen && limit(t.end) == t.end) {
        out
          ..add(('and', ''))
          ..add(('${t.value}', entries[t.end - 1].$2));
        i = t.end;
        continue;
      }
    }
    final n = _readNumber(stems, i);
    if (n != null) {
      final end = limit(n.end);
      if (end == n.end && (end - i >= 2 || n.value >= 20)) {
        out.add(('${n.value}', entries[end - 1].$2));
        i = end;
        continue;
      }
    }
    out.add(entries[i]);
    i++;
  }
  return out;
}

const Map<String, int> _constructDigits = {
  'שלושת': 3,
  'ארבעת': 4,
  'חמשת': 5,
  'שמונת': 8,
  'תשעת': 9,
  'שבעת': 7,
  'ששת': 6,
};

/// "שלושה רבעים" -> 3/4, "שלושת רבעים" -> 3/4, "שני שליש" -> 2/3,
/// "שלושה שלישים" -> 1 (3/3). Two words at [i].
({String text})? _readFraction(List<String> stems, int i) {
  if (i + 1 >= stems.length) return null;
  final d = _digitWords[stems[i]] ?? _constructDigits[stems[i]];
  if (d == null) return null;
  final den = switch (stems[i + 1]) {
    'שלישים' || 'שליש' || 'שלישי' => 3,
    'רבעים' || 'רבע' || 'רבעי' => 4,
    _ => 0,
  };
  if (den == 0) return null;
  if (d == den) return (text: '1');
  return (text: '$d/$den');
}

const _powderUnits = {'g', 'kg', 'scoop', 'scoops', 'tbsp', 'tsp', 'serving'};

/// "30 גרם חלבון" and "סקופ חלבון" are protein powder; a bare "חלבון" or
/// "2 חלבונים" stays egg white.
void _proteinPowder(List<String> t) {
  for (var i = 1; i < t.length; i++) {
    if (t[i] != 'חלבון') continue;
    final prev = t[i - 1];
    final next = i + 1 < t.length ? t[i + 1] : '';
    if (next == 'ביצה' || next == 'ביצים') continue;
    final bigCount = _isDigits(prev) && int.parse(prev) >= 20;
    if (_powderUnits.contains(prev) || bigCount) {
      t.replaceRange(i, i + 1, ['אבקת', 'חלבון']);
      i++;
    }
  }
}

// ------------------------------------------------------------- typo check

/// True when [w] is a Hebrew word the app knows: a food word, a function
/// word, a modifier or a common word that is not a food.
bool isKnownHebrewWord(String w) =>
    _foodWords.contains(w) ||
    _function.containsKey(w) ||
    hebrewModifierWords.contains(w) ||
    hebrewKnownWords.contains(w);

/// Edit distance counting a swap of two neighbors as one edit; gives up
/// once it exceeds [limit].
int hebrewEditDistance(String a, String b, int limit) {
  if ((a.length - b.length).abs() > limit) return limit + 1;
  var prev2 = List<int>.filled(b.length + 1, 0);
  var prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    var rowMin = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      var v = [
        cur[j - 1] + 1,
        prev[j] + 1,
        prev[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      if (i > 1 &&
          j > 1 &&
          a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1) &&
          prev2[j - 2] + 1 < v) {
        v = prev2[j - 2] + 1;
      }
      cur[j] = v;
      if (v < rowMin) rowMin = v;
    }
    if (rowMin > limit) return limit + 1;
    prev2 = prev;
    prev = cur;
  }
  return prev[b.length];
}

/// Whether the typed word [said] is a likely typo of the food word [word].
/// Guarded, because Hebrew words are short and close to each other: both
/// need 4+ letters, one edit (a swap counts as one; two edits only for 5+
/// letters that share the first two), and a word the app already knows
/// (לימון, שוקו, שוקולד) is never "corrected" into another.
bool isHebrewTypoOf(String said, String word) {
  if (said == word || said.length < 4 || word.length < 4) return false;
  // Too far apart in length to be within two edits (and keeps a very long
  // word from costing a full comparison against every food word).
  if ((said.length - word.length).abs() > 2) return false;
  if (!RegExp('^[$_letters]+\$').hasMatch(said)) return false;
  if (isKnownHebrewWord(said)) return false;
  final d = hebrewEditDistance(said, word, 2);
  if (d <= 1) return true;
  return d == 2 &&
      said.length >= 5 &&
      word.length >= 5 &&
      said.substring(0, 2) == word.substring(0, 2);
}

/// True when the first strong letter of [text] is Hebrew (or Arabic), so a
/// text field should flow right to left.
bool startsRtl(String text) {
  for (final r in text.runes) {
    if ((r >= 0x0590 && r <= 0x08FF) || (r >= 0xFB1D && r <= 0xFDFF)) {
      return true;
    }
    if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) return false;
  }
  return false;
}

/// "2 and half" (from "2 וחצי") -> "2 1/2"; "cup and half" -> "1 1/2 cup";
/// "2 cups and half" -> "2 1/2 cups".
void _foldHalves(List<String> t) {
  for (var i = 1; i + 1 < t.length; i++) {
    if (t[i] != 'and' || t[i + 1] != 'half') continue;
    final prev = t[i - 1];
    if (_isDigits(prev)) {
      t.replaceRange(i, i + 2, ['1/2']);
    } else if (_unitTokens.contains(prev)) {
      if (i >= 2 && _isDigits(t[i - 2])) {
        t.replaceRange(i, i + 2, []);
        t.insert(i - 1, '1/2');
      } else {
        t.replaceRange(i, i + 2, []);
        t.insert(i - 1, '1 1/2');
      }
    } else if (hasHebrew(prev) &&
        (i + 2 >= t.length ||
            (!hasHebrew(t[i + 2]) && !_unitTokens.contains(t[i + 2])))) {
      // "ביצה וחצי" -> 1.5 eggs, "3 ביצים וחצי" -> 3.5 eggs.
      var start = i - 1;
      while (start > 0 && !_isBoundary(t[start - 1])) {
        start--;
      }
      final phrase = t.sublist(start, i);
      final count = _isDigits(phrase.first) ? int.parse(phrase.first) : null;
      if (count != null && !phrase.skip(1).any(_hasNumber)) {
        t.replaceRange(i, i + 2, []);
        t[start] = '$count.5';
      } else if (count == null && !phrase.any(_hasNumber)) {
        t.replaceRange(i, i + 2, []);
        t.insert(start, '1.5');
      }
    }
  }
}

bool _isBoundary(String tok) =>
    const {'and', 'with', 'plus', ',', ';', '.'}.contains(tok);

bool _hasNumber(String tok) => RegExp(r'\d').hasMatch(tok) || tok == 'half';

// ------------------------------------------------------------------ display

const Map<String, String> _back = {
  'g': 'גרם',
  'kg': 'קילו',
  'ml': 'מל',
  'l': 'ליטר',
  'tbsp': 'כף',
  'tsp': 'כפית',
  'cup': 'כוס',
  'cups': 'כוסות',
  'slice': 'פרוסה',
  'slices': 'פרוסות',
  'piece': 'יחידה',
  'pieces': 'יחידות',
  'serving': 'מנה',
  'servings': 'מנות',
  'bowl': 'קערה',
  'plate': 'צלחת',
  'handful': 'חופן',
  'can': 'קופסה',
  'cans': 'קופסאות',
  'scoop': 'סקופ',
  'bottle': 'בקבוק',
  'bottles': 'בקבוקים',
  'half': 'חצי',
  'quarter': 'רבע',
  'dozen': 'תריסר',
  'few': 'כמה',
  'kcal': 'קלוריות',
  'with': 'עם',
  'plus': 'פלוס',
  'or': 'או',
  'without': 'בלי',
};

const Map<String, String> _backPlural = {
  'tbsp': 'כפות',
  'tsp': 'כפיות',
  'cup': 'כוסות',
  'slice': 'פרוסות',
  'piece': 'יחידות',
  'serving': 'מנות',
  'bowl': 'קערות',
  'plate': 'צלחות',
  'handful': 'חופנים',
  'can': 'קופסאות',
  'scoop': 'סקופים',
};

/// Hebrew label of [unitToken] (an English unit token such as "tbsp") for
/// [quantity]: plural from 2 up ("כפות"), singular otherwise. Null when the
/// token has no Hebrew form.
String? hebrewUnitLabel(String unitToken, double quantity) => quantity > 1
    ? (_backPlural[unitToken] ?? _back[unitToken])
    : _back[unitToken];

/// Turns the English tokens [translateHebrew] wrote back into Hebrew, so a
/// phrase can be shown the way the user typed it ("2 tbsp" -> "2 כפות").
/// Text without Hebrew is returned unchanged.
///
/// [typedHebrew] says the text was typed in Hebrew even if [text] is all
/// English tokens now (a lone "בקבוק" became "bottle").
String untranslateHebrew(String text, {bool typedHebrew = false}) {
  if (!typedHebrew && !hasHebrew(text)) return text;
  final words = text.split(' ');
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final n = i > 0 ? double.tryParse(words[i - 1]) : null;
    words[i] = n != null && n > 1 && _backPlural.containsKey(w)
        ? _backPlural[w]!
        : _back[w] ?? w;
  }
  return words.join(' ');
}

const Map<String, String> _explainUnits = {
  'g': 'גרם',
  'kg': 'ק״ג',
  'ml': 'מ״ל',
  'l': 'ליטר',
  'glass': 'כוס',
  'glasses': 'כוסות',
  'handfuls': 'חופנים',
  'bowls': 'קערות',
  'plates': 'צלחות',
  'cans': 'קופסאות',
  'pcs': 'יחידות',
  'pc': 'יחידה',
};

const List<(String, String)> _explainPhrases = [
  ('No amount given, guessed', 'לא צוינה כמות, הוערכו'),
  ('serving on the label', 'מנה לפי התווית'),
  ('your usual', 'הרגיל שלך'),
  ('(rough guess)', '(הערכה גסה)'),
  ('(capped, check the amount)', '(מוגבל, כדאי לבדוק את הכמות)'),
  (
    'Too few calories in this food to work out an amount from them',
    'אין מספיק קלוריות במזון הזה כדי לחשב כמות לפי קלוריות',
  ),
  ('kcal per 100 g', 'קלוריות ל-100 גרם'),
  ('kcal', 'קלוריות'),
  ('typical values', 'ערכים טיפוסיים'),
  ('You set', 'הגדרת'),
  ('label:', 'תווית:'),
  ('portion', 'מנה'),
  ('serving', 'מנה'),
  ('g/ml', 'גרם/מ״ל'),
];

/// Hebrew form of an English explanation line such as "5 tbsp × 20 g · typical
/// values" ("5 כפות × 20 גרם · ערכים טיפוסיים"). Display only: words it
/// doesn't know (a food's own serving name) stay as they are.
String hebrewExplanation(String text) {
  var t = text;
  for (final (en, he) in _explainPhrases) {
    t = t.replaceAll(en, he);
  }
  final words = t.split(' ');
  for (var i = 0; i < words.length; i++) {
    final raw = words[i];
    final m = RegExp(r'^(\(?)([A-Za-z/]+)(\)?)$').firstMatch(raw);
    if (m == null) continue;
    final w = m[2]!;
    final n = i > 0 ? double.tryParse(words[i - 1]) : null;
    final plural = n != null && n > 1;
    final he = _explainUnits[w] ?? (plural ? _backPlural[w] : null) ?? _back[w];
    if (he != null) words[i] = '${m[1]}$he${m[3]}';
  }
  return words.join(' ');
}
