/// Compound food names: "garlic powder", "corn tortilla", "ביסלי בצל".
///
/// The matcher scores a phrase by its words, so a modifier that is a food of
/// its own ("garlic", "corn", "lemon") can win over the thing that was meant
/// (a powder, a tortilla, a cake). These rules keep the head of the name in
/// charge: a food that doesn't fit the head word is not offered.
///
/// Pure Dart: no Flutter or DB imports.
library;

import 'food_text.dart';
import 'hebrew_text.dart' show hasHebrew;
import 'food_matcher.dart';

/// Head words by kind. A phrase whose head word is one of these only matches
/// foods that have a word of the same kind in a name or alias. The head is
/// the last word in English and the first (the construct noun) in Hebrew.
const Map<String, List<String>> _headKinds = {
  'powder': ['powder', 'אבקת', 'אבקה'],
  'sauce': ['sauce', 'רוטב'],
  'oil': ['oil', 'שמן'],
  'vinegar': ['vinegar', 'חומץ'],
  'bun': ['bun', 'לחמניית', 'לחמניה', 'לחמנייה'],
  'cake': ['cake', 'עוגת', 'עוגה'],
  'tortilla': ['tortilla', 'טורטיית', 'טורטייה', 'טורטיה'],
  'chips': ['chip', 'crisp', 'צ׳יפס', "צ'יפס"],
  'butter': ['butter', 'חמאת', 'חמאה'],
  'spread': ['spread', 'ממרח'],
  'protein': ['protein', 'חלבון'],
  'juice': ['juice', 'מיץ'],
  'gum': ['gum'],
  'syrup': ['syrup', 'סירופ'],
};

/// Snack brands: next to a flavour or ingredient word ("ביסלי בצל", "bamba
/// peanut") the phrase is that snack, not the flavour.
const List<String> _snackWords = [
  'bissli',
  'bisli',
  'bamba',
  'doritos',
  'cheetos',
  'pringles',
  'ביסלי',
  'במבה',
  'דוריטוס',
  'צ׳יטוס',
  "צ'יטוס",
  'פרינגלס',
];

/// Foods that are often only the flavour or ingredient of another: they
/// must be what the phrase ends with (English) or starts with (Hebrew) to
/// count, so "garlic powder" is not garlic and "rice wine" is not wine.
const Set<String> _modifierFoods = {
  'builtin:lemon',
  'builtin:garlic',
  'builtin:corn',
  'builtin:peas',
  'builtin:sunflower_seeds',
  'builtin:beer',
  'builtin:red_wine',
  'builtin:white_wine',
  'builtin:vegetable_soup',
};

/// Names that are not the drink or food they contain.
final List<(RegExp, Set<String>)> _blocks = [
  (
    RegExp(
      r'\b(root|ginger|birch|cream) (beer|ale)\b|\bbeer (battered|batter|bread|cheese|nut|can chicken)',
    ),
    {'builtin:beer'},
  ),
  (
    RegExp(
      r'\b(rice|cooking|plum) wine\b|\bwine (gum|vinegar|sauce|glass|cooler)\b',
    ),
    {'builtin:red_wine', 'builtin:white_wine'},
  ),
  (
    RegExp('יין אורז|יין בישול|חומץ יין'),
    {'builtin:red_wine', 'builtin:white_wine'},
  ),
];

final List<(RegExp, Set<String>)> _riceWine = [
  (RegExp(r'\brice wine\b|יין אורז'), {'rice'}),
];

final Map<String, String> _kindOf = {
  for (final e in _headKinds.entries)
    for (final w in e.value)
      for (final t in foodTokens(w)) t: e.key,
};

final Set<String> _snackTokens = {
  for (final w in _snackWords) ...foodTokens(w),
};

final Map<String, Set<String>> _wordsCache = {};

Set<String> _wordsOf(FoodCandidate c) => _wordsCache.putIfAbsent(
  '${c.key}|${c.name}|${c.aliases.length}',
  () => {
    for (final n in [c.name, ...c.aliases]) ...foodTokens(n),
  },
);

/// The head word's kind for [tokens], or null.
String? _headKind(List<String> tokens) {
  if (tokens.length < 2) return null;
  final head = hasHebrew(tokens.first) ? tokens.first : tokens.last;
  return _kindOf[head];
}

/// Pairs that are one food, not two in a list: "tomato paste", "rice milk".
final RegExp _oneFood = RegExp(
  r'\b(tomato|onion|rice|apple|orange|potato|carrot|garlic|lemon|corn|pea|'
  r'sunflower|vegetable|veggie|vegan|plant|banana|tortilla|wheat|sesame) '
  r'(paste|puree|sauce|ketchup|juice|soup|powder|milk|flour|vinegar|oil|'
  r'syrup|starch|wine|cake|chips?|crackers?|noodles?|pudding|butter|'
  r'sausage|burger|nuggets?|schnitzel|cutlet|water|tea|bread|dip|salt|pie|'
  r'tart|curd|sorbet|muffin|protein|bun|tortilla|roll)\b',
);

/// Plant, nut and grain words: with a milk, yogurt, butter, oil, cream,
/// cheese, drink, juice, powder or flour head they name one product.
const Set<String> _plantWords = {
  'oat',
  'oats',
  'rice',
  'soy',
  'soya',
  'coconut',
  'almond',
  'almonds',
  'hazelnut',
  'cashew',
  'pea',
  'peanut',
  'peanuts',
  'sunflower',
  'walnut',
  'pistachio',
  'macadamia',
  'hemp',
  'flax',
  'sesame',
  'barley',
  'spelt',
  'quinoa',
  'nut',
  'nuts',
  'corn',
  'wheat',
  'chickpea',
  'lentil',
  'tahini',
  'שיבולת',
  'שועל',
  'אורז',
  'סויה',
  'קוקוס',
  'שקדים',
  'שקד',
  'אגוזים',
  'אגוז',
  'קשיו',
  'בוטנים',
  'בוטן',
  'אפונה',
  'חמניות',
  'פיסטוק',
  'שומשום',
  'שעורה',
  'כוסמין',
  'קינואה',
  'תירס',
  'חיטה',
  'המפ',
  'פקאן',
  'לוז',
};

const Set<String> _plantHeads = {
  'milk',
  'yogurt',
  'yoghurt',
  'butter',
  'oil',
  'cream',
  'cheese',
  'drink',
  'juice',
  'powder',
  'flour',
  'חלב',
  'יוגורט',
  'חמאת',
  'חמאה',
  'שמן',
  'שמנת',
  'גבינת',
  'גבינה',
  'משקה',
  'מיץ',
  'אבקת',
  'קמח',
};

bool _plantCompound(List<String> tokens) {
  if (tokens.length < 2) return false;
  final hebrew = hasHebrew(tokens.first);
  final head = hebrew ? tokens.first : tokens.last;
  if (_plantHeads.contains(head)) {
    final rest = hebrew ? tokens.skip(1) : tokens.take(tokens.length - 1);
    if (rest.any(_plantWords.contains)) return true;
  }
  // "milk oat": the same pair the other way round.
  return !hebrew &&
      tokens.length == 2 &&
      _plantHeads.contains(tokens.first) &&
      _plantWords.contains(tokens.last);
}

/// True when [phrase] must stay one phrase: a snack brand with its flavour
/// ("ביסלי בצל"), a flavour food with what it flavours ("lemon water"), or
/// a name from the lists above.
bool blocksFoodListSplit(String phrase) {
  final lower = phrase.toLowerCase();
  if (_blocks.any((b) => b.$1.hasMatch(lower)) ||
      _riceWine.any((b) => b.$1.hasMatch(lower)) ||
      _oneFood.hasMatch(lower)) {
    return true;
  }
  final tokens = foodTokens(phrase);
  if (tokens.any(_snackTokens.contains)) return true;
  // "oat milk banana": a plant compound anywhere in the list stays whole.
  for (var n = 2; n <= 3 && n <= tokens.length; n++) {
    for (var i = 0; i + n <= tokens.length; i++) {
      if (_plantCompound(tokens.sublist(i, i + n))) return true;
    }
  }
  // "protein bread", "חמאת שקדים", "חטיף תירס": the head word and what it
  // is made of or flavoured with.
  if (tokens.contains('protein') || tokens.contains('חלבון')) return true;
  if (tokens.length >= 2 && hasHebrew(tokens.first)) {
    if (tokens.first == 'חטיף' || _kindOf.containsKey(tokens.first)) {
      return true;
    }
  }
  // "lemon water", "garlic bread", "corn tortilla": a flavour food and one
  // more word.
  return tokens.length == 2 && tokens.any(_modifierWords.contains);
}

const Set<String> _modifierWords = {
  'lemon',
  'garlic',
  'corn',
  'pea',
  'sunflower',
  'vegetable',
  'לימון',
  'שום',
  'תירס',
  'אפונה',
};

/// Removes from [matches] the foods that [phrase] can't be: not the snack,
/// not the head word's kind, not a bare modifier, or a blocked name.
List<FoodMatch> guardCompound(String phrase, List<FoodMatch> matches) {
  if (matches.isEmpty) return matches;
  final tokens = foodTokens(phrase);
  if (tokens.length < 2) return matches;
  final lower = phrase.toLowerCase();
  final blocked = <String>{
    for (final b in [..._blocks, ..._riceWine])
      if (b.$1.hasMatch(lower)) ...b.$2,
  };
  final snack = tokens.any(_snackTokens.contains);
  final kind = _headKind(tokens);
  final hebrew = hasHebrew(tokens.first);
  final head = hebrew ? tokens.first : tokens.last;
  final out = [
    for (final m in matches)
      if (m.learned || _keep(m.candidate, blocked, snack, kind, head, tokens))
        m,
  ];
  // A flavour food was dropped ("lemon curd"): what is left must still be
  // about the head word, not about the flavour's other names ("lemon tea").
  final droppedFlavour = matches.any(
    (m) =>
        !m.learned &&
        _modifierFoods.contains(m.candidate.key) &&
        !_wordsOf(m.candidate).contains(head) &&
        [m.candidate.name, ...m.candidate.aliases].any((n) {
          final t = foodTokens(n);
          return t.length == 1 && tokens.contains(t.single);
        }),
  );
  if (!droppedFlavour) return out;
  return [
    for (final m in out)
      if (m.learned || _wordsOf(m.candidate).contains(head)) m,
  ];
}

bool _keep(
  FoodCandidate c,
  Set<String> blocked,
  bool snack,
  String? kind,
  String head,
  List<String> tokens,
) {
  if (blocked.contains(c.key)) return false;
  final words = _wordsOf(c);
  if (blocked.contains('rice') &&
      (words.contains('rice') || words.contains('אורז'))) {
    return false;
  }
  if (snack && !words.any(_snackTokens.contains)) return false;
  if (_modifierFoods.contains(c.key)) {
    if (!words.contains(head)) return false;
    if (kind != null && !words.any((w) => _kindOf[w] == kind)) return false;
    // "אבקת קקאו": only the head word fits, not what it is made of.
    if (kind != null && !words.any((w) => w != head && tokens.contains(w))) {
      return false;
    }
  }
  return true;
}
