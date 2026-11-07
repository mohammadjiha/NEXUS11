/// What a suggested exercise or food may contain — the app's copy.
///
/// The authority is functions/library_moderation.js: every submission and
/// every approval runs through it on the server, and the rules allow no other
/// way into the library. This file mirrors its category lists (so the form
/// can offer exactly those choices) and its simplest checks (so the form can
/// say what is wrong before a round trip). Blocked words live only on the
/// server; their message comes back in the error.
///
/// Keep the lists in step with that file. A value here the server lacks is
/// refused on submit, never stored.
library;
import 'package:nexus/core/localization/app_localizations.dart';


/// A category value: the library's English key and its Arabic label.
class LibOption {
  const LibOption(this.key, this.ar);
  final String key;
  final String ar;

  String label(bool isAr) => isAr ? ar : key;
}

/// Target muscle → the muscle group all_exercises.json files it under.
const kTargetMuscleGroup = <String, String>{
  'Chest': 'Chest',
  'Upper Back': 'Back',
  'Lats': 'Back',
  'Lower Back': 'Back',
  'Shoulders': 'Shoulders',
  'Quads': 'Legs',
  'Hamstrings': 'Legs',
  'Glutes': 'Legs',
  'Calves': 'Legs',
  'Traps': 'Traps',
  'Triceps': 'Triceps',
  'Biceps': 'Biceps',
  'Abs': 'Abs',
  'Obliques': 'Abs',
  'Forearms': 'Forearms',
};

const kTargetMuscles = <LibOption>[
  LibOption('Chest', 'صدر'),
  LibOption('Upper Back', 'أعلى الظهر'),
  LibOption('Lats', 'المجنص (الظهر العريض)'),
  LibOption('Lower Back', 'أسفل الظهر'),
  LibOption('Shoulders', 'أكتاف'),
  LibOption('Quads', 'أمامية الفخذ'),
  LibOption('Hamstrings', 'خلفية الفخذ'),
  LibOption('Glutes', 'المؤخرة (الأرداف)'),
  LibOption('Calves', 'السمانة'),
  LibOption('Traps', 'ترابيس'),
  LibOption('Triceps', 'ترايسبس'),
  LibOption('Biceps', 'بايسبس'),
  LibOption('Abs', 'بطن'),
  LibOption('Obliques', 'الخواصر'),
  LibOption('Forearms', 'الساعد'),
];

const kSecondaryMuscles = <LibOption>[
  ...kTargetMuscles,
  LibOption('Middle Back', 'منتصف الظهر'),
  LibOption('Adductors', 'العضلة الضامّة'),
  LibOption('Abductors', 'العضلة المبعّدة'),
  LibOption('Hip Flexors', 'عضلات ثني الورك'),
];

const kExerciseTypes = <LibOption>[
  LibOption('Strength', 'قوة'),
  LibOption('Warmup', 'إحماء'),
  LibOption('Conditioning', 'لياقة'),
  LibOption('Olympic Weightlifting', 'رفع أثقال أولمبي'),
  LibOption('Plyometrics', 'بليومترك (قفز)'),
  LibOption('SMR', 'تحرير عضلي ذاتي'),
  LibOption('Powerlifting', 'باورلفتنغ'),
  LibOption('Activation', 'تنشيط'),
  LibOption('Stretching', 'إطالة'),
  LibOption('Strongman', 'سترونغمان'),
];

const kEquipment = <LibOption>[
  LibOption('Dumbbell', 'دمبل'),
  LibOption('Barbell', 'بار'),
  LibOption('Bodyweight', 'وزن الجسم'),
  LibOption('Cable', 'كيبل'),
  LibOption('Machine', 'جهاز'),
  LibOption('Kettle Bells', 'كيتل بل'),
  LibOption('Bands', 'حبال مطاطية'),
  LibOption('EZ Bar', 'بار EZ'),
  LibOption('Bench', 'بنش'),
  LibOption('Exercise Ball', 'كرة تمارين'),
  LibOption('Medicine Ball', 'كرة طبية'),
  LibOption('Rope', 'حبل'),
  LibOption('Jump Rope', 'حبل قفز'),
  LibOption('Box', 'صندوق'),
  LibOption('Landmine', 'لاندماين'),
  LibOption('Trap Bar', 'تراب بار'),
  LibOption('Sled', 'زلاجة'),
  LibOption('Foam Roll', 'فوم رولر'),
  LibOption('Rings', 'حلقات'),
  LibOption('Chains', 'سلاسل'),
  LibOption('Hip Thruster', 'جهاز هيب ثرست'),
  LibOption('Lacrosse Ball', 'كرة لاكروس'),
  LibOption('Tiger Tail', 'تايغر تيل'),
  LibOption('Valslide', 'فالسلايد'),
  LibOption('Fat Bar', 'بار سميك'),
  LibOption('Safety Bar', 'سيفتي بار'),
  LibOption('Tire', 'إطار'),
  LibOption('Other', 'أخرى'),
];

const kMechanics = <LibOption>[
  LibOption('Compound', 'مركّب'),
  LibOption('Isolation', 'عزل'),
];

const kForceTypes = <LibOption>[
  LibOption('Push', 'دفع'),
  LibOption('Push (Bilateral)', 'دفع (بالطرفين)'),
  LibOption('Push (Unilateral)', 'دفع (طرف واحد)'),
  LibOption('Pull', 'سحب'),
  LibOption('Pull (Bilateral)', 'سحب (بالطرفين)'),
  LibOption('Pull (Unilateral)', 'سحب (طرف واحد)'),
  LibOption('Hinge (Bilateral)', 'ثني الورك (بالطرفين)'),
  LibOption('Hinge (Unilateral)', 'ثني الورك (طرف واحد)'),
  LibOption('Isometric', 'ثبات (أيزومتري)'),
  LibOption('Static', 'ثابت'),
  LibOption('Compression', 'ضغط'),
  LibOption('Dynamic Stretching', 'إطالة حركية'),
  LibOption('Static Stretching', 'إطالة ثابتة'),
  LibOption('N/A', 'لا ينطبق'),
];

const kLevels = <LibOption>[
  LibOption('Beginner', 'مبتدئ'),
  LibOption('Intermediate', 'متوسط'),
  LibOption('Advanced', 'متقدم'),
];

const kFoodEmojis = <String>[
  '🍽️', '🍗', '🥩', '🐟', '🥚', '🥛', '🧀', '🍚', '🍞', '🥔', '🍝', '🥗',
  '🥦', '🍎', '🍌', '🥜', '🫘', '🥤', '☕', '🍫', '🍰', '🥣', '🌯', '🍔',
];

class LibLimits {
  static const name = 80;
  static const step = 300;
  static const steps = 12;
  static const warnings = 600;
  static const servingLabel = 30;
  static const reason = 300;
}

// ── Checks the form runs before sending ──────────────────────────────────────

final _ytId = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// The 11-character id of a YouTube link, or null — the same forms the
/// server accepts (watch?v=, youtu.be/, shorts/, embed/, live/).
String? youtubeIdOf(String input) {
  final u = Uri.tryParse(input.trim());
  if (u == null || !(u.scheme == 'https' || u.scheme == 'http')) return null;
  if (u.userInfo.isNotEmpty || u.hasPort) return null;
  final host = u.host.toLowerCase();
  String? id;
  if (host == 'youtu.be') {
    id = u.pathSegments.isEmpty ? null : u.pathSegments.first;
  } else if (const {
    'youtube.com', 'www.youtube.com', 'm.youtube.com', 'music.youtube.com',
    'youtube-nocookie.com', 'www.youtube-nocookie.com',
  }.contains(host)) {
    final p = u.pathSegments;
    if (p.isNotEmpty && p.first == 'watch') {
      id = u.queryParameters['v'];
    } else if (p.length > 1 &&
        const {'shorts', 'embed', 'live', 'v'}.contains(p.first)) {
      id = p[1];
    }
  }
  return id != null && _ytId.hasMatch(id) ? id : null;
}

final _markup = RegExp(r'[<>{}`\\]|&#|javascript:', caseSensitive: false);
final _urlLike = RegExp(
  r'(https?://|www\.|t\.me/|wa\.me/|bit\.ly|\b[a-z0-9-]+\.(com|net|org|io|app|xyz|info)\b)',
  caseSensitive: false,
);
final _phoneLike = RegExp(
  r'\d{8,}|(?:\+|\b00)\d[\d\s\-.]{7,}\d|\b0\d{2}[\s\-.]?\d{3}[\s\-.]?\d{4}\b',
);
final _repeated = RegExp(r'(.)\1{5,}');

/// Arabic-Indic digits as ASCII, so ٠٧٩… is seen as a phone number too.
String foldDigits(String s) => s.replaceAllMapped(
      RegExp('[٠-٩۰-۹]'),
      (m) {
        final c = m.group(0)!.codeUnitAt(0);
        return '${c >= 0x06F0 ? c - 0x06F0 : c - 0x0660}';
      },
    );

/// Why [text] would be refused, in Arabic, or null. The server says the same
/// and more (blocked words); this only spares the round trip.
String? textProblem(String text, String field) {
  if (text.isEmpty) return null;
  if (_markup.hasMatch(text)) return L.t('$field: characters not allowed (< > { } ` \\)', '$field: رموز غير مسموحة (< > { } ` \\)');
  if (_urlLike.hasMatch(text)) return L.t("$field: links aren't allowed here", '$field: الروابط غير مسموحة هنا');
  if (_phoneLike.hasMatch(foldDigits(text))) {
    return L.t("$field: phone numbers aren't allowed", '$field: أرقام الهواتف غير مسموحة');
  }
  if (_repeated.hasMatch(text)) return L.t('$field: meaningless repeated letters', '$field: تكرار حروف بدون معنى');
  return null;
}

String? nameProblem(String name, String field, {bool latinOnly = false}) {
  if (name.isEmpty) return null;
  if (name.length < 2) return L.t('$field: too short', '$field: قصير جداً');
  if (name.length > LibLimits.name) {
    return L.t('$field: longer than ${LibLimits.name} characters', '$field: أطول من ${LibLimits.name} حرف');
  }
  if (latinOnly && RegExp(r'[^\x20-\x7E’]').hasMatch(name)) {
    return L.t('$field: English letters only', '$field: بالأحرف الإنجليزية فقط');
  }
  return textProblem(name, field);
}

/// Calories the macros imply, and whether [calories] is close enough to it —
/// the same band the server allows (25 %, at least 30 kcal).
({double expected, bool ok}) caloriesCheck({
  required double calories,
  required double protein,
  required double carbs,
  required double fat,
}) {
  final expected = protein * 4 + carbs * 4 + fat * 9;
  final tolerance = expected * 0.25 > 30 ? expected * 0.25 : 30.0;
  return (expected: expected, ok: (calories - expected).abs() <= tolerance);
}

/// Letters only, Arabic folded — the same key the server compares names on,
/// so the form can warn about a name the library already has.
String libNameKey(String name) => foldDigits(name)
    .toLowerCase()
    .replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي')
    .replaceAll(RegExp('[^a-z0-9ء-ي]+'), '');
