/// Common athlete injuries, and what the automatic plan does about each.
///
/// The health check asks "a current injury?" and, on a "yes", WHICH one.
/// For a known injury the automatic plan does not stop: it trains around it
/// (see TrainingProfile and WorkoutPlanEngine):
///
///   1. [patterns] / [tokens] — the movements that load the injury leave the
///      plan (movement-pattern keys from WorkoutPlanEngine.movementPatternOf,
///      and words in the exercise name; "a+b" needs both words). Wider than
///      the pain button's lists, which rest a sore area for two weeks; these
///      stay out until it has healed.
///   2. The muscle keeps its slot — the engine picks the next safe exercise —
///      and for the [cautionMuscles] it ranks machines and cables first, the
///      steadier option.
///   3. The [cautionMuscles] train lighter: one set fewer, one more rep in
///      reserve, and no weight increase while the injury lasts.
///   4. [rehabNames] — a gentle rehab / mobility exercise from the library
///      opens every session that trains a caution muscle (the first one the
///      player can do where they train).
///   5. The weekly check-in asks how it is going (better / same / worse).
///   6. Once the player says it has healed, the movements come back at 70 %
///      of the last weight for two weeks.
///
/// This is general training guidance, not treatment: the [tipAr] says so
/// where it matters, and «إصابة ثانية» (or any medical "yes") still goes to
/// the coach first.
class InjuryType {
  const InjuryType({
    required this.id,
    required this.area,
    required this.ar,
    required this.en,
    this.patterns = const {},
    this.tokens = const [],
    this.cautionMuscles = const {},
    this.rehabNames = const [],
    required this.tipAr,
    required this.tipEn,
  });

  final String id;

  /// The body area ([kInjuryAreas]), for grouping the choices.
  final String area;
  final String ar;
  final String en;

  final Set<String> patterns;
  final List<String> tokens;
  final Set<String> cautionMuscles;

  /// Library names, lower case, without the " Video Exercise Guide" suffix.
  final List<String> rehabNames;
  final String tipAr;
  final String tipEn;
}

/// The body areas the injuries are grouped under, in the order shown.
const List<({String id, String ar, String en})> kInjuryAreas = [
  (id: 'shoulder', ar: 'الكتف', en: 'Shoulder'),
  (id: 'chest_neck', ar: 'الصدر والرقبة', en: 'Chest & neck'),
  (id: 'arm', ar: 'الكوع والرسغ', en: 'Elbow & wrist'),
  (id: 'back', ar: 'الظهر', en: 'Back'),
  (id: 'hip_thigh', ar: 'الورك والفخذ', en: 'Hip & thigh'),
  (id: 'knee_ankle', ar: 'الركبة والكاحل', en: 'Knee & ankle'),
];

// Barbell squats of every kind — a bar on the back or the front — and not
// the leg press, hack machine or a goblet squat.
const _barbellSquats = [
  'barbell+squat', 'back squat', 'front squat', 'safety bar', 'zercher',
  'overhead squat', 'anderson squat',
];

// Gentle shoulder work: rotator cuff and shoulder-blade control.
const _shoulderRehab = [
  'cable external rotation',
  'half kneeling banded external rotation',
  'cable face pull',
  'band pull apart',
  'scapular wall slide',
];

const List<InjuryType> kInjuryTypes = [
  // ── Shoulder ─────────────────────────────────────────────────────────────
  InjuryType(
    id: 'shoulder_tendon',
    area: 'shoulder',
    ar: 'التهاب أو ألم أوتار الكتف',
    en: 'Shoulder tendon pain / impingement',
    patterns: {'overhead_press', 'upright_row', 'dip', 'front_raise', 'pullover'},
    tokens: [
      'behind the neck', 'behind neck', 'handstand', 'snatch', 'jerk',
      'push press', 'clean and press',
    ],
    cautionMuscles: {'Shoulders', 'Chest'},
    rehabNames: _shoulderRehab,
    tipAr: 'ما ترفع إيدك فوق راسك بأوزان، وخلّي كل حركة بمدى ما فيه ألم.',
    tipEn: 'No loaded overhead work; keep every lift in a pain-free range.',
  ),
  InjuryType(
    id: 'shoulder_instability',
    area: 'shoulder',
    ar: 'خلع أو رخاوة بالكتف',
    en: 'Shoulder dislocation / instability',
    patterns: {'overhead_press', 'upright_row', 'dip', 'pullover', 'fly'},
    tokens: [
      'behind the neck', 'behind neck', 'snatch', 'jerk', 'handstand',
      'wide grip', 'muscle up', 'clean and press',
    ],
    cautionMuscles: {'Shoulders', 'Chest', 'Back'},
    rehabNames: _shoulderRehab,
    tipAr: 'ابعد عن الوضعيات اللي بتفتح الكتف لورا: تفتيح عميق، ديبس، وفوق الراس.',
    tipEn: 'Avoid positions that open the shoulder back: deep flyes, dips, overhead.',
  ),
  // ── Chest / neck ─────────────────────────────────────────────────────────
  InjuryType(
    id: 'chest_strain',
    area: 'chest_neck',
    ar: 'شد بعضلة الصدر',
    en: 'Chest (pec) strain',
    // A decline press, not every exercise with "decline" in its name (the
    // decline_press pattern also takes decline sit ups).
    patterns: {'fly', 'dip', 'pullover'},
    tokens: [
      'decline+press', 'decline+push up', 'wide grip+bench', 'wide grip+push',
      'wide grip+press',
    ],
    cautionMuscles: {'Chest'},
    rehabNames: ['band pull apart', 'cable face pull', 'scapular wall slide'],
    tipAr: 'أوزان خفيفة على الصدر وبدون تمدد عميق لحد ما يروح الألم.',
    tipEn: 'Light chest work and no deep stretch until the pain is gone.',
  ),
  InjuryType(
    id: 'neck_strain',
    area: 'chest_neck',
    ar: 'شد بالرقبة',
    en: 'Neck strain',
    patterns: {'shrug', 'upright_row', 'overhead_press'},
    tokens: ['neck'],
    cautionMuscles: {'Traps', 'Shoulders'},
    rehabNames: ['band pull apart', 'cable face pull', 'scapular wall slide'],
    tipAr: 'خلّي راسك بوضع محايد بكل التمارين، وبلا أوزان على الكتفين.',
    tipEn: 'Keep the head neutral in every lift, no load across the shoulders.',
  ),
  // ── Elbow / wrist ────────────────────────────────────────────────────────
  InjuryType(
    id: 'elbow_tendon',
    area: 'arm',
    ar: 'التهاب وتر الكوع (كوع التنس أو الغولف)',
    en: 'Elbow tendon pain (tennis / golfer\'s elbow)',
    patterns: {'tri_skull', 'tri_overhead', 'dip', 'curl_reverse', 'wrist'},
    tokens: ['close grip', 'close-grip', 'preacher', 'chin up'],
    cautionMuscles: {'Biceps', 'Triceps', 'Forearms'},
    tipAr: 'قبضة مريحة مش مشدودة، وخفّف أوزان الذراعين.',
    tipEn: 'Easy grip, lighter arm work.',
  ),
  InjuryType(
    id: 'wrist',
    area: 'arm',
    ar: 'التواء أو ألم بالرسغ',
    en: 'Wrist sprain / pain',
    patterns: {'wrist', 'curl_reverse'},
    tokens: [
      'front squat', 'push up', 'push-up', 'clean', 'snatch', 'handstand',
    ],
    cautionMuscles: {'Forearms', 'Biceps', 'Triceps'},
    tipAr: 'خلّي الرسغ مستقيم، وفضّل الأجهزة والدمبل بقبضة محايدة.',
    tipEn: 'Keep the wrist straight; prefer machines and neutral-grip dumbbells.',
  ),
  // ── Back ─────────────────────────────────────────────────────────────────
  InjuryType(
    id: 'disc',
    area: 'back',
    ar: 'ديسك (انزلاق غضروفي)',
    en: 'Herniated disc',
    patterns: {'hinge', 'ab_flexion', 'ab_rotation'},
    tokens: [
      ..._barbellSquats,
      'barbell+lunge', 'barbell+step up', 'bent over', 'good morning',
      'deadlift', 'sit up', 'crunch', 'jump', 'push press',
      'barbell+overhead', 'barbell+shoulder press', 'military press',
    ],
    cautionMuscles: {'Back', 'Legs', 'Abs'},
    rehabNames: ['contralateral bird dog', 'dead bug', 'side plank', 'plank'],
    tipAr: 'ظهرك مستقيم دايماً، بلا انحناء ولا لفّ، وبلا أوزان على الكتفين. إذا نزل الألم على رجلك أو حسّيت بتنميل، راجع دكتور.',
    tipEn: 'Neutral spine always — no bending, no twisting, no load on the shoulders. Pain or numbness down the leg: see a doctor.',
  ),
  InjuryType(
    id: 'lower_back_strain',
    area: 'back',
    ar: 'شد بأسفل الظهر',
    en: 'Lower back strain',
    patterns: {'hinge'},
    tokens: [..._barbellSquats, 'bent over', 'good morning', 'deadlift'],
    cautionMuscles: {'Back', 'Legs'},
    rehabNames: [
      'contralateral bird dog', 'bodyweight glute bridge', 'dead bug', 'plank',
    ],
    tipAr: 'فضّل التمارين المسنودة (أجهزة، صدر على بنش)، وشدّ بطنك بكل حركة.',
    tipEn: 'Prefer supported lifts (machines, chest-supported) and brace every rep.',
  ),
  // ── Hip / thigh ──────────────────────────────────────────────────────────
  InjuryType(
    id: 'hip_groin',
    area: 'hip_thigh',
    ar: 'شد بالورك أو الفخذ الداخلي',
    en: 'Hip / groin strain',
    patterns: {'lunge'},
    tokens: ['sumo', 'adductor', 'adduction', 'wide stance', 'jump'],
    cautionMuscles: {'Legs'},
    rehabNames: ['bodyweight glute bridge', 'side plank', 'dead bug'],
    tipAr: 'وقفة عادية مش عريضة، وبلا حركات جانبية أو قفز.',
    tipEn: 'Normal stance, not wide; no side-to-side moves or jumps.',
  ),
  InjuryType(
    id: 'hamstring',
    area: 'hip_thigh',
    ar: 'شد بالعضلة الخلفية للفخذ',
    en: 'Hamstring strain',
    patterns: {'hinge'},
    tokens: [
      'stiff leg', 'good morning', 'nordic', 'sprint', 'jump',
      'kettlebell swing',
    ],
    cautionMuscles: {'Legs'},
    rehabNames: ['bodyweight glute bridge', 'dead bug'],
    tipAr: 'بلا تمدد قوي للخلفية وبلا ركض سريع، لحد ما تقدر تمشي وتنحني بدون ألم.',
    tipEn: 'No hard hamstring stretch or sprinting until walking and bending are pain-free.',
  ),
  // ── Knee / ankle ─────────────────────────────────────────────────────────
  InjuryType(
    id: 'knee_pain',
    area: 'knee_ankle',
    ar: 'ألم الركبة أو وتر الرضفة',
    en: 'Knee pain / patellar tendon',
    patterns: {'lunge', 'leg_extension', 'squat'},
    tokens: ['jump', 'sissy', 'pistol', 'step up', 'skater'],
    cautionMuscles: {'Legs'},
    rehabNames: ['bodyweight glute bridge', 'banded glute bridge'],
    tipAr: 'ركّز على الأرداف والخلفية، وبلا قفز أو ثني عميق للركبة.',
    tipEn: 'Work the glutes and hamstrings; no jumping or deep knee bends.',
  ),
  InjuryType(
    id: 'knee_ligament',
    area: 'knee_ankle',
    ar: 'رباط صليبي أو غضروف الركبة',
    en: 'Knee ligament (ACL) / meniscus',
    patterns: {'lunge', 'leg_extension', 'squat'},
    tokens: [
      'jump', 'sissy', 'pistol', 'step up', 'skater', 'single leg hop',
      'hurdle hop', 'sprint',
    ],
    cautionMuscles: {'Legs'},
    rehabNames: ['bodyweight glute bridge', 'dead bug'],
    tipAr: 'بلا لفّ على الركبة ولا قفز. بعد عملية أو قطع جديد، خطة أخصائي العلاج الطبيعي هي الأساس.',
    tipEn: 'No twisting or jumping. After surgery or a fresh tear, your physio\'s plan comes first.',
  ),
  InjuryType(
    id: 'ankle',
    area: 'knee_ankle',
    ar: 'التواء الكاحل',
    en: 'Ankle sprain',
    patterns: {'lunge'},
    tokens: [
      'jump', 'single leg hop', 'hurdle hop', 'skipping', 'sprint',
      'standing calf',
    ],
    cautionMuscles: {'Legs'},
    rehabNames: ['seated calf raise'],
    tipAr: 'تمارين الأرجل وإنت قاعد أو على أجهزة، وبلا قفز.',
    tipEn: 'Seated and machine leg work; no jumping.',
  ),
];

/// An injury the list doesn't cover: the app can't train around it, so the
/// coach looks first. (Same id as the first version's «مكان ثاني».)
const kInjuryOther = 'other';

/// The pain areas the first version of this question offered — answers
/// saved then still mean something.
const Map<String, String> _legacyAreas = {
  'shoulder': 'shoulder_tendon',
  'elbow': 'elbow_tendon',
  'wrist': 'wrist',
  'lower_back': 'lower_back_strain',
  'hip': 'hip_groin',
  'knee': 'knee_pain',
};

InjuryType? injuryById(String id) {
  final key = _legacyAreas[id] ?? id;
  for (final t in kInjuryTypes) {
    if (t.id == key) return t;
  }
  return null;
}

/// The injury's name to show, or «إصابة ثانية».
String injuryLabel(String id, {required bool ar}) {
  if (id == kInjuryOther) return ar ? 'إصابة ثانية' : 'Another injury';
  final t = injuryById(id);
  if (t == null) return id;
  return ar ? t.ar : t.en;
}

/// What a set of injuries asks of the plan.
class InjuryPlan {
  const InjuryPlan({
    this.patterns = const {},
    this.tokens = const {},
    this.cautionMuscles = const {},
    this.rehabNames = const [],
  });

  final Set<String> patterns;
  final Set<String> tokens;
  final Set<String> cautionMuscles;
  final List<String> rehabNames;

  bool get isEmpty => patterns.isEmpty && tokens.isEmpty;

  static const none = InjuryPlan();

  factory InjuryPlan.of(Iterable<String> ids) {
    final patterns = <String>{};
    final tokens = <String>{};
    final caution = <String>{};
    final rehab = <String>[];
    for (final id in ids) {
      final t = injuryById(id);
      if (t == null) continue;
      patterns.addAll(t.patterns);
      tokens.addAll(t.tokens);
      caution.addAll(t.cautionMuscles);
      for (final r in t.rehabNames) {
        if (!rehab.contains(r)) rehab.add(r);
      }
    }
    return InjuryPlan(
      patterns: patterns,
      tokens: tokens,
      cautionMuscles: caution,
      rehabNames: rehab,
    );
  }
}

/// The movement patterns an injury keeps out, in words (for the coach and
/// the player): pattern key → (English, Arabic).
const Map<String, (String, String)> kPatternLabels = {
  'overhead_press': ('overhead presses', 'الضغط فوق الراس'),
  'upright_row': ('upright rows', 'السحب العمودي للذقن'),
  'dip': ('dips', 'الديبس'),
  'front_raise': ('front raises', 'الرفرفة الأمامية'),
  'pullover': ('pullovers', 'البول أوفر'),
  'fly': ('flyes', 'التفتيح'),
  'decline_press': ('decline presses', 'الضغط السفلي'),
  'shrug': ('shrugs', 'الشراغ'),
  'tri_skull': ('skull crushers', 'السكل كراشر'),
  'tri_overhead': ('overhead triceps', 'الترايسبس فوق الراس'),
  'curl_reverse': ('reverse curls', 'البايسبس بقبضة عكسية'),
  'wrist': ('wrist curls', 'تمارين الرسغ'),
  'hinge': ('deadlifts and hinges', 'الديدلفت وحركات الانحناء'),
  'ab_flexion': ('crunches and sit ups', 'الكرنش والسِت أب'),
  'ab_rotation': ('twists', 'لفّ البطن'),
  'lunge': ('lunges and split squats', 'اللانجز والسبليت سكوات'),
  'leg_extension': ('leg extensions', 'الليغ إكستنشن'),
  'squat': ('squats and leg presses', 'السكوات والليغ برس'),
  'calf': ('calf raises', 'السمانة'),
};

/// What [t] keeps out of the plan, in a line: its movement patterns, then a
/// few of its name words ("a+b" shown as "a b").
String injuryAvoidedText(InjuryType t, {required bool ar}) {
  final patterns = [
    for (final p in t.patterns)
      if (kPatternLabels[p] case final l?) ar ? l.$2 : l.$1,
  ];
  final words = [
    for (final w in t.tokens.take(4)) w.replaceAll('+', ' '),
  ];
  final sep = ar ? '، ' : ', ';
  final parts = [
    if (patterns.isNotEmpty) patterns.join(sep),
    if (words.isNotEmpty)
      ar ? 'وأي تمرين فيه: ${words.join(sep)}' : 'and anything with: ${words.join(sep)}',
  ];
  return parts.join(ar ? ' — ' : ' — ');
}

// ── «أي حركة بتوجعك؟» ─────────────────────────────────────────────────────────
//
// The follow-up to "a current injury?": which MOVEMENT hurts. Asked for any
// injury (it narrows what is kept out to what the player feels) and needed
// for «إصابة ثانية» — an injury the list above does not know. With a
// movement the app can still train around it: the plan carries on without
// those movements and the coach reviews it at the same time, instead of the
// whole plan waiting for the coach (HealthScreen.holds / needsLook).
//
// [patterns] are WorkoutPlanEngine.movementPatternOf keys; [tokens] are name
// words for the lifts no pattern covers ("a+b" needs both words), matched
// like the injuries' own tokens.
class PainMovement {
  const PainMovement({
    required this.id,
    required this.ar,
    required this.en,
    required this.patterns,
    this.tokens = const [],
  });
  final String id;
  final String ar;
  final String en;
  final Set<String> patterns;
  final List<String> tokens;
}

const List<PainMovement> kPainMovements = [
  PainMovement(
    id: 'overhead',
    ar: 'رفع اليدين فوق الراس',
    en: 'Lifting overhead',
    patterns: {'overhead_press', 'front_raise', 'lateral_raise',
      'tri_overhead', 'upright_row'},
    tokens: ['overhead', 'snatch', 'jerk', 'handstand'],
  ),
  PainMovement(
    id: 'press',
    ar: 'الدفع من الصدر',
    en: 'Pressing from the chest',
    patterns: {'flat_press', 'incline_press', 'decline_press', 'dip', 'fly',
      'close_grip_press'},
    tokens: ['push up', 'push-up', 'pushup'],
  ),
  PainMovement(
    id: 'pull',
    ar: 'السحب',
    en: 'Pulling',
    patterns: {'row', 'vertical_pull', 'pullover', 'straight_arm', 'rear_delt'},
    tokens: ['pull up', 'pull-up', 'chin up', 'chin-up'],
  ),
  PainMovement(
    id: 'squat',
    ar: 'ثني الركبة (القرفصاء والطعنات)',
    en: 'Bending the knee (squats, lunges)',
    patterns: {'squat', 'lunge', 'leg_extension'},
    tokens: ['step up', 'step-up', 'jump', 'pistol', 'sissy'],
  ),
  PainMovement(
    id: 'hinge',
    ar: 'الانحناء للأمام والرفع عن الأرض',
    en: 'Bending forward, lifting from the floor',
    patterns: {'hinge'},
    tokens: ['bent over', 'good morning', 'swing', 'clean'],
  ),
  PainMovement(
    id: 'trunk',
    ar: 'ثني الجذع (البطن)',
    en: 'Curling the trunk (sit-ups)',
    patterns: {'ab_flexion', 'ab_raise'},
    tokens: ['sit up', 'sit-up', 'v up', 'v-up'],
  ),
  PainMovement(
    id: 'twist',
    ar: 'لفّ الجذع',
    en: 'Twisting',
    patterns: {'ab_rotation'},
    tokens: ['twist', 'woodchop', 'wood chop', 'rotation'],
  ),
  PainMovement(
    id: 'grip',
    ar: 'القبض وثني الرسغ',
    en: 'Gripping, bending the wrist',
    patterns: {'wrist', 'carry', 'curl_reverse'},
    tokens: ['farmer', 'dead hang'],
  ),
];

PainMovement? painMovementById(String id) {
  for (final m in kPainMovements) {
    if (m.id == id) return m;
  }
  return null;
}

/// What sore movements keep out of the plan.
InjuryPlan painMovementsPlan(Iterable<String> ids) {
  final patterns = <String>{};
  final tokens = <String>{};
  for (final id in ids) {
    final m = painMovementById(id);
    if (m == null) continue;
    patterns.addAll(m.patterns);
    tokens.addAll(m.tokens);
  }
  return InjuryPlan(patterns: patterns, tokens: tokens);
}
