/// Exercise search that finds an exercise by the name a coach actually uses.
///
/// The library names come from an English source ("Close-Grip Lat Pulldown
/// Video Exercise Guide"). Coaches type what they say on the gym floor —
/// "سحب ضيق", "pulldown close grip", "DB bench", "رفرفة". A plain substring
/// test found almost none of those. This one:
///  • matches each word on its own, in any order;
///  • folds Arabic spelling (أ/إ/آ→ا, ة→ه, ى→ي, no tashkeel);
///  • treats "pull-down", "pull down" and "pulldown" as the same;
///  • understands gym shorthand (DB, BB, EZ, KB, RDL, OHP…);
///  • maps common Arabic gym words to the library's English words;
///  • forgives one wrong letter in longer words;
///  • scores the result, so the closest names come first.
///
/// Pure Dart, no I/O. Used by ExerciseModel.matchesSearch / searchScore.
library;

final _tashkeel = RegExp('[\u0610-\u061A\u064B-\u065F\u0670\u0640]');
final _separators = RegExp(r'''[\-_/\\(),.:;'"!?|+&]''');
final _spaces = RegExp(r'\s+');

/// Lower-case, Arabic-folded, punctuation-free, single-spaced.
String normalizeForSearch(String s) {
  var t = s.toLowerCase();
  t = t.replaceAll(' video exercise guide', '');
  t = t.replaceAll(_tashkeel, '');
  t = t
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي');
  t = t.replaceAll(_separators, ' ');
  return t.replaceAll(_spaces, ' ').trim();
}

/// Words that carry no meaning in a search box.
const _stop = {
  'the', 'a', 'an', 'with', 'on', 'of', 'and', 'for', 'to', 'exercise',
  'علي', 'على', 'مع', 'من', 'في', 'و', 'تمرين', 'تمارين', 'ب',
};

/// Multi-word phrases, replaced before the query is split into words.
/// Keys are already normalized (see [normalizeForSearch]).
const _phrases = <String, String>{
  'رفعه ميته': 'deadlift',
  'رفعه ميتة': 'deadlift',
  'ديد لفت': 'deadlift',
  'روماني ديدلفت': 'romanian deadlift',
  'مد رجل': 'leg extension',
  'مد الرجل': 'leg extension',
  'ثني رجل': 'leg curl',
  'ثني الرجل': 'leg curl',
  'دفع رجل': 'leg press',
  'دفع الرجل': 'leg press',
  'ليغ بريس': 'leg press',
  'ليج بريس': 'leg press',
  'ليغ اكستنشن': 'leg extension',
  'ليغ كيرل': 'leg curl',
  'رفع جانبي': 'lateral raise',
  'رفرفه جانبي': 'lateral raise',
  'رفع امامي': 'front raise',
  'ضغط ارضي': 'push up',
  'بوش اب': 'push up',
  'بول اب': 'pull up',
  'شين اب': 'chin up',
  'كروس اوفر': 'crossover',
  'هيب ثرست': 'hip thrust',
  'تي بار': 't bar',
  'فيس بول': 'face pull',
  'سحب ظهر': 'pulldown',
  'سحب عالي': 'pulldown',
  'سحب امامي': 'pulldown',
  'سحب ارضي': 'seated row',
  'ضغط كتف': 'shoulder press',
  'ضغط اكتاف': 'shoulder press',
  'ضغط صدر': 'chest press',
  'بنش بريس': 'bench press',
  'سكل كراشر': 'skull crusher',
  'اوفر هيد': 'overhead',
};

/// One word → what it may mean in the library. Keys normalized.
/// Every alternative is tried; one match is enough.
const _words = <String, List<String>>{
  // English shorthand
  'db': ['dumbbell'],
  'dbs': ['dumbbell'],
  'bb': ['barbell'],
  'ez': ['ez bar'],
  'kb': ['kettle'],
  'kettlebell': ['kettle'],
  'rdl': ['romanian deadlift'],
  'sldl': ['stiff leg deadlift'],
  'ohp': ['overhead press'],
  'tbar': ['t bar'],
  'lat': ['lat', 'pulldown'],
  'lats': ['lat', 'pulldown'],
  'pushup': ['push up'],
  'pullup': ['pull up'],
  'chinup': ['chin up'],
  'situp': ['sit up'],
  'abs': ['ab', 'crunch'],
  'bicep': ['bicep', 'curl'],
  'tricep': ['tricep', 'pushdown', 'extension'],
  'quad': ['quads', 'leg'],
  'glute': ['glutes', 'hip'],
  'hammy': ['hamstring'],
  // Arabic gym words
  'بنش': ['bench'],
  'ضغط': ['press'],
  'دفع': ['press', 'push'],
  'سحب': ['pull', 'pulldown', 'row'],
  'سحبه': ['pull', 'pulldown', 'row'],
  'تجديف': ['row'],
  'روينغ': ['row'],
  'سكوات': ['squat'],
  'سكوت': ['squat'],
  'قرفصاء': ['squat'],
  'ديدلفت': ['deadlift'],
  'ديدليفت': ['deadlift'],
  'دمبل': ['dumbbell'],
  'دامبل': ['dumbbell'],
  'دمبلز': ['dumbbell'],
  'بار': ['barbell', 'bar'],
  'باربل': ['barbell'],
  'كيبل': ['cable'],
  'كابل': ['cable'],
  'سلك': ['cable'],
  'حبل': ['rope', 'cable'],
  'جهاز': ['machine'],
  'مشين': ['machine'],
  'سميث': ['smith'],
  'هاك': ['hack'],
  'صدر': ['chest', 'bench', 'fly'],
  'ظهر': ['back', 'lat', 'row'],
  'كتف': ['shoulder', 'delt'],
  'اكتاف': ['shoulder', 'delt'],
  'باي': ['bicep', 'curl'],
  'بايسبس': ['bicep', 'curl'],
  'تراي': ['tricep', 'pushdown', 'kickback', 'skull'],
  'ترايسبس': ['tricep', 'pushdown', 'kickback', 'skull'],
  'رجل': ['leg'],
  'ارجل': ['leg'],
  'فخذ': ['quad', 'leg'],
  'بطن': ['ab', 'crunch', 'core'],
  'سمانه': ['calf'],
  'بطه': ['calf'],
  'مؤخره': ['glute', 'hip'],
  'موخره': ['glute', 'hip'],
  'ارداف': ['glute', 'hip'],
  'ترابيس': ['shrug', 'trap'],
  'شراغ': ['shrug'],
  'تفتيح': ['fly', 'flye'],
  'فلاي': ['fly', 'flye'],
  'تفريد': ['fly', 'flye'],
  'رفرفه': ['raise', 'fly'],
  'رفع': ['raise'],
  'كيرل': ['curl'],
  'ثني': ['curl'],
  'تمديد': ['extension'],
  'مد': ['extension'],
  'مايل': ['incline'],
  'مائل': ['incline'],
  'انكلاين': ['incline'],
  'ديكلاين': ['decline'],
  'مقلوب': ['decline', 'reverse'],
  'عكسي': ['reverse'],
  'ضيق': ['close grip', 'narrow'],
  'ضيقه': ['close grip', 'narrow'],
  'واسع': ['wide'],
  'واسعه': ['wide'],
  'امامي': ['front'],
  'خلفي': ['rear', 'reverse', 'behind'],
  'جالس': ['seated'],
  'قاعد': ['seated'],
  'واقف': ['standing'],
  'مستلقي': ['lying'],
  'نايم': ['lying'],
  'هامر': ['hammer'],
  'مطرقه': ['hammer'],
  'لانج': ['lunge'],
  'طعن': ['lunge'],
  'عقله': ['pull up', 'chin up'],
  'متوازي': ['dip'],
  'ديبس': ['dip'],
  'بلانك': ['plank'],
  'كرنش': ['crunch'],
  'بولوفر': ['pullover'],
  'كروس': ['crossover', 'cross'],
  'فوق': ['overhead'],
  'راس': ['overhead'],
  'فرنسي': ['skull crusher', 'french'],
  'بريتشر': ['preacher'],
  'واحده': ['one arm', 'single'],
  'يد': ['arm'],
};

/// "بالدمبل" → "دمبل", "الصدر" → "صدر": Arabic attaches the article and
/// short prepositions to the word itself.
String _stripArticle(String w) {
  for (final p in const ['بال', 'وال', 'فال', 'كال', 'لل', 'ال']) {
    if (w.startsWith(p) && w.length - p.length >= 2) {
      return w.substring(p.length);
    }
  }
  return w;
}

/// Levenshtein distance, stopping early once it exceeds [max].
int _distance(String a, String b, int max) {
  if ((a.length - b.length).abs() > max) return max + 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i;
    var rowMin = cur[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost]
          .reduce((x, y) => x < y ? x : y);
      if (cur[j] < rowMin) rowMin = cur[j];
    }
    if (rowMin > max) return max + 1;
    prev = cur;
  }
  return prev[b.length];
}

/// What one exercise offers to search against, prepared once.
class SearchIndex {
  SearchIndex({required String name, required List<String> others}) {
    final n = normalizeForSearch(name);
    nameWords = n.split(' ').where((w) => w.isNotEmpty).toList();
    nameCompact = n.replaceAll(' ', '');
    final o = normalizeForSearch(others.join(' '));
    otherWords = o.split(' ').where((w) => w.isNotEmpty).toList();
    otherCompact = o.replaceAll(' ', '');
    nameNormalized = n;
  }

  late final List<String> nameWords;
  late final String nameCompact;
  late final List<String> otherWords;
  late final String otherCompact;
  late final String nameNormalized;
}

/// A query, parsed once and scored against many exercises.
class ExerciseQuery {
  ExerciseQuery(String raw) {
    var q = normalizeForSearch(raw);
    normalized = q;
    // Phrases first, longest first, so "مد رجل" is not read as two words.
    final keys = _phrases.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final phraseGroups = <List<String>>[];
    for (final k in keys) {
      if (q.contains(k)) {
        phraseGroups.add([_phrases[k]!]);
        q = q.replaceAll(k, ' ');
      }
    }
    final wordGroups = q
        .split(' ')
        .where((w) => w.isNotEmpty && !_stop.contains(w))
        .map((w) {
          final bare = _stripArticle(w);
          return <String>{
            w,
            ...?_words[w],
            if (bare != w) bare,
            if (bare != w) ...?_words[bare],
          }.toList();
        })
        .toList();
    groups = [...phraseGroups, ...wordGroups];
  }

  late final String normalized;

  /// Each group must match; any alternative inside a group is enough.
  late final List<List<String>> groups;

  bool get isEmpty => groups.isEmpty;

  /// 0 = no match; higher = closer.
  int score(SearchIndex ix) {
    if (groups.isEmpty) return 1;
    var total = 0;
    for (final g in groups) {
      var best = 0;
      for (final alt in g) {
        final s = _altScore(alt, ix);
        if (s > best) best = s;
      }
      if (best == 0) return 0;
      total += best;
    }
    // The whole query appearing as-is in the name is the strongest signal.
    if (normalized.length >= 3 && ix.nameNormalized.contains(normalized)) {
      total += 6;
    }
    // Shorter names first when everything else ties: "Lat Pulldown" before
    // "Kneeling Single Arm Lat Pulldown".
    total += (12 - ix.nameWords.length).clamp(0, 12) ~/ 3;
    return total;
  }

  /// A (possibly multi-word) alternative against the index.
  static int _altScore(String alt, SearchIndex ix) {
    final words = alt.split(' ');
    var sum = 0;
    for (final w in words) {
      final s = _wordScore(w, ix);
      if (s == 0) {
        // "pulldown" vs "pull down", "t bar" vs "tbar".
        final compact = alt.replaceAll(' ', '');
        if (compact.length >= 4 && ix.nameCompact.contains(compact)) return 4;
        if (compact.length >= 4 && ix.otherCompact.contains(compact)) return 2;
        return 0;
      }
      sum += s;
    }
    return (sum / words.length).round().clamp(1, 10);
  }

  /// A word in the name counts far more than the same word in the muscle,
  /// equipment or secondary-muscle fields — otherwise "tricep" would rank
  /// every chest press (secondary: triceps) next to the pushdowns.
  static int _wordScore(String w, SearchIndex ix) {
    final inName = _match(w, ix.nameWords, ix.nameCompact);
    if (inName > 0) return inName + 2;
    final other = _match(w, ix.otherWords, ix.otherCompact);
    return other == 0 ? 0 : (other + 1) ~/ 2;
  }

  /// 4 exact · 3 prefix · 2 inside · 1 one letter off.
  static int _match(String w, List<String> words, String compact) {
    var best = 0;
    for (final x in words) {
      if (x == w) return 4;
      if (x.startsWith(w) && w.length >= 2) {
        best = best < 3 ? 3 : best;
      } else if (w.length >= 4 && x.contains(w)) {
        best = best < 2 ? 2 : best;
      } else if (best < 1 && w.length >= 4) {
        final max = w.length >= 7 ? 2 : 1;
        if (_distance(w, x, max) <= max) best = 1;
      }
    }
    if (best == 0 && w.length >= 4 && compact.contains(w)) best = 2;
    return best;
  }
}
