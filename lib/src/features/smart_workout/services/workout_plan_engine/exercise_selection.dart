part of '../workout_plan_engine.dart';

/// Name tokens that mark technique-heavy / bar-drop-risk variations a
/// brand-new player shouldn't be assigned (complex grips like close/reverse
/// grip, Olympic-lift derivatives, advanced skill work). Hard-excluded for
/// beginners ONLY — the catalog tags several of these "Beginner" anyway.
const List<String> _beginnerBlockedTokens = [
  'close grip', 'close-grip', 'reverse grip', 'reverse-grip',
  'behind the neck', 'deficit', 'zercher', 'guillotine', 'jefferson',
  'muscle up', 'muscle-up', 'pistol', 'nordic', 'dragon flag',
  'snatch', 'clean', 'jerk', 'windmill', 'get up', 'get-up',
  'paused ', 'pause ', 'tempo', 'dead stop', 'deadstop', 'suitcase',
  'one arm barbell', 'single arm barbell',
];

/// Specialty implements a beginner plan should never assign.
const Set<String> _beginnerBlockedEquipment = {
  'chains', 'rings', 'tire', 'fat bar', 'safety bar', 'landmine',
};

/// Warmup / mobility / recovery entries that shouldn't compete for the main
/// strength slots of a session.
const Set<String> _auxiliaryTypes = {
  'warmup', 'smr', 'stretching', 'activation', 'conditioning',
};

/// Evidence-based exercise tiers (S=3.0, A=2.2, B=1.2, C=0.3, D=-2.0),
/// distilled from EMG/hypertrophy literature: stimulus-to-fatigue ratio,
/// stretch-mediated hypertrophy, resistance profile, stability demand,
/// long-term joint health, and progressive-overload potential.
/// ORDER MATTERS: specific tokens must precede generic ones
/// ('romanian deadlift' before 'deadlift', 'preacher curl' before 'curl').
const Map<String, double> _evidenceTiers = {
  // ── Name spellings the generic tokens below get wrong. The catalog
  // writes "Lat Pull Down" (two words), which no token matched, so the
  // most standard back lift scored like an unknown one and lost to every
  // row; a "Leg Press Calf Raise" matched 'leg press' and scored as a
  // squat; a straight-arm pull down is a lat isolation, not a pull down.
  'calf raise': 2.2, 'straight arm': 1.2, 'straight-arm': 1.2,
  'lat pull down': 3.0, 'pull down': 2.2,
  // ── S tier: best stimulus-to-fatigue, loadable, joint-friendly.
  'bench press': 3.0, 'chest press': 3.0,
  'lat pulldown': 3.0, 'pull up': 3.0, 'chin up': 3.0,
  'chest supported row': 3.0, 'seated row': 3.0, 'cable row': 3.0,
  'shoulder press': 3.0, 'overhead press': 3.0,
  'lateral raise': 3.0,
  'leg press': 3.0, 'hack squat': 3.0, 'squat': 3.0,
  'romanian deadlift': 3.0, 'hip thrust': 3.0,
  'leg curl': 3.0,
  'preacher curl': 3.0, 'incline dumbbell curl': 3.0,
  'overhead tricep extension': 3.0, 'overhead extension': 3.0,
  'cable crunch': 3.0,
  // ── A tier: excellent with minor limitations.
  'machine row': 2.2, 'dumbbell row': 2.2, 't-bar row': 2.2,
  'pulldown': 2.2, 'pec deck': 2.2, 'crossover': 2.2, 'push up': 2.2,
  'arnold press': 2.2, 'face pull': 2.2, 'rear delt': 2.2,
  'reverse fly': 2.2, 'fly': 2.2, 'dip': 2.2,
  'leg extension': 2.2, 'split squat': 2.2, 'lunge': 2.2, 'step up': 2.2,
  'stiff leg': 2.2, 'glute bridge': 2.2,
  'hammer curl': 2.2, 'skullcrusher': 2.2, 'skull crusher': 2.2,
  'pushdown': 2.2, 'push down': 2.2, 'tricep extension': 2.2,
  'shrug': 2.2, 'wrist curl': 2.2, 'farmer': 2.2,
  'hanging leg raise': 2.2, 'curl': 2.2,
  // ── B tier: good but less efficient (fatigue/stability/resistance curve).
  'bent over row': 1.2, 'pullover': 1.2, 'front raise': 1.2,
  'good morning': 1.2, 'back extension': 1.2, 'hyperextension': 1.2,
  'concentration curl': 1.2, 'reverse curl': 1.2,
  'crunch': 1.2, 'plank': 1.2, 'leg raise': 1.2,
  // ── C tier: situational (poor resistance profile, redundancy, or
  // joint-stress concerns: upright row = impingement risk; conventional
  // deadlift = strength tool with poor SFR for hypertrophy sessions).
  'upright row': 0.3, 'kickback': 0.3, 'sit up': 0.3,
  'russian twist': 0.3, 'deadlift': 0.3,
};

/// Exercises excluded for EVERYONE: unnecessary injury risk with no unique
/// stimulus benefit (scientific consensus, not popularity).
const List<String> _avoidTierTokens = [
  'behind the neck', 'guillotine', 'bench dip',
  // The same lifts as the catalog also spells them ("Behind Neck Lat Pull
  // Down", "Close Grip Press Behind-The-Neck").
  'behind neck', 'behind-the-neck',
];

bool _isAvoidTier(ExerciseModel e) {
  final n = e.name.toLowerCase();
  return _avoidTierTokens.any(n.contains);
}

/// Tier score for [name]; unlisted exercises default to 0 (C-ish) and rely
/// on equipment/mechanics scoring to surface.
double _tierScore(String name) {
  final padded = ' ${name.toLowerCase()} ';
  for (final entry in _evidenceTiers.entries) {
    final t = entry.key;
    // Single-word tokens get a leading space so 'row' can't match 'narrow'.
    final needle = t.contains(' ') ? t : ' $t';
    if (padded.contains(needle)) return entry.value;
  }
  return 0.0;
}

/// Movement-pattern classifier: two exercises with the same pattern are
/// near-interchangeable (flat DB press vs Smith bench press), so a single
/// session should not contain two of them. ORDER MATTERS (specific first).
const Map<String, String> _movementPatternTokens = {
  // ── Ahead of everything: words that decide the pattern whatever else
  // the name says. A calf raise done on the leg press is a calf raise; a
  // straight-arm pull down is not a pull down; a rear-delt / reverse fly
  // is not a chest fly (it blocked the chest fly, and the other way
  // round); an "Incline Bench … Row" or a "Rope Crossover … Row" is a row,
  // not an incline press or a fly — which had let three rows into one day.
  'calf': 'calf',
  'straight arm': 'straight_arm', 'straight-arm': 'straight_arm',
  'upright row': 'upright_row',
  'face pull': 'rear_delt', 'rear delt': 'rear_delt',
  'reverse fly': 'rear_delt',
  'row': 'row',
  'incline bench': 'incline_press', 'incline press': 'incline_press',
  'incline chest': 'incline_press', 'incline dumbbell bench': 'incline_press',
  'split squat': 'lunge', 'lunge': 'lunge', 'step up': 'lunge',
  'decline': 'decline_press',
  'bench press': 'flat_press', 'chest press': 'flat_press',
  'floor press': 'flat_press', 'push up': 'flat_press',
  'pec deck': 'fly', 'crossover': 'fly', 'fly': 'fly',
  'pullover': 'pullover',
  'pulldown': 'vertical_pull', 'pull down': 'vertical_pull',
  'pull up': 'vertical_pull', 'pull-up': 'vertical_pull',
  'chin up': 'vertical_pull', 'chin-up': 'vertical_pull',
  'shrug': 'shrug',
  'shoulder press': 'overhead_press', 'overhead press': 'overhead_press',
  'military press': 'overhead_press', 'arnold press': 'overhead_press',
  'lateral raise': 'lateral_raise', 'front raise': 'front_raise',
  'leg press': 'squat', 'hack squat': 'squat', 'squat': 'squat',
  'romanian deadlift': 'hinge', 'stiff leg': 'hinge', 'deadlift': 'hinge',
  'good morning': 'hinge', 'pull through': 'hinge',
  'back extension': 'hinge', 'hyperextension': 'hinge',
  'hip thrust': 'glute_bridge', 'glute bridge': 'glute_bridge',
  'leg extension': 'leg_extension', 'leg curl': 'leg_curl',
  'hammer curl': 'curl_neutral', 'reverse curl': 'curl_reverse',
  'wrist': 'wrist', 'curl': 'curl',
  'pushdown': 'tri_pushdown', 'push down': 'tri_pushdown',
  'overhead tricep': 'tri_overhead', 'overhead extension': 'tri_overhead',
  'skull': 'tri_skull', 'kickback': 'tri_kickback', 'dip': 'dip',
  'tricep extension': 'tri_extension',
  'crunch': 'ab_flexion', 'sit up': 'ab_flexion',
  'leg raise': 'ab_raise', 'knee raise': 'ab_raise',
  'plank': 'ab_iso', 'pallof': 'ab_iso', 'twist': 'ab_rotation',
  'farmer': 'carry',
};

/// Coordination/complexity friction — soft penalty (heavier for beginners).
const List<String> _complexityTokens = [
  'single leg', 'single arm', 'one arm', 'one leg', 'alternating',
  // …and as the catalog also writes them ("One-Arm Seated Cable Row"),
  // which slipped past the spaced forms.
  'single-leg', 'single-arm', 'one-arm', 'one-leg',
  'isometric', 'partial', 'banded', 'chain', 'eccentric',
  'stability ball', 'swiss ball', 'bosu', 'valslide',
];

/// Equipment on which weight can be measurably increased week to week —
/// what progressive overload needs.
const Set<String> _loadableEquipment = {
  'barbell', 'dumbbell', 'machine', 'cable', 'ez bar', 'trap bar',
};

bool _passesBeginnerGate(ExerciseModel e, String level) {
  if (WorkoutPlanEngine.normalizeLevel(level) != 'beginner') return true;
  if (_beginnerBlockedEquipment
      .contains(e.equipmentRequired.trim().toLowerCase())) {
    return false;
  }
  // Padded, so a token with a trailing space ('pause ') also matches at
  // the end of a name and ' dip' matches the word, not "dipper".
  final n = ' ${e.name.toLowerCase()} ';
  for (final t in _beginnerBlockedTokens) {
    if (n.contains(t)) return false;
  }
  if (!n.contains('assisted')) {
    for (final t in _beginnerBodyweightBlocks) {
      if (n.contains(t)) return false;
    }
  }
  return true;
}

/// Bodyweight lifts most new players cannot do for a set of 8 yet: pull
/// ups, chin ups, dips. The catalog tags them "Beginner", and a beginner
/// plan opened the back with a wide-grip chin up and gave the triceps a
/// dip. Their assisted versions (machine / band) stay allowed — that is
/// how a beginner builds up to them. Beginners only.
const List<String> _beginnerBodyweightBlocks = [
  'pull up', 'pull-up', 'pullup', 'chin up', 'chin-up', 'chinup', ' dip',
];

/// Variants that are skill or impact work, not hypertrophy lifts: jumps
/// and the snatch grip. They were reaching intermediate plans ("Barbell
/// Split Squat With Jump", "Snatch Grip Romanian Deadlift"); advanced
/// players keep them. Strength pools only — cardio keeps its jump rope.
const List<String> _nonAdvancedBlockedTokens = [
  ' jump', 'snatch grip', 'snatch-grip',
];

/// The skill gates for [level]. With a coach's review ([m]) its skill and
/// balance ratings replace the name-based rules: beginners get skill 1, or
/// skill 2 that isn't also unstable; intermediates up to skill 2;
/// advanced everything. Beginners still never get equipment they can't
/// use yet or the bodyweight lifts they can't do a set of (pull ups, dips)
/// — that is strength, not skill.
bool _passesLevelGates(
  ExerciseModel e,
  String level,
  ExerciseMeta? m,
) {
  if (m == null) {
    return _passesBeginnerGate(e, level) && _passesNonAdvancedGate(e, level);
  }
  switch (WorkoutPlanEngine.normalizeLevel(level)) {
    case 'advanced':
      return true;
    case 'intermediate':
      return m.skill <= 2;
  }
  if (_beginnerBlockedEquipment
      .contains(e.equipmentRequired.trim().toLowerCase())) {
    return false;
  }
  final n = ' ${e.name.toLowerCase()} ';
  if (!n.contains('assisted') && _beginnerBodyweightBlocks.any(n.contains)) {
    return false;
  }
  return m.skill == 1 || (m.skill == 2 && m.stability <= 2);
}

/// A coach's rating of [m] for the player's [goal], as a score: a strong
/// choice moves up, "not suited" drops far enough that it is only taken
/// when nothing else is left. Unreviewed: 0 (the engine's own score).
double _reviewedGoalFit(ExerciseMeta? m, String goal) {
  if (m == null) return 0;
  final key = switch (goal) {
    'fat_loss' || 'strength' || 'power' => goal,
    _ => 'muscle_gain',
  };
  final fit = m.goalFit[key];
  if (fit == null) return 0;
  return switch (fit) {
    0 => -3.0,
    2 => 0.8,
    _ => 0.0,
  };
}

bool _passesNonAdvancedGate(ExerciseModel e, String level) {
  if (WorkoutPlanEngine.normalizeLevel(level) == 'advanced') return true;
  final n = ' ${e.name.toLowerCase()} ';
  for (final t in _nonAdvancedBlockedTokens) {
    if (n.contains(t)) return false;
  }
  return true;
}

/// What a muscle's FIRST exercise of the day may be: its main lift — a
/// standard multi-joint movement the session is built around and the
/// heaviest thing the player does while fresh. Only these four muscles
/// have one; the rest open with whatever ranks best.
const Map<String, Set<String>> _mainLiftPatterns = {
  'Chest': {'flat_press', 'incline_press'},
  'Back': {'vertical_pull', 'row'},
  'Shoulders': {'overhead_press'},
  'Legs': {'squat'},
};

/// Variants that make a movement a poor main lift even when its pattern
/// fits: odd grips and angles, one side at a time, attachments, add-ons,
/// partial ranges, technique-heavy squats. Fine later in the day.
const List<String> _oddVariantTokens = [
  'decline', 'wide grip', 'wide-grip', 'reverse grip', 'reverse-grip',
  'close grip', 'close-grip', 'underhand', 'overhand', 'straight arm',
  'one arm', 'one-arm', 'single arm', 'single-arm', 'one leg', 'one-leg',
  'single leg', 'single-leg', 'alternating', 'rope', 'crossover',
  'jump', 'snatch', 'deficit', 'paused', 'pause ', 'tempo', 'pin ',
  'board', 'floor', 'band', 'chain', 'isometric', 'partial', 'eccentric',
  'kneeling', 'stability ball', 'swiss ball', 'bosu', 'twist', 'squeeze',
  'with ', 'to neck', 'calf', 'quarter', 'half ', 'speed', 'wall ',
  'frog', 'plie', 'prisoner', 'pistol', 'sissy', 'zercher', 'cossack',
  'skater', 'counterbalanced', 'overhead squat', 'overhead banded',
  'anderson', 'feet forward',
];

/// Equipment a main lift is done with: something that can be loaded up
/// week after week. Bodyweight only for pull ups / chin ups.
const Set<String> _mainLiftEquipment = {
  'barbell', 'dumbbell', 'machine', 'cable', 'ez bar', 'trap bar',
  'smith machine',
};

bool _isOddVariant(ExerciseModel e) {
  final n = ' ${e.name.toLowerCase()} ';
  return _oddVariantTokens.any(n.contains);
}

/// Whether [e] may open [muscle]'s work for the day (see
/// [_mainLiftPatterns]).
bool _isMainLift(String muscle, ExerciseModel e) {
  final patterns = _mainLiftPatterns[muscle];
  if (patterns == null) return false;
  if (e.mechanics.trim().toLowerCase() != 'compound') return false;
  final pattern = WorkoutPlanEngine.movementPatternOf(e.name);
  if (!patterns.contains(pattern)) return false;
  if (_isOddVariant(e)) return false;
  final eq = e.equipmentRequired.trim().toLowerCase();
  return _mainLiftEquipment.contains(eq) ||
      (pattern == 'vertical_pull' && eq == 'bodyweight');
}

/// How suitable this equipment is for the player's level. Beginners are
/// steered to machines/cables/dumbbells (guided path, no bar to drop);
/// free barbell work grows in priority as the level rises.
const Map<String, double> _beginnerEquipScores = {
  'machine': 3.0, 'cable': 2.8, 'dumbbell': 2.6, 'bodyweight': 2.2,
  'bench': 2.0, 'ez bar': 1.8, 'bands': 1.5, 'barbell': 1.0,
  'exercise ball': 0.8, 'medicine ball': 0.8, 'kettle bells': 0.6,
};

const Map<String, double> _intermediateEquipScores = {
  'barbell': 2.6, 'dumbbell': 2.6, 'machine': 2.4, 'cable': 2.4,
  'ez bar': 2.2, 'bodyweight': 2.0, 'trap bar': 1.8,
  'kettle bells': 1.4, 'bands': 1.2,
};

const Map<String, double> _advancedEquipScores = {
  'barbell': 2.8, 'dumbbell': 2.6, 'cable': 2.3, 'machine': 2.2,
  'bodyweight': 2.0, 'trap bar': 2.0, 'ez bar': 2.0,
  'kettle bells': 1.6,
};

double _equipmentScore(String equipment, String level) {
  final eq = equipment.trim().toLowerCase();
  switch (WorkoutPlanEngine.normalizeLevel(level)) {
    case 'beginner':
      return _beginnerEquipScores[eq] ?? 0.4;
    case 'intermediate':
      return _intermediateEquipScores[eq] ?? 0.8;
    default:
      return _advancedEquipScores[eq] ?? 1.0;
  }
}

/// Builds a muscle's candidate pool ranked by [scoreExercise], best first.
/// A small seeded jitter varies picks BETWEEN players (and between plan
/// rebuilds via the seed) without ever letting a clearly weaker exercise
/// outrank a much better one.
List<ExerciseModel> _pool(
  Map<String, List<ExerciseModel>> catalog,
  String muscle,
  String level, {
  String goal = 'recomp',
  int seed = 0,
  bool highAdiposity = false,
  int age = 0,
  TrainingProfile avoid = TrainingProfile.none,
}) {
  final allowed = _allowedExperienceLevels(level).toSet();
  final all = catalog[muscle] ?? const <ExerciseModel>[];
  final filtered = all
      .where((e) => allowed.contains(_normalizeExpLevel(e.experienceLevel)))
      .where((e) =>
          !_auxiliaryTypes.contains(e.exerciseType.trim().toLowerCase()))
      .where((e) => !_isAvoidTier(e))
      .where((e) => _passesSafetyGate(e, level))
      .where((e) => _passesLevelGates(e, level, avoid.meta[e.name]))
      .where((e) =>
          _passesPhysicalSafetyGate(e, highAdiposity: highAdiposity, age: age))
      .where(avoid.allows)
      .toList();
  final rnd = seed != 0 ? Random(seed ^ muscle.hashCode) : null;
  final injured = avoid.cautionMuscles.contains(muscle);
  final scored = <ExerciseModel, double>{
    for (final e in filtered)
      e: WorkoutPlanEngine.scoreExercise(e, level: level, goal: goal) +
          (rnd == null ? 0.0 : rnd.nextDouble() * 1.5) +
          // An exercise the player likes moves up — enough to beat a
          // similar one, not enough to beat a clearly better one.
          (avoid.preferred.contains(e.name.toLowerCase()) ? 1.5 : 0.0) +
          _reviewedGoalFit(avoid.meta[e.name], goal) +
          (injured ? _injurySafeScore(e) : 0.0),
  };
  filtered.sort((a, b) => scored[b]!.compareTo(scored[a]!));
  return filtered;
}

/// Around an injury (TrainingProfile.cautionMuscles) the steadier option
/// first: a machine or cable guides the movement, a free bar asks the most
/// of the joints around it.
double _injurySafeScore(ExerciseModel e) {
  final eq = e.equipmentRequired.trim().toLowerCase();
  final n = e.name.toLowerCase();
  if (eq == 'machine' || eq == 'cable' || n.contains('smith')) return 1.0;
  if (n.contains('seated') || n.contains('supported')) return 0.4;
  if (eq == 'barbell' || eq == 'trap bar' || eq == 'safety bar') return -0.6;
  return 0.0;
}
