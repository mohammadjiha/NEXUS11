import 'package:cloud_firestore/cloud_firestore.dart';

import '../../gym/models/exercise_model.dart';

/// What a coach knows about an exercise that its library entry doesn't say:
/// what it does at the joints, how much skill and balance it takes, which
/// goals it serves, where it can be done, what can stand in for it, and how
/// to do it safely.
///
/// Stored at exerciseMeta/{id} (id = [ExerciseMeta.idFor] of the library
/// name). Every entry starts as a DRAFT — the app's own first guess
/// ([ExerciseMeta.draftFor]) — and only a qualified coach's review turns it
/// into something the plan engine uses ([reviewed]). Until then the engine
/// keeps its own rules for that exercise, so an unreviewed guess never
/// decides anything.
class ExerciseMeta {
  const ExerciseMeta({
    required this.name,
    required this.muscle,
    required this.jointActions,
    required this.skill,
    required this.stability,
    required this.goalFit,
    required this.places,
    required this.alternatives,
    required this.safetyAr,
    required this.safetyEn,
    this.reviewed = false,
    this.reviewedByName = '',
    this.reviewedAt,
  });

  /// The library name, exactly (the key everything matches on).
  final String name;

  /// Catalog muscle group ('Chest', 'Back', …).
  final String muscle;

  /// From [kJointActions].
  final List<String> jointActions;

  /// 1 simple · 2 needs practice · 3 technical (coaching recommended).
  final int skill;

  /// Balance it demands: 1 supported (machine, bench, cable) · 2 free ·
  /// 3 unstable or one side at a time.
  final int stability;

  /// Goal → 0 not suited · 1 fine · 2 a strong choice. Goals:
  /// muscle_gain, fat_loss, strength, power.
  final Map<String, int> goalFit;

  /// 'gym' and/or 'home'.
  final List<String> places;

  /// Library names of close substitutes, best first.
  final List<String> alternatives;

  final String safetyAr;
  final String safetyEn;

  /// A coach has checked it. Only reviewed entries reach the plan engine.
  final bool reviewed;
  final String reviewedByName;
  final DateTime? reviewedAt;

  static const goals = ['muscle_gain', 'fat_loss', 'strength', 'power'];

  /// A Firestore-safe id for a library name.
  static String idFor(String name) {
    final s = name
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return s.isEmpty ? 'x${name.hashCode.abs()}' : s;
  }

  ExerciseMeta copyWith({
    List<String>? jointActions,
    int? skill,
    int? stability,
    Map<String, int>? goalFit,
    List<String>? places,
    List<String>? alternatives,
    String? safetyAr,
    String? safetyEn,
    bool? reviewed,
    String? reviewedByName,
    DateTime? reviewedAt,
  }) =>
      ExerciseMeta(
        name: name,
        muscle: muscle,
        jointActions: jointActions ?? this.jointActions,
        skill: skill ?? this.skill,
        stability: stability ?? this.stability,
        goalFit: goalFit ?? this.goalFit,
        places: places ?? this.places,
        alternatives: alternatives ?? this.alternatives,
        safetyAr: safetyAr ?? this.safetyAr,
        safetyEn: safetyEn ?? this.safetyEn,
        reviewed: reviewed ?? this.reviewed,
        reviewedByName: reviewedByName ?? this.reviewedByName,
        reviewedAt: reviewedAt ?? this.reviewedAt,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'muscle': muscle,
        'jointActions': jointActions,
        'skill': skill,
        'stability': stability,
        'goalFit': goalFit,
        'places': places,
        'alternatives': alternatives,
        'safetyAr': safetyAr,
        'safetyEn': safetyEn,
        'status': reviewed ? 'reviewed' : 'draft',
      };

  factory ExerciseMeta.fromJson(Map<String, dynamic> m) {
    List<String> strings(Object? v) =>
        v is List ? v.whereType<String>().toList() : const <String>[];
    final fit = <String, int>{};
    final rawFit = m['goalFit'];
    if (rawFit is Map) {
      rawFit.forEach((k, v) {
        if (v is num) fit['$k'] = v.toInt().clamp(0, 2);
      });
    }
    final at = m['reviewedAt'];
    return ExerciseMeta(
      name: m['name'] as String? ?? '',
      muscle: m['muscle'] as String? ?? '',
      jointActions: strings(m['jointActions']),
      skill: ((m['skill'] as num?)?.toInt() ?? 1).clamp(1, 3),
      stability: ((m['stability'] as num?)?.toInt() ?? 1).clamp(1, 3),
      goalFit: fit,
      places: strings(m['places']),
      alternatives: strings(m['alternatives']),
      safetyAr: m['safetyAr'] as String? ?? '',
      safetyEn: m['safetyEn'] as String? ?? '',
      reviewed: m['status'] == 'reviewed',
      reviewedByName: m['reviewedByName'] as String? ?? '',
      reviewedAt: at is Timestamp ? at.toDate() : null,
    );
  }

  // ── The first guess ───────────────────────────────────────────────────────

  /// A draft for [e] from its name, muscle, equipment and type — what a
  /// coach then checks and corrects. [sameMuscle] (the library entries of
  /// the same muscle) is where substitutes are looked for.
  static ExerciseMeta draftFor(
    ExerciseModel e, {
    required String muscle,
    List<ExerciseModel> sameMuscle = const [],
  }) {
    final actions = jointActionsOf(e.name, muscle);
    final n = ' ${e.name.toLowerCase()} ';
    final eq = e.equipmentRequired.trim().toLowerCase();
    final type = e.exerciseType.trim().toLowerCase();
    final compound = e.mechanics.trim().toLowerCase() == 'compound';
    bool has(List<String> tokens) => tokens.any(n.contains);

    final olympic = type.contains('olympic') ||
        has([' clean', ' snatch', ' jerk', 'muscle up', 'muscle-up']);
    final plyo = type.contains('plyometric') ||
        has([' jump', ' hop', ' bound', 'throw', 'slam', ' swing']);
    final technical = olympic ||
        has(['pistol', 'handstand', 'kipping', 'dragon flag', 'planche',
            'front lever', 'nordic', 'turkish get']);
    final supported = const {'machine', 'cable', 'sled'}.contains(eq) ||
        has(['smith', 'seated', 'lying', 'machine', 'supported', 'chest supported',
            'preacher', 'leg press', 'hack squat']);
    final unstable = has(['single leg', 'single-leg', 'one leg', 'one-leg',
        'pistol', 'bosu', 'stability ball', 'swiss ball', 'exercise ball',
        'split squat', 'lunge', 'step up', 'step-up', 'single arm standing']);
    final freeCompound =
        compound && const {'barbell', 'dumbbell', 'kettle bells', 'trap bar',
            'bodyweight', 'ez bar', 'landmine'}.contains(eq);

    final skill = technical ? 3 : (freeCompound ? 2 : 1);
    final stability = unstable ? 3 : (supported ? 1 : 2);

    final barbellCompound = compound &&
        const {'barbell', 'trap bar', 'safety bar'}.contains(eq);
    final goalFit = <String, int>{
      'muscle_gain': olympic || plyo ? 1 : 2,
      'fat_loss': compound || plyo ? 2 : 1,
      'strength': barbellCompound ? 2 : (compound && !plyo ? 1 : 0),
      'power': olympic || plyo ? 2 : (barbellCompound ? 1 : 0),
    };

    const homeKit = {
      'bodyweight', 'none', '', 'dumbbell', 'bands', 'kettle bells',
      'barbell', 'ez bar', 'bench',
    };
    final atHome = homeKit.contains(eq) &&
        !has(['machine', 'cable', 'smith', 'sled']);

    final primary = actions.isEmpty ? '' : actions.first;
    final alternatives = <String>[];
    if (primary.isNotEmpty) {
      final lvl = _levelRank(e.experienceLevel);
      final scored = <(int, ExerciseModel)>[];
      for (final o in sameMuscle) {
        if (o.name == e.name) continue;
        final oActions = jointActionsOf(o.name, muscle);
        if (oActions.isEmpty || oActions.first != primary) continue;
        if (_levelRank(o.experienceLevel) > lvl) continue;
        final oType = o.exerciseType.trim().toLowerCase();
        if (oType != 'strength') continue;
        // A different implement is the more useful stand-in (the machine
        // is taken, there are no dumbbells at home …).
        final otherKit =
            o.equipmentRequired.trim().toLowerCase() != eq ? 1 : 0;
        final sameMech = o.mechanics == e.mechanics ? 1 : 0;
        scored.add((otherKit * 2 + sameMech, o));
      }
      scored.sort((a, b) => b.$1.compareTo(a.$1));
      for (final s in scored.take(3)) {
        alternatives.add(s.$2.name);
      }
    }

    final (ar, en) = _safetyFor(primary);
    return ExerciseMeta(
      name: e.name,
      muscle: muscle,
      jointActions: actions,
      skill: skill,
      stability: stability,
      goalFit: goalFit,
      places: ['gym', if (atHome) 'home'],
      alternatives: alternatives,
      safetyAr: ar,
      safetyEn: en,
    );
  }

  static int _levelRank(String level) {
    final l = level.toLowerCase();
    if (l.startsWith('adv')) return 2;
    if (l.startsWith('int')) return 1;
    return 0;
  }

  /// What the movement does at the joints, from its name and muscle. The
  /// first is the main one.
  static List<String> jointActionsOf(String name, String muscle) {
    final n = ' ${name.toLowerCase()} ';
    bool has(List<String> t) => t.any(n.contains);
    final out = <String>[];
    void add(String a) {
      if (!out.contains(a)) out.add(a);
    }

    // Order matters: the specific before the generic.
    if (has(['close grip', 'close-grip']) && has([' press', 'push up', 'push-up'])) {
      add('elbow_extension');
      add('horizontal_push');
    }
    if (has(['romanian', 'stiff leg', 'stiff-leg', 'good morning', 'deadlift',
        'rdl', 'hyperextension', 'back extension', 'pull through',
        'kettlebell swing', ' swing', 'rack pull', 'superman'])) {
      add('hip_hinge');
    }
    if (has(['hip thrust', 'glute bridge', 'hip bridge', 'kickback',
            'kick back']) &&
        muscle != 'Triceps') {
      add('hip_extension');
    }
    if (has(['hip flexion', 'hip flexor'])) add('hip_flexion');
    if (has(['leg curl', 'hamstring curl', 'nordic', 'glute ham'])) {
      add('knee_flexion');
    }
    if (has(['leg extension'])) add('knee_extension');
    if (has(['lunge', 'split squat', 'step up', 'step-up', 'pistol'])) {
      add('lunge');
    }
    if (has(['squat', 'leg press', 'hack', 'thruster'])) add('squat');
    if (has(['calf', 'heel raise']) ||
        (has(['toe raise']) && !has(['tibialis']))) {
      add('plantar_flexion');
    }
    if (has(['tibialis'])) add('dorsiflexion');
    if (has(['external rotation', 'no money'])) add('shoulder_external_rotation');
    if (has(['abduction', 'abductor', 'clamshell', 'lateral band walk'])) {
      add('hip_abduction');
    }
    if (has(['adduction', 'adductor'])) add('hip_adduction');
    if (has(['shrug'])) add('scapular_elevation');
    if (has(['face pull', 'rear delt', 'reverse fly', 'reverse flye',
        'rear lateral', 'band pull apart', 'pull-apart'])) {
      add('horizontal_abduction');
    }
    if (has(['upright row'])) {
      add('shoulder_abduction');
      add('scapular_elevation');
    }
    if (has(['lateral raise', 'side raise', 'lateral delt'])) {
      add('shoulder_abduction');
    }
    if (has(['front raise'])) add('shoulder_flexion');
    if (has(['pullover', 'straight arm', 'straight-arm'])) {
      add('shoulder_extension');
    }
    if (has(['pull up', 'pull-up', 'pullup', 'chin up', 'chin-up', 'chinup',
        'pulldown', 'pull down', 'pull-down'])) {
      add('vertical_pull');
    }
    if (has([' row', 'rows'])) add('horizontal_pull');
    if (has(['overhead press', 'shoulder press', 'military', 'arnold',
            'push press', 'landmine press', 'pike push', 'handstand',
            'thruster']) ||
        (muscle == 'Shoulders' && has([' press']))) {
      add('vertical_push');
    }
    if (has(['rope climb'])) add('vertical_pull');
    if (muscle == 'Chest' &&
        has(['fly', 'flye', 'crossover', 'pec deck', 'squeeze',
            'iron cross'])) {
      add('horizontal_adduction');
    }
    if (has(['bench press', 'chest press', 'floor press', 'push up',
        'push-up', 'pushup', 'incline press', 'decline press',
        'dumbbell press']) ||
        (muscle == 'Chest' && has([' press', ' dip']))) {
      add('horizontal_push');
    }
    if (has(['curl']) && !has(['leg curl', 'hamstring curl', 'wrist curl'])) {
      add('elbow_flexion');
    }
    if (muscle == 'Triceps' ||
        has(['pushdown', 'push down', 'skull', 'tricep', 'triceps',
            ' dip'])) {
      if (has(['extension', 'pushdown', 'push down', 'skull', 'kickback',
          ' dip', 'tricep', 'triceps', 'jm press', 'french press',
          'tate press'])) {
        add('elbow_extension');
      }
    }
    if (has(['wrist curl'])) {
      add(has(['reverse']) ? 'wrist_extension' : 'wrist_flexion');
    }
    if (has(['farmer', 'carry', 'suitcase'])) add('carry');
    if (muscle == 'Abs' || muscle == 'Core') {
      if (has(['plank', 'rollout', 'ab wheel', 'dead bug', 'hollow'])) {
        add('anti_extension');
      } else if (has(['pallof', 'side plank', 'suitcase'])) {
        add('anti_rotation');
      } else if (has(['twist', 'woodchop', 'wood chop', 'rotation',
          'russian'])) {
        add('trunk_rotation');
      } else {
        add('trunk_flexion');
      }
    }
    return out;
  }

  static (String, String) _safetyFor(String action) => switch (action) {
        'hip_hinge' => (
            'ظهرك محايد طول الحركة، والحركة من الورك مش من أسفل الظهر. ابدأ بوزن تقدر تتحكّم فيه.',
            'Keep a neutral back throughout; move from the hips, not the lower back. Start with a load you control.',
          ),
        'squat' => (
            'الركب بنفس اتجاه أصابع القدم والكعب ثابت. انزل للعمق اللي بتقدر تحافظ فيه على ظهر محايد.',
            'Knees track over the toes and heels stay down. Go as deep as you can keep a neutral back.',
          ),
        'lunge' => (
            'خطوة ثابتة والركبة الأمامية فوق القدم، وما تخلّيها تنهار لجوّا.',
            'Stable stance, front knee over the foot — don\'t let it cave in.',
          ),
        'horizontal_push' => (
            'لوحي الكتف مشدودين لورا وتحت، وما ترتد الوزن عن الصدر.',
            'Shoulder blades set back and down; don\'t bounce the weight off the chest.',
          ),
        'vertical_push' => (
            'شد البطن والمؤخرة، وما تقوّس أسفل ظهرك وانت تدفع لفوق.',
            'Brace the abs and glutes; don\'t arch the lower back as you press up.',
          ),
        'vertical_pull' || 'horizontal_pull' => (
            'اسحب بالظهر مش بالذراعين، وبدون رجّة أو تأرجح بالجسم.',
            'Pull with the back, not the arms, and without jerking or swinging.',
          ),
        'elbow_flexion' || 'elbow_extension' => (
            'الكوع ثابت مكانه، والحركة من الكوع بس، بدون تأرجح بالجسم.',
            'Keep the elbow in place and move only at the elbow — no body swing.',
          ),
        'shoulder_abduction' || 'shoulder_flexion' => (
            'ارفع لحد مستوى الكتف تقريباً، بوزن خفيف ومتحكّم فيه.',
            'Raise to about shoulder height with a light, controlled weight.',
          ),
        'horizontal_abduction' || 'scapular_elevation' => (
            'حركة بطيئة ومتحكّم فيها، والرقبة مرتاحة.',
            'Slow, controlled reps with a relaxed neck.',
          ),
        'knee_flexion' || 'knee_extension' => (
            'حركة متحكّم فيها بالاتجاهين، بدون قفل عنيف للركبة.',
            'Control both directions; don\'t snap the knee into lockout.',
          ),
        'plantar_flexion' => (
            'مدى كامل مع توقّف بسيط تحت، بدون ارتداد.',
            'Full range with a short pause at the bottom — no bouncing.',
          ),
        'trunk_flexion' || 'trunk_rotation' => (
            'الحركة من البطن، وما تشد رقبتك بإيدك.',
            'Move from the abs; don\'t pull on your neck.',
          ),
        'anti_extension' || 'anti_rotation' => (
            'الحوض مستقيم وما تخلّي أسفل ظهرك ينزل أو يلف.',
            'Keep the pelvis square; don\'t let the lower back sag or twist.',
          ),
        'carry' => (
            'وقفة طويلة وكتاف لورا، وخطوات قصيرة ثابتة.',
            'Stand tall, shoulders back, short steady steps.',
          ),
        _ => (
            'ابدأ بوزن خفيف وحركة متحكّم فيها، ووقّف إذا حسّيت بألم بالمفصل.',
            'Start light and controlled; stop if a joint hurts.',
          ),
      };
}

/// Joint actions a coach can tag, with their names.
const Map<String, (String, String)> kJointActions = {
  'horizontal_push': ('Horizontal push', 'دفع أفقي'),
  'vertical_push': ('Vertical push', 'دفع عمودي'),
  'horizontal_pull': ('Horizontal pull', 'سحب أفقي'),
  'vertical_pull': ('Vertical pull', 'سحب عمودي'),
  'horizontal_adduction': ('Chest fly (horizontal adduction)', 'ضم أفقي (فلاي)'),
  'horizontal_abduction': ('Rear delt (horizontal abduction)', 'فتح أفقي (كتف خلفي)'),
  'shoulder_abduction': ('Shoulder abduction', 'رفع جانبي للكتف'),
  'shoulder_flexion': ('Shoulder flexion', 'رفع أمامي للكتف'),
  'shoulder_extension': ('Shoulder extension', 'مدّ الكتف (بول أوفر)'),
  'scapular_elevation': ('Scapular elevation', 'رفع لوح الكتف (ترابيس)'),
  'squat': ('Squat (knee + hip extension)', 'سكوات (مدّ الركبة والورك)'),
  'lunge': ('Lunge / single leg', 'طعن / رجل وحدة'),
  'hip_hinge': ('Hip hinge (hip extension)', 'ثني الورك (مدّ الورك)'),
  'hip_extension': ('Hip extension (bridge / thrust)', 'مدّ الورك (جسر / ثرست)'),
  'knee_flexion': ('Knee flexion', 'ثني الركبة'),
  'knee_extension': ('Knee extension', 'مدّ الركبة'),
  'hip_abduction': ('Hip abduction', 'تبعيد الورك'),
  'hip_adduction': ('Hip adduction', 'تقريب الورك'),
  'hip_flexion': ('Hip flexion', 'ثني الورك للأمام'),
  'dorsiflexion': ('Shin (dorsiflexion)', 'رفع مشط القدم (الساق الأمامية)'),
  'shoulder_external_rotation':
      ('Shoulder external rotation', 'تدوير الكتف للخارج'),
  'plantar_flexion': ('Calf (plantar flexion)', 'سمانة (ثني أخمصي)'),
  'elbow_flexion': ('Elbow flexion', 'ثني الكوع'),
  'elbow_extension': ('Elbow extension', 'مدّ الكوع'),
  'wrist_flexion': ('Wrist flexion', 'ثني الرسغ'),
  'wrist_extension': ('Wrist extension', 'مدّ الرسغ'),
  'trunk_flexion': ('Trunk flexion', 'ثني الجذع'),
  'trunk_rotation': ('Trunk rotation', 'لف الجذع'),
  'anti_extension': ('Anti-extension (plank)', 'ثبات ضد التقوّس (بلانك)'),
  'anti_rotation': ('Anti-rotation', 'ثبات ضد اللف'),
  'carry': ('Loaded carry', 'حمل ومشي'),
};
