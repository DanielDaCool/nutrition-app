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
  'שליש': '1/3',
  'תריסר': 'dozen',
  'חצי': 'half',
  'רבע': 'quarter',
  'זוג': '2',
  'כמה': 'few',
};

const Map<String, String> _units = {
  'גרם': 'g',
  'גרמים': 'g',
  'גר': 'g',
  'גרמ': 'g',
  'קג': 'kg',
  'קילו': 'kg',
  'קילוגרם': 'kg',
  'מל': 'ml',
  'מיליליטר': 'ml',
  'ליטר': 'l',
  'ליטרים': 'l',
  'כף': 'tbsp',
  'כפות': 'tbsp',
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
  'עם': 'with',
  'ועם': 'with',
  'פלוס': 'plus',
  'ופלוס': 'plus',
  'ארוחת': ',',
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
  '(?:בוקר|צהריים|צהרים|ערב|ביניים)(?![$_letters])',
);
final _trailingPunct = RegExp(r'^(.*?)([,;.!?]+)$');

String _preClean(String text) {
  var t = text
      .replaceAll(_invisible, '')
      .replaceAll(_unicodeSpace, ' ')
      .replaceAll('\u05BE', '-')
      .replaceAll(_niqqud, '');
  t = t
      .replaceAll(_betweenQuotes, '')
      .replaceAll(_trailingGeresh, '')
      .replaceAll(RegExp(r'[()\[\]{}":]'), ' ')
      .replaceAllMapped(_gluedComma, (m) => ' ${m[0]} ')
      .replaceAllMapped(_percentWord, (m) => '${m[1]}%')
      .replaceAll(_andBeforeDigit, ' and ')
      .replaceAll(_prefixBeforeDigit, ' ')
      .replaceAllMapped(_prefixHyphen, (m) => m[1]!)
      .replaceAll(_digitThenLetter, ' ')
      .replaceAll(_letterThenDigit, ' ')
      .replaceAll(_mealWord, ' , ');
  return t;
}

// -------------------------------------------------------------- translation

/// Rewrites the Hebrew function words of [text] to English tokens ("2 ביצים
/// ופרוסת לחם" -> "2 ביצים and slice לחם"). Text without Hebrew is returned
/// unchanged, and translating twice gives the same result as once.
String translateHebrew(String text) {
  if (!hasHebrew(text)) return text;
  return [for (final line in _preClean(text).split('\n')) _line(line)]
      .join('\n');
}

String _line(String line) {
  final out = <String>[];
  for (final tok in line.split(RegExp(r'[ \t]+'))) {
    if (tok.isEmpty) continue;
    if (!hasHebrew(tok)) {
      out.add(tok);
      continue;
    }
    var stem = tok;
    var punct = '';
    final m = _trailingPunct.firstMatch(tok);
    if (m != null && m[1]!.isNotEmpty) {
      stem = m[1]!;
      punct = m[2]!;
    }
    _word(stem, out);
    for (final p in punct.split('')) {
      out.add(p);
    }
  }
  _foldHalves(out);
  return out.join(' ');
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
  if (_foodWords.contains(stem) || !RegExp('^[$_letters]+\$').hasMatch(stem)) {
    out.add(stem);
    return;
  }
  for (var k = 1; k <= 2; k++) {
    if (stem.length - k < 2) break;
    final prefix = stem.substring(0, k);
    if (prefix.split('').any((c) => !_prefixLetters.contains(c))) break;
    final rest = stem.substring(k);
    if (_function.containsKey(rest) || _foodWords.contains(rest)) {
      if (prefix.startsWith('ו')) out.add('and');
      _word(rest, out);
      return;
    }
  }
  // An unknown word glued to "and" after a food word ("ביצים וסשימי"): the
  // food is a new item, not part of the previous one.
  if (stem.startsWith('ו') && stem.length >= 4 && out.isNotEmpty) {
    final prev = out.last;
    if (hasHebrew(prev)) {
      out
        ..add('and')
        ..add(stem.substring(1));
      return;
    }
  }
  out.add(stem);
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
  'half': 'חצי',
  'quarter': 'רבע',
  'dozen': 'תריסר',
  'few': 'כמה',
  'with': 'עם',
  'plus': 'פלוס',
};

/// Turns the English tokens [translateHebrew] wrote back into Hebrew, so a
/// phrase can be shown the way the user typed it. Text without Hebrew is
/// returned unchanged.
String untranslateHebrew(String text) {
  if (!hasHebrew(text)) return text;
  return text.split(' ').map((w) => _back[w] ?? w).join(' ');
}
