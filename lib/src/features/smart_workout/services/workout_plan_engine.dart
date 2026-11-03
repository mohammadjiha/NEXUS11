import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../gym/data/exercises_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../../profile/providers/body_metrics_provider.dart';
import '../models/exercise_meta.dart';
import '../models/routine_model.dart';
import '../providers/gym_training_provider.dart' show gymHasMachineFor;
import '../providers/split_setup_provider.dart';
import 'training_conditions.dart';

/// Per-player training profile derived from InBody / body-composition data.
/// Personalizes the plan beyond the experience level so two players at the same
/// level don't get identical workouts.
class TrainingProfile {
  /// Raw goal string from the player's metrics (e.g. "loseFat", "Build Muscle").
  final String goal;
  final double bodyFat; // %
  final double bmi;
  final String gender;

  /// Player's age in years (0 = unknown). Used alongside body composition for
  /// the physical-safety gate: some exercise types carry meaningfully higher
  /// injury/joint-stress risk for older players regardless of training
  /// experience (e.g. Olympic lifts, high-impact jumping).
  final int age;

  /// Muscle mass in kg (0 = unknown) and body weight in kg (0 = unknown).
  /// Together with [bodyFat] these let the physical-safety gate tell apart a
  /// heavily-muscled high-BMI athlete from a high-BMI player carrying excess
  /// fat — BMI alone can't distinguish the two, but body fat % + muscle mass
  /// can.
  final double muscleMass;
  final double weight;

  /// Deterministic per-player seed (e.g. from the user id) used to vary which
  /// exercises are picked. Same player => same plan; different players differ.
  final int seed;

  /// Per-exercise best/last weight (exercise name -> kg) from the player's
  /// history. Drives progressive overload: suggested weights track and gently
  /// push the player's real numbers, so the plan keeps progressing over time.
  final Map<String, double> history;

  /// Lower-case names of exercises the player took out of their plan (pain,
  /// not at their gym, or just not wanted). Never picked again.
  final Set<String> excluded;

  /// Movement-pattern keys ([WorkoutPlanEngine.movementPatternOf]) and name
  /// tokens kept out of the plan while a sore area rests.
  final Set<String> avoidPatterns;
  final Set<String> avoidTokens;

  /// Per exercise, the LAST session's working weight (kg) and whether every
  /// set reached the top of the rep range. Drives double progression: the
  /// weight goes up one step only after the reps are all there.
  final Map<String, ({double weight, bool reached, int reps})> last;

  /// Where the player trains: 'gym' (every exercise) or 'home' (only what
  /// [homeEquipment] allows). From the training profile in the setup.
  final String place;

  /// Home kit: 'dumbbells', 'bands', 'kettlebell', 'barbell', 'bench',
  /// 'pullup_bar'. Bodyweight is always there.
  final Set<String> homeEquipment;

  /// Lower-case names the player said they like — ranked up when they fit,
  /// never forced in.
  final Set<String> preferred;

  /// Recovery is short right now (sleeps under six hours, or called the week
  /// hard in the weekly review): one exercise fewer a day and one more rep
  /// kept in reserve, until it recovers.
  final bool lowRecovery;

  /// Coach-reviewed facts per exercise, by library name (reviewed entries
  /// only — exercise_meta_provider). Where an exercise has one, it decides
  /// the home/gym question, the skill gate, its fit for the goal and its
  /// first substitutes; everything else keeps the engine's own rules.
  final Map<String, ExerciseMeta> meta;

  /// From the cycle review: +1 one more set on each muscle's main exercise,
  /// -1 one set fewer on the assistance exercises, 0 the usual.
  final int volumeStep;

  /// A current injury from the health check (injury_catalog.dart). Its
  /// movements are already in [avoidPatterns] / [avoidTokens]; on top:
  ///   [cautionMuscles] — the muscles around it: machines and cables first,
  ///     one set fewer, one more rep in reserve, no weight increase;
  ///   [rehabNames] — library names (lower case, without the " Video
  ///     Exercise Guide" suffix), in order of preference: the first one that
  ///     can be done opens each session that trains a caution muscle.
  final Set<String> cautionMuscles;
  final List<String> rehabNames;

  /// An injury healed in the last two weeks: the movements it kept out are
  /// back, at 70 % of the last weight.
  final Set<String> returnPatterns;
  final Set<String> returnTokens;

  /// Back after a break (training_conditions.dart Comeback): every weight
  /// at [comebackFactor] of the last one (1 = no break), [comebackSetDrop]
  /// sets fewer and [comebackRirPlus] more reps in reserve, no step up.
  final double comebackFactor;
  final int comebackSetDrop;
  final int comebackRirPlus;

  /// What the player's gym said it does NOT have («أجهزة النادي», set by
  /// the owner or a coach): lower-case equipment names as the library
  /// writes them ('cable', 'smith machine', 'trap bar'…), plus 'bench'.
  /// Empty = everything is there. At the gym, nothing that needs one of
  /// these is planned.
  final Set<String> gymAbsent;

  const TrainingProfile({
    this.goal = '',
    this.bodyFat = 0,
    this.bmi = 0,
    this.gender = '',
    this.age = 0,
    this.muscleMass = 0,
    this.weight = 0,
    this.seed = 0,
    this.history = const {},
    this.excluded = const {},
    this.avoidPatterns = const {},
    this.avoidTokens = const {},
    this.last = const {},
    this.place = 'gym',
    this.homeEquipment = const {},
    this.preferred = const {},
    this.lowRecovery = false,
    this.meta = const {},
    this.volumeStep = 0,
    this.cautionMuscles = const {},
    this.rehabNames = const [],
    this.returnPatterns = const {},
    this.returnTokens = const {},
    this.comebackFactor = 1.0,
    this.comebackSetDrop = 0,
    this.comebackRirPlus = 0,
    this.gymAbsent = const {},
  });

  static const TrainingProfile none = TrainingProfile();

  /// Back after a break.
  bool get comingBack => comebackFactor < 1.0;

  /// This profile with some fields replaced — what every with… below uses,
  /// so a new field is copied in one place.
  TrainingProfile _copy({
    String? goal,
    String? gender,
    int? age,
    double? weight,
    Set<String>? excluded,
    String? place,
    Set<String>? homeEquipment,
    Set<String>? preferred,
    bool? lowRecovery,
    Map<String, ExerciseMeta>? meta,
    int? volumeStep,
    Set<String>? cautionMuscles,
    List<String>? rehabNames,
    Set<String>? returnPatterns,
    Set<String>? returnTokens,
    double? comebackFactor,
    int? comebackSetDrop,
    int? comebackRirPlus,
    Set<String>? gymAbsent,
  }) =>
      TrainingProfile(
        goal: goal ?? this.goal,
        bodyFat: bodyFat,
        bmi: bmi,
        gender: gender ?? this.gender,
        age: age ?? this.age,
        muscleMass: muscleMass,
        weight: weight ?? this.weight,
        seed: seed,
        history: history,
        excluded: excluded ?? this.excluded,
        avoidPatterns: avoidPatterns,
        avoidTokens: avoidTokens,
        last: last,
        place: place ?? this.place,
        homeEquipment: homeEquipment ?? this.homeEquipment,
        preferred: preferred ?? this.preferred,
        lowRecovery: lowRecovery ?? this.lowRecovery,
        meta: meta ?? this.meta,
        volumeStep: volumeStep ?? this.volumeStep,
        cautionMuscles: cautionMuscles ?? this.cautionMuscles,
        rehabNames: rehabNames ?? this.rehabNames,
        returnPatterns: returnPatterns ?? this.returnPatterns,
        returnTokens: returnTokens ?? this.returnTokens,
        comebackFactor: comebackFactor ?? this.comebackFactor,
        comebackSetDrop: comebackSetDrop ?? this.comebackSetDrop,
        comebackRirPlus: comebackRirPlus ?? this.comebackRirPlus,
        gymAbsent: gymAbsent ?? this.gymAbsent,
      );

  /// This profile with what a current (or just healed) injury asks of it.
  TrainingProfile withInjury({
    required Set<String> cautionMuscles,
    required List<String> rehabNames,
    required Set<String> returnPatterns,
    required Set<String> returnTokens,
  }) =>
      _copy(
        cautionMuscles: cautionMuscles,
        rehabNames: rehabNames,
        returnPatterns: returnPatterns,
        returnTokens: returnTokens,
      );

  /// This profile back after a break (null = training as usual).
  TrainingProfile withComeback(
          ({double factor, int setDrop, int rirPlus})? c) =>
      c == null
          ? this
          : _copy(
              comebackFactor: c.factor,
              comebackSetDrop: c.setDrop,
              comebackRirPlus: c.rirPlus,
            );

  /// This profile with what the player told the setup about where and how
  /// they train.
  TrainingProfile withTraining({
    required String place,
    required Set<String> homeEquipment,
    required Set<String> preferred,
    required bool lowRecovery,
    String? goal,
    int volumeStep = 0,
    Set<String> extraExcluded = const {},
  }) =>
      _copy(
        // The goal the player picked for training, when they picked one;
        // otherwise the one from their body profile.
        goal: goal ?? this.goal,
        // Plus, for one block, what the cycle review swapped out.
        excluded: extraExcluded.isEmpty
            ? excluded
            : {...excluded, ...extraExcluded},
        place: place,
        homeEquipment: homeEquipment,
        preferred: preferred,
        lowRecovery: lowRecovery,
        volumeStep: volumeStep,
      );

  /// This profile with body facts the player gave somewhere else (the AI
  /// tracking page asks for them when the body profile has none). Only the
  /// ones passed change.
  TrainingProfile withBody({String? gender, int? age, double? weight}) =>
      _copy(gender: gender, age: age, weight: weight);

  /// This profile with what the player's gym doesn't have.
  TrainingProfile withGym(Set<String> absent) =>
      absent.isEmpty ? this : _copy(gymAbsent: absent);

  /// This profile with the coach-reviewed exercise facts.
  TrainingProfile withMeta(Map<String, ExerciseMeta> meta) => _copy(meta: meta);

  /// Whether [e] may be put in this player's plan as far as their own
  /// exclusions and their equipment go (the safety gates are checked
  /// separately).
  bool allows(ExerciseModel e) => allowsName(e.name) && fitsPlace(e);

  /// Whether [e] can be done where the player trains. At the gym, anything;
  /// at home, bodyweight plus the kit they have — no machines, cables or
  /// Smith, a bench only if they have one, pull ups only with a bar.
  bool fitsPlace(ExerciseModel e) {
    if (place != 'home') return fitsGym(e);
    bool has(String k) => homeEquipment.contains(k);
    final eq = e.equipmentRequired.trim().toLowerCase();
    // A coach has said whether it can be done at home: that answer replaces
    // the name rules below; the kit (bench, bar, implement) is still checked.
    final reviewed = meta[e.name];
    if (reviewed != null && !reviewed.places.contains('home')) return false;
    final n = ' ${e.name.toLowerCase()} ';
    final needsBench = eq == 'bench' ||
        n.contains('bench') ||
        n.contains('incline') ||
        n.contains('decline') ||
        n.contains('preacher');
    if (needsBench && !has('bench')) return false;
    final needsBar = n.contains('pull up') ||
        n.contains('pull-up') ||
        n.contains('pullup') ||
        n.contains('chin up') ||
        n.contains('chin-up') ||
        n.contains('chinup') ||
        n.contains('hanging');
    if (needsBar && !has('pullup_bar')) return false;
    // Dips need parallel bars nobody lists as home kit (unless a coach has
    // marked a version as doable at home — on a bench, say).
    if (reviewed == null && n.contains(' dip')) return false;
    return _homeKitHas(eq, has);
  }

  /// Whether the player's gym has what [e] needs ([gymAbsent]). Bodyweight
  /// always fits; a bench is needed by name (incline, decline, preacher…).
  bool fitsGym(ExerciseModel e) {
    if (gymAbsent.isEmpty) return true;
    final eq = e.equipmentRequired.trim().toLowerCase();
    if (gymAbsent.contains(eq)) return false;
    // A machine it needs (leg press, lat pulldown…), or a piece the gym
    // added and turned off, listing this exercise.
    if (gymAbsent.contains('x:${e.name.toLowerCase()}')) return false;
    if (!gymHasMachineFor(e.name, eq, gymAbsent)) return false;
    if (gymAbsent.contains('smith machine') &&
        e.name.toLowerCase().contains('smith')) {
      return false;
    }
    if (gymAbsent.contains('bench')) {
      final n = ' ${e.name.toLowerCase()} ';
      if (n.contains('bench') ||
          n.contains('incline') ||
          n.contains('decline') ||
          n.contains('preacher')) {
        return false;
      }
    }
    return true;
  }

  static bool _homeKitHas(String eq, bool Function(String) has) {
    switch (eq) {
      case 'bodyweight':
      case 'none':
      case '':
        return true;
      case 'bench':
        return has('bench');
      case 'dumbbell':
        return has('dumbbells');
      case 'bands':
        return has('bands');
      case 'kettle bells':
        return has('kettlebell');
      case 'barbell':
      case 'ez bar':
        return has('barbell');
      default:
        return false; // machine, cable, Smith, sled, rings, …
    }
  }

  /// [allows], by exercise name.
  bool allowsName(String name) {
    if (!hasExclusions) return true;
    final n = name.toLowerCase();
    if (excluded.contains(n)) return false;
    if (avoidPatterns.contains(WorkoutPlanEngine.movementPatternOf(name))) {
      return false;
    }
    for (final t in avoidTokens) {
      if (nameHasToken(n, t)) return false;
    }
    return true;
  }

  /// [lowerName] contains [token]. A token "a+b" needs every part
  /// ("barbell+squat": a barbell squat of any kind, not a leg press).
  static bool nameHasToken(String lowerName, String token) {
    if (!token.contains('+')) return lowerName.contains(token);
    for (final part in token.split('+')) {
      if (part.isNotEmpty && !lowerName.contains(part)) return false;
    }
    return true;
  }

  /// [name] was kept out by an injury that healed in the last two weeks.
  bool isReturning(String name) {
    if (returnPatterns.isEmpty && returnTokens.isEmpty) return false;
    if (returnPatterns.contains(WorkoutPlanEngine.movementPatternOf(name))) {
      return true;
    }
    final n = name.toLowerCase();
    return returnTokens.any((t) => nameHasToken(n, t));
  }

  bool get hasExclusions =>
      excluded.isNotEmpty || avoidPatterns.isNotEmpty || avoidTokens.isNotEmpty;

  /// Builds a profile from the player's body-composition (InBody) metrics.
  /// [seed] should be stable per player (e.g. the user id hash) so the plan is
  /// reproducible for that player but differs between players. [history] maps
  /// exercise name -> best weight for progressive overload.
  factory TrainingProfile.fromMetrics(
    BodyMetrics m, {
    required int seed,
    Map<String, double> history = const {},
    Set<String> excluded = const {},
    Set<String> avoidPatterns = const {},
    Set<String> avoidTokens = const {},
    Map<String, ({double weight, bool reached, int reps})> last = const {},
  }) {
    return TrainingProfile(
      goal: m.goal,
      bodyFat: m.bodyFat,
      bmi: m.bmi,
      gender: m.gender,
      age: m.age,
      muscleMass: m.muscleMass,
      weight: m.weight,
      seed: seed,
      history: history,
      excluded: excluded,
      avoidPatterns: avoidPatterns,
      avoidTokens: avoidTokens,
      last: last,
    );
  }

  bool get _isFemale => gender.trim().toLowerCase().startsWith('f');

  /// Ratio of muscle mass to total body weight (0 when unknown). A high ratio
  /// (rule of thumb: ~45%+) signals an athletic/heavily-muscled build rather
  /// than excess fat mass.
  double get _muscleMassRatio => weight > 0 ? muscleMass / weight : 0;

  /// True when the player's *fat mass* (not just total mass) is high enough
  /// to carry meaningfully higher joint-loading risk, independent of training
  /// experience. Body fat % is the direct, gender-aware measure (ACE
  /// classification: ~25%+ for men, ~32%+ for women is the "obese" category)
  /// — this is more accurate than BMI alone, which can't tell a muscular
  /// heavy player from a fat-heavy one at the same body mass.
  ///
  /// Falls back to BMI ≥ 30 only when no body-fat scan is available, and even
  /// then skips the flag for players with a high muscle-mass ratio (their
  /// extra mass is muscle, not fat).
  bool get isHighAdiposity {
    if (bodyFat > 0) {
      final threshold = _isFemale ? 32.0 : 25.0;
      return bodyFat >= threshold;
    }
    if (bmi <= 0) return false;
    if (_muscleMassRatio >= 0.45) return false; // heavily muscled, not fat.
    return bmi >= 30.0;
  }

  /// Normalized training intent: 'fat_loss' | 'muscle_gain' | 'recomp' |
  /// 'maintain' | 'strength' | 'power'. Falls back to inferring from
  /// body-fat % when the goal is unknown. Strength and power are only ever
  /// chosen by the player (training profile), never inferred.
  String get normalizedGoal {
    final g = goal.toLowerCase();
    if (g.contains('strength') || g.contains('قوة') || g.contains('قوّة')) {
      return 'strength';
    }
    if (g.contains('power') ||
        g.contains('explosive') ||
        g.contains('قدرة') ||
        g.contains('سرعة') ||
        g.contains('انفجار')) {
      return 'power';
    }
    if (g.contains('fat') ||
        g.contains('lose') ||
        g.contains('cut') ||
        g.contains('weight') ||
        g.contains('سمن') ||
        g.contains('دهون') ||
        g.contains('تنشيف') ||
        g.contains('نحف') ||
        g.contains('وزن')) {
      return 'fat_loss';
    }
    if (g.contains('muscle') ||
        g.contains('build') ||
        g.contains('gain') ||
        g.contains('bulk') ||
        g.contains('عضل') ||
        g.contains('ضخام') ||
        g.contains('تضخيم')) {
      return 'muscle_gain';
    }
    if (g.contains('maintain') || g.contains('حفاظ') || g.contains('ثبات')) {
      return 'maintain';
    }
    if (g.contains('fit') || g.contains('recomp') || g.contains('لياقة')) {
      return 'recomp';
    }
    // Infer from body fat when the goal text is unknown/empty.
    if (bodyFat > 0) {
      final highBf = _isFemale ? 32.0 : 24.0;
      final lowBf = _isFemale ? 23.0 : 14.0;
      if (bodyFat >= highBf) return 'fat_loss';
      if (bodyFat <= lowBf) return 'muscle_gain';
    }
    return 'recomp';
  }
}

/// Result of generating a workout plan: the 7-day schedule plus the generated
/// routines (keyed by their generated id) that the schedule days point to.
class WorkoutPlanResult {
  final List<WorkoutDay> days;
  final Map<String, RoutineModel> routines;

  const WorkoutPlanResult({required this.days, required this.routines});

  static const WorkoutPlanResult empty =
      WorkoutPlanResult(days: <WorkoutDay>[], routines: {});
}

/// Builds level-aware, full-coverage workout plans directly from the real
/// exercise database (Firebase `exercises`, grouped by MuscleGroup).
///
/// Guarantees:
///  * Exercises only come from the catalog (never random / invented).
///  * Exercises respect the player's level using a *cumulative ceiling*:
///      beginner     -> Beginner
///      intermediate -> Beginner + Intermediate
///      advanced     -> Beginner + Intermediate + Advanced
///  * Every muscle group is trained at least once across the training week
///    (a gap-fill pass adds any muscle the split would otherwise miss) —
///    except Traps and Forearms for beginners, whose rows, pulldowns and
///    presses already work them.
///  * Beginners repeat their lifts: a big muscle's main lift is the same
///    every time it comes round in the week, and a day that recurs runs as
///    A / B / A — so what they log is on the same movements and progress
///    shows.
///  * A day never goes past its level's exercise count; only the gap-fill
///    may add ONE more, and only for a main muscle.
///  * Sets / reps / rest scale with the player's level.
///  * The big movers (Chest, Back, Legs) get their volume first; Traps and
///    Forearms are trained once a week, at the end of a day.
class WorkoutPlanEngine {
  /// Canonical Firebase MuscleGroup names.
  static const List<String> allMuscles = [
    'Chest',
    'Back',
    'Shoulders',
    'Legs',
    'Traps',
    'Triceps',
    'Biceps',
    'Abs',
    'Forearms',
  ];

  /// Maps a split "category" (e.g. Push) to the Firebase muscle groups it hits.
  static const Map<String, List<String>> _categoryMuscles = {
    'Push': ['Chest', 'Shoulders', 'Triceps'],
    'Pull': ['Back', 'Biceps', 'Traps', 'Forearms'],
    'Upper Body': [
      'Chest',
      'Back',
      'Shoulders',
      'Biceps',
      'Triceps',
      'Traps',
      'Forearms',
    ],
    'Lower Body': ['Legs', 'Abs'],
    'Full Body': [
      'Legs',
      'Chest',
      'Back',
      'Shoulders',
      'Biceps',
      'Triceps',
      'Abs',
      'Traps',
      'Forearms',
    ],
    'Arms': ['Biceps', 'Triceps', 'Forearms'],
    'Shoulders & Arms': ['Shoulders', 'Biceps', 'Triceps'],
    'Chest': ['Chest'],
    'Back': ['Back', 'Traps'],
    'Shoulders': ['Shoulders'],
    'Legs': ['Legs', 'Abs'],
  };

  static const List<String> _weekdays = [
    'MON',
    'TUE',
    'WED',
    'THU',
    'FRI',
    'SAT',
    'SUN',
  ];

  /// Normalizes any stored value to one of beginner/intermediate/advanced.
  static String normalizeLevel(String level) {
    final l = level.trim().toLowerCase();
    if (l.startsWith('adv')) return 'advanced';
    if (l.startsWith('int')) return 'intermediate';
    return 'beginner';
  }

  /// Cumulative ceiling: which ExperienceLevel buckets a level may draw from.
  static List<String> _allowedExperienceLevels(String level) {
    switch (normalizeLevel(level)) {
      case 'advanced':
        return const ['Beginner', 'Intermediate', 'Advanced'];
      case 'intermediate':
        return const ['Beginner', 'Intermediate'];
      default:
        return const ['Beginner'];
    }
  }

  /// Exercise types that require advanced coordination/technique or carry
  /// meaningfully higher injury risk (Olympic lifts, plyometric jumps,
  /// max-effort powerlifting/strongman work) — reserved for Advanced players
  /// ONLY, regardless of what the source data's ExperienceLevel field says.
  ///
  /// This exists because the catalog's ExperienceLevel tagging is unreliable
  /// for these types: e.g. several Kettlebell Clean & Press / Box Jump /
  /// Suitcase Deadlift entries are mislabeled "Beginner" in the raw data even
  /// though they're not appropriate first exercises for a new player.
  static const Set<String> _advancedOnlyTypes = {
    'olympic weightlifting',
    'plyometrics',
    'powerlifting',
    'strongman',
  };

  static bool _isAdvancedOnlyType(ExerciseModel e) =>
      _advancedOnlyTypes.contains(e.exerciseType.trim().toLowerCase());

  /// True when [e] is safe to surface for [level] once the advanced-only
  /// exercise-type gate is applied on top of the normal ExperienceLevel check.
  static bool _passesSafetyGate(ExerciseModel e, String level) =>
      normalizeLevel(level) == 'advanced' || !_isAdvancedOnlyType(e);

  /// Age (years) at/above which Olympic lifts and plyometric/jump work are
  /// excluded for EVERY level — these need high technical coaching load
  /// (Olympic lifts) or high joint impact (plyometrics) that general
  /// older-adult exercise guidelines advise against regardless of how long
  /// someone has trained.
  static const int _highRiskAgeCeiling = 60;

  /// Physical-safety gate: unlike [_passesSafetyGate] (which only relaxes as
  /// the player's *experience level* rises), this gate is driven by the
  /// player's *body* and cannot be unlocked by leveling up — a player with
  /// high fat mass (see [TrainingProfile.isHighAdiposity], which uses body
  /// fat % + muscle mass rather than raw BMI so a muscular heavy player isn't
  /// mistaken for an overweight one) or an older player stays excluded from
  /// these exercise types even at Advanced.
  static bool _passesPhysicalSafetyGate(
    ExerciseModel e, {
    required bool highAdiposity,
    required int age,
  }) {
    final type = e.exerciseType.trim().toLowerCase();
    if (highAdiposity && type == 'plyometrics') return false;
    if (age >= _highRiskAgeCeiling &&
        (type == 'plyometrics' || type == 'olympic weightlifting')) {
      return false;
    }
    return true;
  }

  // Per-level training volume. Evidence-based session budgets: ~15-25 hard
  // sets/session ceiling; 2-3 exercises per muscle per session is the
  // productive range (10-20 weekly sets/muscle spread over the split).
  static int _dayTarget(String level) {
    switch (normalizeLevel(level)) {
      case 'advanced':
        return 10;
      case 'intermediate':
        return 8;
      default:
        return 7;
    }
  }

  /// Training runs in blocks of [blockWeeks] weeks counted from the plan's
  /// start: four building weeks, then a lighter (deload) week; each new
  /// block changes the accessory exercises while the main lifts stay.
  static const int blockWeeks = 5;

  /// How many blocks a main lift stays before it moves to its next variant
  /// (intermediate and advanced — see generate).
  static const int mainLiftBlocks = 3;

  /// What block [block] is about, for an intermediate or advanced player
  /// with [goal]: 'heavy' (the main lifts go heavy) or 'muscle'; '' for a
  /// beginner or a goal that doesn't alternate.
  static String blockEmphasis(int block, String level, String goal) {
    if (normalizeLevel(level) == 'beginner') return '';
    if (goal != 'muscle_gain' && goal != 'recomp') return '';
    return block.isOdd ? 'heavy' : 'muscle';
  }

  /// The main lifts change at the start of block [block].
  static bool mainLiftsChange(int block, String level) =>
      normalizeLevel(level) != 'beginner' &&
      block > 0 &&
      block % mainLiftBlocks == 0;

  /// Where [now] falls: block number (0 = first), week inside it (0-based),
  /// and whether it is the lighter week.
  static ({int block, int week, bool deload}) blockOf(
    DateTime? start,
    DateTime now,
  ) {
    if (start == null) return (block: 0, week: 0, deload: false);
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(start.year, start.month, start.day))
        .inDays;
    if (days < 0) return (block: 0, week: 0, deload: false);
    final weeks = days ~/ 7;
    final week = weeks % blockWeeks;
    return (
      block: weeks ~/ blockWeeks,
      week: week,
      deload: week == blockWeeks - 1,
    );
  }

  /// The lighter week: ~40% fewer sets on every exercise (never below 2),
  /// same exercises and weights — enough to keep the habit and the skill
  /// while the body catches up.
  static RoutineModel deloadRoutine(RoutineModel r) => r.copyWith(
        exercises: [
          for (final x in r.exercises)
            x.copyWith(
              sets: max(2, (x.sets * 0.6).round()),
              // The lighter week is lighter in effort too: two more reps
              // kept in reserve on every set.
              targetRir: min(4, (x.targetRir ?? 2) + 2),
            ),
        ],
      );

  /// How many exercises fit a session of [minutes] at this level and goal:
  /// ~5 min of warm-up, then per exercise its sets × (~40 s of work + the
  /// rest this plan prescribes) plus a minute to set up. Never fewer than 3.
  static int exercisesForMinutes(int minutes, String level, String goal) {
    final sets = (_focalSets(level) + _normalSets(level)) / 2;
    final perSet = 40 + _rest(level, goal, false);
    final perExercise = sets * perSet / 60 + 1;
    final n = ((minutes - 5) / perExercise).round();
    return max(3, n);
  }

  /// Max exercises on a SINGLE-muscle day (bro split). 4-8 hard sets per
  /// muscle per session is where per-session gains plateau — 4-5 exercises
  /// × 3-4 sets already covers it; 6+ is junk volume.
  static int _singleMuscleCap(String level) =>
      normalizeLevel(level) == 'beginner' ? 4 : 5;

  static int _perMuscleCap(String level) {
    switch (normalizeLevel(level)) {
      case 'advanced':
        return 4;
      default:
        return 3;
    }
  }

  /// Small assistance muscles never need a big slice of the day — cap them so
  /// the leftover volume flows to the big movers instead.
  static const Set<String> _accessoryMuscles = {'Traps', 'Forearms', 'Abs'};

  /// The big movers. On a day that mixes muscles, each of these gets two
  /// exercises before any smaller muscle gets its first.
  static const List<String> _bigMuscles = ['Chest', 'Back', 'Legs'];

  /// Trained ONCE a week, as the last exercise of one day. Rows, pulldowns,
  /// presses and curls already work them hard, so a slot for them in every
  /// session is volume taken from the muscles that need it.
  static const List<String> _weeklyOnceMuscles = ['Traps', 'Forearms'];

  /// Where a weekly-once muscle goes when no day of the split names it
  /// (e.g. Forearms in a 4-day bro split): next to a muscle it works with.
  static const Map<String, List<String>> _relatedMuscles = {
    'Traps': ['Back', 'Shoulders'],
    'Forearms': ['Biceps', 'Back'],
  };

  /// The ordered, de-duplicated muscle list of a day made of [cats].
  static List<String> _musclesForCategories(List<String> cats) {
    final muscles = <String>[];
    for (final c in cats) {
      for (final mg in (_categoryMuscles[c] ?? const <String>[])) {
        if (!muscles.contains(mg)) muscles.add(mg);
      }
    }
    return muscles;
  }

  /// Exercises per muscle for one day of a PRESET split, by priority:
  ///  1. the big movers (Chest, Back, Legs) get up to two each;
  ///  2. every other muscle gets one — the ones trained least so far this
  ///     week first ([weekCounts]), so on a Full Body week the smaller
  ///     muscles take turns instead of the same one winning every day;
  ///  3. a weekly-once muscle hosted today gets its single exercise;
  ///  4. what is left of [target] goes round by round, big movers first.
  /// The day never passes [target]. A muscle may end at 0 when the target
  /// runs out before it; the week's gap-fill may then place it elsewhere.
  static List<int> _allocateDay(
    List<String> muscles, {
    required int target,
    required int effCap,
    required Set<String> weeklyToday,
    required bool beginner,
    Map<String, int> weekCounts = const {},
    List<String> focus = const [],
  }) {
    final counts = List<int>.filled(muscles.length, 0);
    var total = 0;
    // A beginner's arm work stays at two exercises on a day that also has a
    // big mover or shoulders (rows and presses already hit the arms); on an
    // arms-only day it may take three.
    final hasAnchor = muscles.any(
        (mg) => _bigMuscles.contains(mg) || mg == 'Shoulders');
    int limit(int m) {
      final mg = muscles[m];
      if (_weeklyOnceMuscles.contains(mg)) {
        return weeklyToday.contains(mg) ? 1 : 0;
      }
      if (_accessoryMuscles.contains(mg)) return min(2, effCap);
      if (beginner && (mg == 'Biceps' || mg == 'Triceps')) {
        return min(hasAnchor ? 2 : 3, effCap);
      }
      return effCap;
    }

    bool grow(int m) {
      if (counts[m] >= limit(m)) return false;
      counts[m]++;
      total++;
      return true;
    }

    final big = <int>[];
    final weekly = <int>[];
    final shoulders = <int>[];
    final rest = <int>[];
    for (int m = 0; m < muscles.length; m++) {
      final mg = muscles[m];
      if (_bigMuscles.contains(mg)) {
        big.add(m);
      } else if (_weeklyOnceMuscles.contains(mg)) {
        weekly.add(m);
      } else if (mg == 'Shoulders') {
        shoulders.add(m);
      } else {
        rest.add(m);
      }
    }
    final smaller = [...shoulders, ...rest];

    // Two each for the big movers — unless the day is so short (a 30-minute
    // session) that two each would leave nothing else: then one each first.
    final bigFirst = target >= 2 * big.length + 1 ? 2 : 1;
    for (final m in big) {
      while (counts[m] < bigFirst && total < target) {
        if (!grow(m)) break;
      }
    }
    // Focus muscles (the player's pick): one exercise more, ahead of the
    // other smaller muscles.
    for (int m = 0; m < muscles.length; m++) {
      if (focus.contains(muscles[m]) && total < target) grow(m);
    }
    // Least-trained-this-week first; ties keep the priority order.
    final firstPass = [...smaller]..sort((a, b) {
        final byWeek = (weekCounts[muscles[a]] ?? 0)
            .compareTo(weekCounts[muscles[b]] ?? 0);
        return byWeek != 0
            ? byWeek
            : smaller.indexOf(a).compareTo(smaller.indexOf(b));
      });
    for (final m in firstPass) {
      if (total < target) grow(m);
    }
    for (final m in weekly) {
      if (total < target) grow(m);
    }
    final order = [...big, ...smaller];
    var placed = true;
    while (placed && total < target) {
      placed = false;
      for (final m in order) {
        if (total < target && grow(m)) placed = true;
      }
    }
    return counts;
  }

  /// The order a day is trained in: multi-joint lifts first while the
  /// player is fresh, big muscles before small ones, then isolation work,
  /// then abs, and Traps/Forearms last. Ties keep the order they were
  /// picked in. [compound] maps an exercise name to whether it is a
  /// compound movement.
  /// [_orderDay], for plans built outside this engine (the Gemini plan),
  /// so every plan the player gets is trained in the same order.
  static List<RoutineExercise> orderDay(
    List<RoutineExercise> list,
    Map<String, bool> compound,
  ) =>
      _orderDay(list, compound);

  static List<RoutineExercise> _orderDay(
    List<RoutineExercise> list,
    Map<String, bool> compound,
  ) {
    int group(RoutineExercise e) {
      final mg = e.muscleGroup ?? '';
      if (_weeklyOnceMuscles.contains(mg)) return 3;
      if (mg == 'Abs') return 2;
      return (compound[e.name] ?? false) ? 0 : 1;
    }

    int tier(RoutineExercise e) {
      final mg = e.muscleGroup ?? '';
      if (_bigMuscles.contains(mg)) return 0;
      if (mg == 'Shoulders') return 1;
      return 2;
    }

    final idx = [for (int i = 0; i < list.length; i++) i];
    idx.sort((a, b) {
      final g = group(list[a]).compareTo(group(list[b]));
      if (g != 0) return g;
      final t = tier(list[a]).compareTo(tier(list[b]));
      if (t != 0) return t;
      return a.compareTo(b);
    });
    return [for (final i in idx) list[i]];
  }

  /// Exercises per muscle for one CUSTOM day (Build My Own) — the even
  /// split it has always used, so every muscle the player picked gets at
  /// least one exercise.
  static List<int> _allocateCustomDay(
    List<String> muscles, {
    required int target,
    required int effCap,
  }) {
    final nMuscles = muscles.isEmpty ? 1 : muscles.length;
    final base = (target ~/ nMuscles).clamp(1, effCap);
    final remainder = (target - base * nMuscles).clamp(0, nMuscles);

    // Accessory muscles (Traps/Forearms/Abs) stay small, and any leftover
    // volume flows to the big movers.
    final counts = List<int>.filled(muscles.length, 0);
    for (int m = 0; m < muscles.length; m++) {
      final want = base + (m < remainder ? 1 : 0);
      counts[m] = _accessoryMuscles.contains(muscles[m])
          ? min(want, 2)
          : min(want, effCap);
    }
    int leftover = target - counts.fold(0, (a, b) => a + b);
    int guard = 0;
    while (leftover > 0 && guard < 12) {
      bool placed = false;
      for (int m = 0; m < muscles.length && leftover > 0; m++) {
        if (_accessoryMuscles.contains(muscles[m])) continue;
        if (counts[m] < effCap) {
          counts[m]++;
          leftover--;
          placed = true;
        }
      }
      if (!placed) break;
      guard++;
    }
    return [for (final c in counts) c.clamp(1, effCap)];
  }

  static int _focalSets(String level) {
    switch (normalizeLevel(level)) {
      case 'advanced':
        return 5;
      case 'intermediate':
        return 4;
      default:
        return 3;
    }
  }

  static int _normalSets(String level) {
    switch (normalizeLevel(level)) {
      case 'advanced':
        return 4;
      default:
        return 3;
    }
  }

  // Reps/rest combine the experience level with the player's GOAL:
  //  * fat_loss     -> higher reps, shorter rest (more density / conditioning)
  //  * muscle_gain  -> moderate/heavier reps, longer rest
  //  * recomp/maintain -> level default
  // Isolation moves get a higher rep band than compounds at the same slot so
  // the session isn't one flat rep-range from start to finish.
  static String _reps(String level, String goal, bool focal,
      {bool isolation = false}) {
    switch (goal) {
      // Strength: the main lift heavy and low-rep, the rest in the middle
      // range that builds the muscle behind it.
      case 'strength':
        switch (normalizeLevel(level)) {
          case 'advanced':
            return focal ? '3-5' : (isolation ? '8-12' : '6-8');
          case 'intermediate':
            return focal ? '4-6' : (isolation ? '8-12' : '6-8');
          default:
            // A beginner learns the lift before going heavy on it.
            return focal ? '5-8' : (isolation ? '10-12' : '8-10');
        }
      // Power: few reps, each one as fast as possible with clean form —
      // the set ends long before the speed drops.
      case 'power':
        switch (normalizeLevel(level)) {
          case 'beginner':
            return focal ? '5-6' : (isolation ? '10-12' : '8-10');
          default:
            return focal ? '3-5' : (isolation ? '10-12' : '6-8');
        }
      case 'fat_loss':
        return focal ? '12-15' : '15-20';
      case 'muscle_gain':
        switch (normalizeLevel(level)) {
          case 'advanced':
            return focal ? '6-8' : (isolation ? '10-15' : '8-12');
          case 'intermediate':
            return focal ? '8-10' : (isolation ? '12-15' : '10-12');
          default:
            return focal ? '8-12' : (isolation ? '12-15' : '10-12');
        }
      default: // recomp / maintain
        switch (normalizeLevel(level)) {
          case 'advanced':
            return focal ? '6-10' : (isolation ? '10-12' : '8-12');
          case 'intermediate':
            return focal ? '8-12' : (isolation ? '12-15' : '10-12');
          default:
            return focal ? '10-12' : (isolation ? '12-15' : '10-12');
        }
    }
  }

  static int _rest(String level, String goal, bool focal) {
    switch (goal) {
      // Heavy and fast sets need the full recovery between them.
      case 'strength':
        return focal ? (normalizeLevel(level) == 'beginner' ? 150 : 180) : 120;
      case 'power':
        return focal ? 150 : 90;
      case 'fat_loss':
        return 45;
      case 'muscle_gain':
        return focal ? 90 : 75;
      default:
        return normalizeLevel(level) == 'advanced' ? 60 : 75;
    }
  }

  /// Ordered list of muscle-category groups per training day for a given split.
  static List<List<String>> _categoryMapping(int days, String splitType) {
    var split = splitType;
    if (split == 'ai_decide' || split == 'ai') {
      if (days <= 3) {
        split = 'fb';
      } else if (days == 4) {
        split = 'ul';
      } else if (days == 5) {
        // Upper / Lower / Push / Pull / Legs: every muscle twice a week.
        // (A bro split hits each muscle once, and twice a week grows more.)
        split = 'ul_ppl';
      } else {
        split = 'ppl';
      }
    }

    if (split == 'ul_ppl') {
      if (days >= 5) {
        return [
          ['Upper Body'],
          ['Lower Body'],
          ['Push'],
          ['Pull'],
          ['Lower Body'],
        ];
      }
      if (days >= 2) return [['Upper Body'], ['Lower Body']];
      return [['Full Body']];
    }

    // Push / Pull / Legs, then an Upper and a Lower day — what the setup
    // offers it as for five days. Every muscle twice a week, legs included.
    //
    // It used to fall in with Upper / Lower below, so a 5-day week came out
    // Upper, Lower, Upper, Lower, Upper: three upper days, two leg days and
    // no Push or Pull day at all, under a name that promised both.
    if (split == 'ppl_ul') {
      if (days >= 5) {
        return [
          ['Push'],
          ['Pull'],
          ['Lower Body'],
          ['Upper Body'],
          ['Lower Body'],
        ];
      }
      if (days >= 3) return [['Push'], ['Pull'], ['Lower Body']];
      if (days == 2) return [['Upper Body'], ['Lower Body']];
      return [['Full Body']];
    }

    // Seven days, no rest day (advanced only): Push / Pull / Legs twice, and
    // a seventh day for the arms — small muscles, little whole-body fatigue.
    // Every muscle at least twice a week.
    //
    // It used to borrow the 5-day bro split and loop it: Chest, Back,
    // Shoulders, Legs, Arms, Chest, Back — chest and back twice, legs and
    // shoulders once.
    if (split == 'advanced' && days >= 7) {
      return [
        ['Push'],
        ['Pull'],
        ['Lower Body'],
        ['Push'],
        ['Pull'],
        ['Lower Body'],
        ['Arms'],
      ];
    }

    if (split == 'ppl') {
      if (days >= 3) return [['Push'], ['Pull'], ['Lower Body']];
      if (days == 2) return [['Upper Body'], ['Lower Body']];
      return [['Full Body']];
    } else if (split == 'upper_lower' || split == 'ul') {
      if (days >= 2) return [['Upper Body'], ['Lower Body']];
      return [['Full Body']];
    } else if (split == 'full_body' || split == 'fb') {
      return [
        ['Full Body'],
        ['Full Body'],
        ['Full Body'],
      ];
    } else if (split == 'bro_split' || split == 'advanced') {
      if (days >= 5) {
        return [
          ['Chest'],
          ['Back'],
          ['Shoulders'],
          ['Lower Body'],
          ['Arms'],
        ];
      }
      if (days == 4) {
        return [
          ['Chest'],
          ['Back'],
          ['Shoulders & Arms'],
          ['Lower Body'],
        ];
      }
      if (days == 3) return [['Push'], ['Pull'], ['Lower Body']];
      if (days == 2) return [['Upper Body'], ['Lower Body']];
      return [['Full Body']];
    } else if (split == 'custom') {
      // Custom is handled elsewhere (player picks per day); fall back to FB.
      return [['Full Body']];
    }
    return [['Full Body']];
  }

  /// The week a split builds, day by day, for [days] training days — the
  /// same list [generate] uses (the split's days looped or cut to the
  /// count). For screens that show a split before it is chosen, and for the
  /// coach's view of a player's week, so neither can say something
  /// different from what is built. 'custom' has no fixed days: empty.
  static List<List<String>> weekForSplit(int days, String splitType) {
    if (days <= 0 || splitType == 'custom' || splitType.isEmpty) {
      return const [];
    }
    var mapping = _categoryMapping(days, splitType);
    while (mapping.length < days) {
      mapping = [...mapping, ..._categoryMapping(days, splitType)];
    }
    return mapping.take(days).toList();
  }

  /// The split that suits a player best for [days] training days — the one
  /// the setup marks «الأنسب إلك» (the player can still pick any other).
  ///
  /// Frequency first: every muscle at least twice a week grows more than
  /// once a week at the same weekly sets, so at each count the pick is the
  /// offered split that trains everything twice or more — never the
  /// one-muscle-a-day split, which trains each muscle once:
  ///   2–3 days  Full Body — 2–3× a week. A beginner repeats the main lifts
  ///             every session (learns them faster), a strength goal trains
  ///             them most often, and at home a whole-body day still has
  ///             enough exercises for the kit.
  ///   4 days    Upper / Lower — 2×, shorter sessions than Full Body.
  ///   5 days    Push / Pull / Legs + Upper / Lower — 2×.
  ///   6 days    Push / Pull / Legs twice — 2×.
  ///   7 days    the 7-day split for an advanced player (2×+); anyone else
  ///             «التطبيق يختار لك» (and the setup says 7 days is a lot).
  /// Returns the split id, one of those the setup offers for [days].
  static String recommendedSplit(int days, {required String level}) {
    if (days <= 3) return 'fb';
    if (days == 4) return 'ul';
    if (days == 5) return 'ppl_ul';
    if (days == 6) return 'ppl';
    return normalizeLevel(level) == 'advanced' ? 'advanced' : 'ai_decide';
  }

  /// The named splits the setup offers for [days] training days (besides
  /// «الذكاء يختار لك» and «ابنِ بنفسك»): what the AI chooses from for
  /// «الذكاء يختار لك». [splitLock] still applies.
  static List<String> splitOptions(int days) => switch (days) {
        <= 2 => const ['fb', 'ul'],
        3 => const ['ppl', 'fb'],
        4 => const ['ul', 'bro_split'],
        5 => const ['bro_split', 'ppl_ul'],
        6 => const ['ppl'],
        _ => const ['advanced'],
      };

  /// Why [split] is not offered to this player, or null when it is:
  ///   'level_intermediate'  one muscle a day (bro split) — not for a
  ///                         beginner: each lift comes round once a week, and
  ///                         a beginner learns and grows from repeating it;
  ///   'home'                one muscle a day at home — a whole session for
  ///                         one muscle needs machines and cables a home kit
  ///                         doesn't have (the plan would run short);
  ///   'level_advanced'      the 7-day split — no rest day at all, advanced
  ///                         only.
  /// The setup shows these locked with the reason. A plan already built on
  /// one keeps working; the lock is only for picking it.
  static String? splitLock(
    String split, {
    required String level,
    required String place,
  }) {
    final l = normalizeLevel(level);
    if (split == 'advanced' && l != 'advanced') return 'level_advanced';
    if (split == 'bro_split') {
      if (l == 'beginner') return 'level_intermediate';
      if (place == 'home') return 'home';
    }
    return null;
  }

  /// How many days of [weekForSplit] train each main muscle — Chest, Back,
  /// Shoulders, Legs, Biceps, Triceps. (Abs, Traps and Forearms ride along
  /// and are left out.)
  static Map<String, int> weeklyHitsForSplit(int days, String splitType) {
    const main = ['Chest', 'Back', 'Shoulders', 'Legs', 'Biceps', 'Triceps'];
    final hits = {for (final m in main) m: 0};
    for (final day in weekForSplit(days, splitType)) {
      for (final mg in _musclesForCategories(day)) {
        if (hits.containsKey(mg)) hits[mg] = hits[mg]! + 1;
      }
    }
    return hits;
  }

  /// The distinct day-categories a given split actually trains — e.g.
  /// ['Upper Body', 'Lower Body'] for an upper/lower split, or
  /// ['Chest', 'Back', 'Shoulders', 'Lower Body', 'Arms'] for a bro split.
  ///
  /// Exposed so UI that offers a "train something else instead" swap can list
  /// the categories that belong to the player's own split, rather than a fixed
  /// muscle list that could suggest "Chest" to someone running upper/lower.
  static List<String> categoriesForSplit(int days, String splitType) {
    final mapping = _categoryMapping(days, splitType);
    final out = <String>[];
    for (final group in mapping) {
      for (final c in group) {
        if (!out.contains(c)) out.add(c);
      }
    }
    return out;
  }

  static String _titleForCategories(List<String> categories) {
    if (categories.contains('Push')) return 'Push Day';
    if (categories.contains('Pull')) return 'Pull Day';
    if (categories.contains('Upper Body')) return 'Upper Body';
    if (categories.contains('Lower Body')) return 'Lower Body';
    if (categories.contains('Full Body')) return 'Full Body';
    if (categories.contains('Arms')) return 'Arms Day';
    if (categories.contains('Shoulders & Arms')) return 'Shoulders & Arms';
    if (categories.contains('Legs')) return 'Leg Day';
    if (categories.isEmpty) return 'Workout';
    return '${categories.first} Day';
  }

  static String _titleForCustom(List<String> muscles) {
    if (muscles.isEmpty) return 'Workout';
    if (muscles.length == 1) return '${muscles.first} Day';
    if (muscles.length >= 6) return 'Full Body';
    return muscles.take(2).join(' & ');
  }

  static String _weekdayName(int weekday) => _weekdays[weekday - 1];

  // ──────────────────────────────────────────────────────────────────────
  // Exercise-selection scoring: rank every candidate by how good it is FOR
  // THIS PLAYER instead of taking whatever sits first in the catalog.
  // ──────────────────────────────────────────────────────────────────────

  /// Name tokens that mark technique-heavy / bar-drop-risk variations a
  /// brand-new player shouldn't be assigned (complex grips like close/reverse
  /// grip, Olympic-lift derivatives, advanced skill work). Hard-excluded for
  /// beginners ONLY — the catalog tags several of these "Beginner" anyway.
  static const List<String> _beginnerBlockedTokens = [
    'close grip', 'close-grip', 'reverse grip', 'reverse-grip',
    'behind the neck', 'deficit', 'zercher', 'guillotine', 'jefferson',
    'muscle up', 'muscle-up', 'pistol', 'nordic', 'dragon flag',
    'snatch', 'clean', 'jerk', 'windmill', 'get up', 'get-up',
    'paused ', 'pause ', 'tempo', 'dead stop', 'deadstop', 'suitcase',
    'one arm barbell', 'single arm barbell',
  ];

  /// Specialty implements a beginner plan should never assign.
  static const Set<String> _beginnerBlockedEquipment = {
    'chains', 'rings', 'tire', 'fat bar', 'safety bar', 'landmine',
  };

  /// Warmup / mobility / recovery entries that shouldn't compete for the main
  /// strength slots of a session.
  static const Set<String> _auxiliaryTypes = {
    'warmup', 'smr', 'stretching', 'activation', 'conditioning',
  };

  /// Evidence-based exercise tiers (S=3.0, A=2.2, B=1.2, C=0.3, D=-2.0),
  /// distilled from EMG/hypertrophy literature: stimulus-to-fatigue ratio,
  /// stretch-mediated hypertrophy, resistance profile, stability demand,
  /// long-term joint health, and progressive-overload potential.
  /// ORDER MATTERS: specific tokens must precede generic ones
  /// ('romanian deadlift' before 'deadlift', 'preacher curl' before 'curl').
  static const Map<String, double> _evidenceTiers = {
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
  static const List<String> _avoidTierTokens = [
    'behind the neck', 'guillotine', 'bench dip',
    // The same lifts as the catalog also spells them ("Behind Neck Lat Pull
    // Down", "Close Grip Press Behind-The-Neck").
    'behind neck', 'behind-the-neck',
  ];

  static bool _isAvoidTier(ExerciseModel e) {
    final n = e.name.toLowerCase();
    return _avoidTierTokens.any(n.contains);
  }

  /// Tier score for [name]; unlisted exercises default to 0 (C-ish) and rely
  /// on equipment/mechanics scoring to surface.
  static double _tierScore(String name) {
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
  static const Map<String, String> _movementPatternTokens = {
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

  /// Pattern key for [name]. Unclassified exercises get a unique key so they
  /// never block each other.
  static String movementPatternOf(String name) {
    final padded = ' ${name.toLowerCase()} ';
    // A close-grip press is one triceps lift whatever its angle (flat,
    // incline, decline, Smith): one of them per day. Under the press
    // patterns, "Close Grip Bench Press" and "Decline Close Grip Bench
    // Press" counted as different movements, and a push day got both on
    // top of the chest presses.
    if ((padded.contains('close grip') || padded.contains('close-grip')) &&
        padded.contains(' press')) {
      return 'close_grip_press';
    }
    for (final entry in _movementPatternTokens.entries) {
      final t = entry.key;
      final needle = t.contains(' ') ? t : ' $t';
      if (padded.contains(needle)) return entry.value;
    }
    return 'x_${name.hashCode}';
  }

  /// Coordination/complexity friction — soft penalty (heavier for beginners).
  static const List<String> _complexityTokens = [
    'single leg', 'single arm', 'one arm', 'one leg', 'alternating',
    // …and as the catalog also writes them ("One-Arm Seated Cable Row"),
    // which slipped past the spaced forms.
    'single-leg', 'single-arm', 'one-arm', 'one-leg',
    'isometric', 'partial', 'banded', 'chain', 'eccentric',
    'stability ball', 'swiss ball', 'bosu', 'valslide',
  ];

  /// Equipment on which weight can be measurably increased week to week —
  /// what progressive overload needs.
  static const Set<String> _loadableEquipment = {
    'barbell', 'dumbbell', 'machine', 'cable', 'ez bar', 'trap bar',
  };

  static bool _passesBeginnerGate(ExerciseModel e, String level) {
    if (normalizeLevel(level) != 'beginner') return true;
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
  static const List<String> _beginnerBodyweightBlocks = [
    'pull up', 'pull-up', 'pullup', 'chin up', 'chin-up', 'chinup', ' dip',
  ];

  /// Variants that are skill or impact work, not hypertrophy lifts: jumps
  /// and the snatch grip. They were reaching intermediate plans ("Barbell
  /// Split Squat With Jump", "Snatch Grip Romanian Deadlift"); advanced
  /// players keep them. Strength pools only — cardio keeps its jump rope.
  static const List<String> _nonAdvancedBlockedTokens = [
    ' jump', 'snatch grip', 'snatch-grip',
  ];

  /// The skill gates for [level]. With a coach's review ([m]) its skill and
  /// balance ratings replace the name-based rules: beginners get skill 1, or
  /// skill 2 that isn't also unstable; intermediates up to skill 2;
  /// advanced everything. Beginners still never get equipment they can't
  /// use yet or the bodyweight lifts they can't do a set of (pull ups, dips)
  /// — that is strength, not skill.
  static bool _passesLevelGates(
    ExerciseModel e,
    String level,
    ExerciseMeta? m,
  ) {
    if (m == null) {
      return _passesBeginnerGate(e, level) && _passesNonAdvancedGate(e, level);
    }
    switch (normalizeLevel(level)) {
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
  static double _reviewedGoalFit(ExerciseMeta? m, String goal) {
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

  static bool _passesNonAdvancedGate(ExerciseModel e, String level) {
    if (normalizeLevel(level) == 'advanced') return true;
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
  static const Map<String, Set<String>> _mainLiftPatterns = {
    'Chest': {'flat_press', 'incline_press'},
    'Back': {'vertical_pull', 'row'},
    'Shoulders': {'overhead_press'},
    'Legs': {'squat'},
  };

  /// Variants that make a movement a poor main lift even when its pattern
  /// fits: odd grips and angles, one side at a time, attachments, add-ons,
  /// partial ranges, technique-heavy squats. Fine later in the day.
  static const List<String> _oddVariantTokens = [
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
  static const Set<String> _mainLiftEquipment = {
    'barbell', 'dumbbell', 'machine', 'cable', 'ez bar', 'trap bar',
    'smith machine',
  };

  static bool _isOddVariant(ExerciseModel e) {
    final n = ' ${e.name.toLowerCase()} ';
    return _oddVariantTokens.any(n.contains);
  }

  /// Whether [e] may open [muscle]'s work for the day (see
  /// [_mainLiftPatterns]).
  static bool _isMainLift(String muscle, ExerciseModel e) {
    final patterns = _mainLiftPatterns[muscle];
    if (patterns == null) return false;
    if (e.mechanics.trim().toLowerCase() != 'compound') return false;
    final pattern = movementPatternOf(e.name);
    if (!patterns.contains(pattern)) return false;
    if (_isOddVariant(e)) return false;
    final eq = e.equipmentRequired.trim().toLowerCase();
    return _mainLiftEquipment.contains(eq) ||
        (pattern == 'vertical_pull' && eq == 'bodyweight');
  }

  /// How suitable this equipment is for the player's level. Beginners are
  /// steered to machines/cables/dumbbells (guided path, no bar to drop);
  /// free barbell work grows in priority as the level rises.
  static const Map<String, double> _beginnerEquipScores = {
    'machine': 3.0, 'cable': 2.8, 'dumbbell': 2.6, 'bodyweight': 2.2,
    'bench': 2.0, 'ez bar': 1.8, 'bands': 1.5, 'barbell': 1.0,
    'exercise ball': 0.8, 'medicine ball': 0.8, 'kettle bells': 0.6,
  };
  static const Map<String, double> _intermediateEquipScores = {
    'barbell': 2.6, 'dumbbell': 2.6, 'machine': 2.4, 'cable': 2.4,
    'ez bar': 2.2, 'bodyweight': 2.0, 'trap bar': 1.8,
    'kettle bells': 1.4, 'bands': 1.2,
  };
  static const Map<String, double> _advancedEquipScores = {
    'barbell': 2.8, 'dumbbell': 2.6, 'cable': 2.3, 'machine': 2.2,
    'bodyweight': 2.0, 'trap bar': 2.0, 'ez bar': 2.0,
    'kettle bells': 1.6,
  };

  static double _equipmentScore(String equipment, String level) {
    final eq = equipment.trim().toLowerCase();
    switch (normalizeLevel(level)) {
      case 'beginner':
        return _beginnerEquipScores[eq] ?? 0.4;
      case 'intermediate':
        return _intermediateEquipScores[eq] ?? 0.8;
      default:
        return _advancedEquipScores[eq] ?? 1.0;
    }
  }

  /// Fitness score of [e] for a player at [level] with [goal] — higher is
  /// better. Deterministic (no seed here; jitter is added at pool build).
  static double scoreExercise(
    ExerciseModel e, {
    required String level,
    required String goal,
  }) {
    double s = _equipmentScore(e.equipmentRequired, level);
    final name = e.name.toLowerCase();
    final isCompound = e.mechanics.trim().toLowerCase() == 'compound';
    // Evidence tier (S/A/B/C): the dominant quality signal.
    s += _tierScore(e.name);
    // Big compound movers anchor the session.
    if (isCompound) s += 1.2;
    // Goal fit: muscle gain wants loadable implements (trackable overload);
    // fat loss wants big multi-joint calorie movers.
    if (goal == 'muscle_gain' &&
        _loadableEquipment.contains(e.equipmentRequired.trim().toLowerCase())) {
      s += 0.5;
    }
    if (goal == 'fat_loss' && isCompound) s += 0.5;
    // Strength wants heavy, loadable multi-joint lifts — a barbell most of
    // all — and gives little to isolation.
    if (goal == 'strength') {
      final eq = e.equipmentRequired.trim().toLowerCase();
      if (isCompound && _loadableEquipment.contains(eq)) s += 0.8;
      if (isCompound && (eq == 'barbell' || eq == 'trap bar')) s += 0.4;
      if (!isCompound) s -= 0.4;
    }
    // Power: multi-joint lifts that can be moved fast.
    if (goal == 'power' && isCompound) s += 0.5;
    // Complexity friction.
    final complexHits = _complexityTokens.where(name.contains).length;
    s -= complexHits * (normalizeLevel(level) == 'beginner' ? 1.2 : 0.5);
    return s;
  }

  /// Builds a muscle's candidate pool ranked by [scoreExercise], best first.
  /// A small seeded jitter varies picks BETWEEN players (and between plan
  /// rebuilds via the seed) without ever letting a clearly weaker exercise
  /// outrank a much better one.
  static List<ExerciseModel> _pool(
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
        e: scoreExercise(e, level: level, goal: goal) +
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
  static double _injurySafeScore(ExerciseModel e) {
    final eq = e.equipmentRequired.trim().toLowerCase();
    final n = e.name.toLowerCase();
    if (eq == 'machine' || eq == 'cable' || n.contains('smith')) return 1.0;
    if (n.contains('seated') || n.contains('supported')) return 0.4;
    if (eq == 'barbell' || eq == 'trap bar' || eq == 'safety bar') return -0.6;
    return 0.0;
  }

  /// The exercises an AI planner (Gemini) may choose from for this player:
  /// each muscle's pool after EVERY gate the rule engine applies — level
  /// ceiling, advanced-only types, beginner blocks, the body / age gate and
  /// the never-for-anyone list — best-ranked first, at most [perMuscle] per
  /// muscle, no name twice. Beginners get no Traps / Forearms, as in the
  /// rule engine. Each entry carries the catalog muscle it came from.
  static List<({ExerciseModel exercise, String muscle})> safeCandidates(
    Map<String, List<ExerciseModel>> catalog,
    String experienceLevel, {
    TrainingProfile profile = TrainingProfile.none,
    int perMuscle = 20,
  }) {
    final level = normalizeLevel(experienceLevel);
    final out = <({ExerciseModel exercise, String muscle})>[];
    final seen = <String>{};
    for (final muscle in catalog.keys) {
      if (level == 'beginner' && _weeklyOnceMuscles.contains(muscle)) {
        continue;
      }
      final pool = _pool(catalog, muscle, level,
          goal: profile.normalizedGoal,
          seed: profile.seed,
          highAdiposity: profile.isHighAdiposity,
          age: profile.age, avoid: profile);
      var taken = 0;
      for (final e in pool) {
        if (taken >= perMuscle) break;
        if (!seen.add(e.name.toLowerCase())) continue;
        out.add((exercise: e, muscle: muscle));
        taken++;
      }
    }
    return out;
  }

  static String _normalizeExpLevel(String raw) {
    final r = raw.trim().toLowerCase();
    if (r.startsWith('adv')) return 'Advanced';
    if (r.startsWith('int')) return 'Intermediate';
    if (r.startsWith('beg')) return 'Beginner';
    // Unknown/None -> treat as Beginner so it's usable for everyone.
    return 'Beginner';
  }

  static double _round2_5(double w) => (w / 2.5).round() * 2.5;

  /// A cautious first working weight (kg) for an exercise the player has
  /// never logged, from their body weight, level and sex — roughly what a
  /// ~10-rep set should start at, rounded to what the gym has. 0 for
  /// bodyweight moves and for anything this table doesn't know (the player
  /// picks). It is a starting point to adjust, not a test.
  ///
  /// Fractions are of body weight for a beginner man; per hand for
  /// dumbbells. Women ×0.65 upper body / ×0.8 lower body; intermediate ×1.3,
  /// advanced ×1.6. Unknown body weight: 75 kg (men) / 60 kg (women).
  static const Map<String, Map<String, double>> _startFractions = {
    'squat': {'barbell': 0.5, 'machine': 1.0, 'smith machine': 0.45},
    'hinge': {'barbell': 0.5, 'dumbbell': 0.2, 'trap bar': 0.6},
    'flat_press': {'barbell': 0.45, 'dumbbell': 0.15, 'machine': 0.4,
      'smith machine': 0.4},
    'incline_press': {'barbell': 0.35, 'dumbbell': 0.12, 'machine': 0.35,
      'smith machine': 0.35},
    'decline_press': {'barbell': 0.45, 'dumbbell': 0.15, 'machine': 0.4},
    'close_grip_press': {'barbell': 0.4, 'dumbbell': 0.13, 'machine': 0.35,
      'smith machine': 0.35, 'ez bar': 0.3},
    'straight_arm': {'cable': 0.15},
    'overhead_press': {'barbell': 0.3, 'dumbbell': 0.1, 'machine': 0.3},
    'vertical_pull': {'cable': 0.5, 'machine': 0.5},
    'row': {'cable': 0.45, 'machine': 0.45, 'barbell': 0.4,
      'dumbbell': 0.18},
    'curl': {'dumbbell': 0.06, 'barbell': 0.2, 'ez bar': 0.18,
      'cable': 0.15, 'machine': 0.15},
    'curl_neutral': {'dumbbell': 0.07, 'cable': 0.15},
    'tri_pushdown': {'cable': 0.2},
    'tri_overhead': {'dumbbell': 0.1, 'cable': 0.15},
    'tri_skull': {'ez bar': 0.15, 'barbell': 0.15, 'dumbbell': 0.06},
    'tri_extension': {'cable': 0.15, 'machine': 0.2, 'dumbbell': 0.06},
    'lateral_raise': {'dumbbell': 0.04, 'cable': 0.03, 'machine': 0.1},
    'front_raise': {'dumbbell': 0.05, 'cable': 0.05},
    'rear_delt': {'cable': 0.12, 'machine': 0.2, 'dumbbell': 0.04},
    'fly': {'dumbbell': 0.08, 'machine': 0.3, 'cable': 0.08},
    'leg_extension': {'machine': 0.35},
    'leg_curl': {'machine': 0.3},
    'calf': {'machine': 0.6, 'smith machine': 0.6, 'dumbbell': 0.15},
    'lunge': {'dumbbell': 0.1, 'barbell': 0.25},
    'glute_bridge': {'barbell': 0.5, 'machine': 0.6},
    'shrug': {'dumbbell': 0.25, 'barbell': 0.5},
    'pullover': {'dumbbell': 0.12, 'cable': 0.2},
  };

  static const Set<String> _lowerBodyPatterns = {
    'squat', 'hinge', 'leg_extension', 'leg_curl', 'calf', 'lunge',
    'glute_bridge',
  };

  static double _startingWeight(
    ExerciseModel ex,
    String level,
    TrainingProfile profile,
  ) {
    final eq = ex.equipmentRequired.trim().toLowerCase();
    if (eq.isEmpty || eq == 'bodyweight' || eq == 'none') return 0;
    final pattern = movementPatternOf(ex.name);
    final fraction = _startFractions[pattern]?[eq];
    if (fraction == null) return 0;
    final female = profile._isFemale;
    final body = profile.weight > 0 ? profile.weight : (female ? 60.0 : 75.0);
    final sexFactor = !female
        ? 1.0
        : (_lowerBodyPatterns.contains(pattern) ? 0.8 : 0.65);
    final levelFactor = switch (normalizeLevel(level)) {
      'advanced' => 1.6,
      'intermediate' => 1.3,
      _ => 1.0,
    };
    final kg = body * fraction * sexFactor * levelFactor;
    if (eq == 'dumbbell') {
      // Dumbbells go up in 1–2 kg steps: whole kilos, at least 2.
      return max(2, kg.round()).toDouble();
    }
    final rounded = _round2_5(kg);
    if (eq == 'barbell') return max(20.0, rounded); // the empty bar
    if (eq == 'ez bar') return max(10.0, rounded);
    return max(2.5, rounded);
  }

  /// The weight (kg) the plan would suggest for [ex] next time: one step up
  /// after a session that hit every target, the same weight otherwise, or a
  /// cautious first weight when it has never been logged. For screens that
  /// add a single exercise by hand (Quick Log).
  static double suggestedWeight(
    ExerciseModel ex, {
    required String level,
    TrainingProfile profile = TrainingProfile.none,
  }) =>
      _weightFor(ex, profile.history, true, level: level, profile: profile);

  /// What a condition does to [name]'s weight, or null when none applies
  /// (the usual double progression then):
  ///   back after an injury healed (TrainingProfile.isReturning) → 70 %;
  ///   back after a break (TrainingProfile.comingBack) → its factor;
  ///     (the lower of the two when both)
  ///   a muscle around a current injury → the same weight, no step up;
  ///   a new rep range ([reps] against the last session's [lastReps]) →
  ///     heavier for 4-6 after 8-12, lighter the other way.
  /// [factor] multiplies the last weight; [hold] = no step up.
  static ({double factor, bool hold})? _condition(
    String name,
    String muscle,
    TrainingProfile profile, {
    int lastReps = 0,
    String? reps,
  }) {
    var factor = 1.0;
    var hold = false;
    if (profile.isReturning(name)) {
      factor = 0.7;
      hold = true;
    }
    if (profile.comingBack) {
      factor = min(factor, profile.comebackFactor);
      hold = true;
    }
    if (profile.cautionMuscles.contains(muscle)) hold = true;
    final range = reps == null ? null : repRangeFactor(lastReps, reps);
    if (range != null) {
      factor *= range;
      hold = true;
    }
    return hold ? (factor: factor, hold: hold) : null;
  }

  /// [_progressiveWeight], with the conditions above ([_condition]).
  static double _weightFor(
    ExerciseModel ex,
    Map<String, double> history,
    bool focal, {
    required String level,
    required TrainingProfile profile,
    String? muscle,
    String? reps,
  }) {
    final last = profile.last[ex.name];
    final lastW = last != null && last.weight > 0 ? last.weight : 0.0;
    final before = lastW > 0 ? lastW : (history[ex.name] ?? 0);
    if (before <= 0) return _startingWeight(ex, level, profile);
    final c = _condition(ex.name, muscle ?? ex.targetMuscleGroup, profile,
        lastReps: last?.reps ?? 0, reps: reps);
    if (c == null) {
      return _progressiveWeight(ex, history, focal,
          level: level, profile: profile);
    }
    if (c.factor != 1.0) {
      return _roundForEquipment(ex.equipmentRequired, before * c.factor);
    }
    return lastW > 0 ? lastW : _round2_5(before);
  }

  /// The weight a session of the app's own plan pre-fills for an exercise
  /// last lifted at [lastWeight] × [lastReps] — when a condition applies
  /// ([_condition]: an injury, a break, a new rep range); null otherwise,
  /// and the session keeps its usual "one step up after a full session".
  static double? conditionWeight({
    required String name,
    required String muscle,
    required String equipment,
    required double lastWeight,
    required int lastReps,
    required String reps,
    required TrainingProfile profile,
  }) {
    if (lastWeight <= 0) return null;
    final c = _condition(name, muscle, profile, lastReps: lastReps, reps: reps);
    if (c == null) return null;
    return c.factor == 1.0
        ? lastWeight
        : _roundForEquipment(equipment, lastWeight * c.factor);
  }

  /// [kg] rounded the way [equipment] is loaded (as [_startingWeight] does).
  static double _roundForEquipment(String equipment, double kg) {
    final eq = equipment.trim().toLowerCase();
    if (eq == 'dumbbell' || eq == 'kettle bells') {
      return max(2, kg.round()).toDouble();
    }
    final rounded = _round2_5(kg);
    if (eq == 'barbell') return max(20.0, rounded);
    if (eq == 'ez bar') return max(10.0, rounded);
    return max(2.5, rounded);
  }

  /// One step up for [equipment], in kg: a stack 5, a dumbbell 2, a bar 2.5.
  static double _stepKgFor(String equipment) {
    final eq = equipment.trim().toLowerCase();
    if (eq == 'machine' || eq == 'cable' || eq == 'smith machine') return 5;
    if (eq == 'dumbbell' || eq == 'kettle bells') return 2;
    return 2.5;
  }

  /// Progressive-overload target weight from the player's history.
  /// - Last session known -> double progression: one step up (by the
  ///   equipment's own step) only when every set reached the top of the rep
  ///   range; otherwise the same weight, and the reps go up.
  /// - No history yet  -> a cautious starting weight ([_startingWeight]).
  /// - Focal/compound  -> last best + one increment (a weight to beat).
  /// - Accessory       -> last best (maintain), reps drive the overload.
  static double _progressiveWeight(
    ExerciseModel ex,
    Map<String, double> history,
    bool focal, {
    String level = 'beginner',
    TrainingProfile profile = TrainingProfile.none,
  }) {
    final last = profile.last[ex.name];
    if (last != null && last.weight > 0) {
      return last.reached
          ? last.weight + _stepKgFor(ex.equipmentRequired)
          : last.weight;
    }
    final pr = history[ex.name] ?? 0;
    if (pr <= 0) return _startingWeight(ex, level, profile);
    return focal ? _round2_5(pr + 2.5) : _round2_5(pr);
  }

  /// Reps to keep in reserve on a working set ("leave 2 in the tank").
  ///
  /// Multi-joint lifts keep more — they tire the whole body and form goes
  /// first — and a beginner keeps more than an advanced lifter, whose sense
  /// of how many reps are left is also more reliable. Nothing is programmed
  /// to failure: going to failure on every set is not better for growth than
  /// stopping close to it, and the fatigue costs the rest of the session.
  ///
  /// The goal ([TrainingProfile.normalizedGoal]) moves it:
  ///   muscle_gain, recomp  the table above — close enough to grow;
  ///   fat_loss             one more on multi-joint lifts: in a calorie
  ///                        deficit recovery is short, and the big lifts are
  ///                        there to keep the muscle, which they do without
  ///                        grinding (isolation stays as it is);
  ///   maintain             one more on everything: holding what you have
  ///                        doesn't need sets that close to the limit;
  ///   strength             the table above;
  ///   power                two more on multi-joint lifts, one on isolation —
  ///                        speed, never a grind.
  /// Short recovery (see [TrainingProfile.lowRecovery]) keeps one more.
  static int targetRirFor(
    String level, {
    required bool isolation,
    String goal = 'recomp',
    bool lowRecovery = false,
  }) {
    final base = switch (normalizeLevel(level)) {
      'advanced' || 'intermediate' => isolation ? 1 : 2,
      _ => isolation ? 2 : 3,
    };
    final forGoal = switch (goal) {
      'fat_loss' => isolation ? 0 : 1,
      'maintain' => 1,
      // Speed work is never ground out: well short of the limit.
      'power' => isolation ? 1 : 2,
      // Strength: the heavy lifts at the table's distance from failure —
      // a missed heavy rep teaches nothing and risks the most.
      _ => 0,
    };
    return (base + forGoal + (lowRecovery ? 1 : 0)).clamp(1, 4);
  }

  /// Exercises a coach has reviewed as a strong power choice that [level]
  /// may do safely, with their catalog muscle — seeded order per player.
  static List<(ExerciseModel, String)> _powerPool(
    Map<String, List<ExerciseModel>> catalog,
    String level,
    TrainingProfile profile,
  ) {
    final out = <(ExerciseModel, String)>[];
    for (final g in catalog.entries) {
      for (final e in g.value) {
        final m = profile.meta[e.name];
        if (m == null || (m.goalFit['power'] ?? 0) < 2) continue;
        if (!_passesSafetyGate(e, level)) continue;
        if (!_passesLevelGates(e, level, m)) continue;
        if (!_passesPhysicalSafetyGate(e,
            highAdiposity: profile.isHighAdiposity, age: profile.age)) {
          continue;
        }
        if (!profile.allows(e)) continue;
        out.add((e, g.key));
      }
    }
    if (profile.seed != 0) out.shuffle(Random(profile.seed));
    return out;
  }

  static RoutineExercise _toRoutineExercise(
    ExerciseModel ex,
    String level,
    String goal, {
    required bool focal,
    String? muscle,
    Map<String, double> history = const {},
    bool focus = false,
    TrainingProfile profile = TrainingProfile.none,
    bool heavy = false,
  }) {
    // A strength block (see generate): the main lift goes heavy — the
    // strength goal's reps, rest and reps in reserve.
    final g = heavy && focal ? 'strength' : goal;
    final baseSets = focal ? _focalSets(level) : _normalSets(level);
    final isolation = ex.mechanics.trim().toLowerCase() != 'compound';
    // A focus muscle (the player wants it to grow) gets one more set; the
    // cycle review's volume step adds one to the main exercise or takes one
    // from the assistance work.
    var sets = focus ? min(baseSets + 1, 5) : baseSets;
    if (profile.volumeStep > 0 && focal) sets = min(sets + 1, 5);
    if (profile.volumeStep < 0 && !focal) sets = max(2, sets - 1);
    // A muscle around a current injury: one set fewer and one more rep in
    // reserve (its weight holds — see _weightFor).
    final caution =
        profile.cautionMuscles.contains(muscle ?? ex.targetMuscleGroup);
    if (caution) sets = max(2, sets - 1);
    // Back after a break: fewer sets and more in reserve for two weeks.
    if (profile.comebackSetDrop > 0) {
      sets = max(2, sets - profile.comebackSetDrop);
    }
    final rir = targetRirFor(level,
            isolation: isolation, goal: g, lowRecovery: profile.lowRecovery) +
        (caution ? 1 : 0) +
        profile.comebackRirPlus;
    final reps = _reps(level, g, focal, isolation: isolation);
    return RoutineExercise(
      name: ex.name,
      sets: sets,
      reps: reps,
      restTime: _rest(level, g, focal),
      muscleGroup: muscle ?? ex.targetMuscleGroup,
      weight: _weightFor(ex, history, focal,
          level: level, profile: profile, muscle: muscle, reps: reps),
      targetRir: min(4, rir),
    );
  }

  /// [RoutineExercise.note] of the rehab exercise [withRehab] puts first.
  static const rehabNote = 'rehab';

  /// Library name without the scraped suffix, lower case — how
  /// TrainingProfile.rehabNames are written.
  static String _plainName(String name) {
    final n = name.toLowerCase().trim();
    const suffix = ' video exercise guide';
    return n.endsWith(suffix) ? n.substring(0, n.length - suffix.length) : n;
  }

  /// The rehab / mobility exercise for this player's injury: the first of
  /// TrainingProfile.rehabNames in the library that they can do where they
  /// train and haven't taken out of their plan. Null when there is none.
  static (ExerciseModel, String)? rehabPick(
    Map<String, List<ExerciseModel>> catalog,
    TrainingProfile profile,
  ) {
    for (final wanted in profile.rehabNames) {
      for (final g in catalog.entries) {
        for (final e in g.value) {
          if (_plainName(e.name) != wanted) continue;
          if (!profile.allows(e)) continue;
          return (e, g.key);
        }
      }
    }
    return null;
  }

  /// Every routine that trains a muscle around a current injury opens with
  /// a gentle rehab exercise (2 × 12-15, light, short rest) — once, and only
  /// when the library has one this player can do. Applied where the plan is
  /// read (overlayPlanRoutines), so it reaches the rule engine's plan, a
  /// cached AI plan and the player's own edits alike; nothing is saved.
  static Map<String, RoutineModel> withRehab(
    Map<String, RoutineModel> routines, {
    required Map<String, List<ExerciseModel>> catalog,
    required TrainingProfile profile,
  }) {
    if (profile.cautionMuscles.isEmpty || profile.rehabNames.isEmpty) {
      return routines;
    }
    final pick = rehabPick(catalog, profile);
    if (pick == null) return routines;
    final (ex, muscle) = pick;
    final eq = ex.equipmentRequired.trim().toLowerCase();
    final loaded = eq == 'machine' || eq == 'cable';
    final rehab = RoutineExercise(
      name: ex.name,
      sets: 2,
      reps: '12-15',
      restTime: 45,
      muscleGroup: muscle,
      // Bodyweight or a band: no number. A stack or a cable: the lightest
      // sensible start.
      weight: loaded ? _startingWeight(ex, 'beginner', profile) : 0,
      targetRir: 4,
      note: rehabNote,
    );
    return {
      for (final e in routines.entries)
        e.key: _needsRehab(e.value, profile, ex.name)
            ? e.value.copyWith(exercises: [rehab, ...e.value.exercises])
            : e.value,
    };
  }

  static bool _needsRehab(
      RoutineModel r, TrainingProfile profile, String rehabName) {
    if (r.exercises.isEmpty) return false;
    if (r.exercises.any((x) => x.name == rehabName || x.note == rehabNote)) {
      return false;
    }
    return r.exercises
        .any((x) => profile.cautionMuscles.contains(x.muscleGroup ?? ''));
  }

  /// Builds a few level-aware routine options for a SINGLE muscle group, drawn
  /// from the Firebase catalog. Used by Quick Log so manual logging respects the
  /// player's level instead of showing the static (level-less) catalog.
  static List<RoutineModel> buildMuscleOptions(
    String muscle,
    String experienceLevel,
    Map<String, List<ExerciseModel>> catalog, {
    int variants = 3,
    int perRoutine = 5,
    TrainingProfile profile = TrainingProfile.none,
  }) {
    final level = normalizeLevel(experienceLevel);
    final goal = profile.normalizedGoal;
    final pool = _pool(catalog, muscle, level,
        goal: goal,
        seed: profile.seed,
        highAdiposity: profile.isHighAdiposity,
        age: profile.age, avoid: profile);
    if (pool.isEmpty) return const [];

    final maxVariants = (pool.length / perRoutine).floor().clamp(1, variants);
    final out = <RoutineModel>[];
    for (int v = 0; v < maxVariants; v++) {
      final start = (v * perRoutine) % pool.length;
      final picks = <ExerciseModel>[];
      for (int k = 0; k < perRoutine && k < pool.length; k++) {
        picks.add(pool[(start + k) % pool.length]);
      }
      final exercises = <RoutineExercise>[];
      for (int k = 0; k < picks.length; k++) {
        exercises.add(_toRoutineExercise(picks[k], level, goal,
            focal: k == 0,
            muscle: muscle,
            history: profile.history,
            profile: profile));
      }
      out.add(RoutineModel(
        id: 'ql_${level}_${muscle.toLowerCase()}_$v',
        category: muscle,
        routineName: '${_levelLabel(level)} $muscle ${v + 1}',
        description: 'Level-matched $muscle routine.',
        exercises: exercises,
      ));
    }
    return out;
  }

  // Exercise types treated as "cardio/conditioning" for the Cardio category.
  static const Set<String> _cardioTypes = {
    'cardio',
    'conditioning',
    'plyometrics',
    'high intensity interval training',
    'hiit',
  };

  /// Level-filters an arbitrary exercise list (used for pseudo-categories like
  /// Glutes/Cardio that aren't their own Firebase MuscleGroup). Strength pools
  /// ([compoundFirst] = true) are score-ranked like [_pool]; cardio pools keep
  /// a seeded shuffle (variety matters more than ranking there).
  static List<ExerciseModel> _filterByLevel(
    List<ExerciseModel> source,
    String level, {
    String goal = 'recomp',
    int seed = 0,
    bool compoundFirst = true,
    bool highAdiposity = false,
    int age = 0,
    TrainingProfile avoid = TrainingProfile.none,
  }) {
    final allowed = _allowedExperienceLevels(level).toSet();
    final filtered = source
        .where((e) => allowed.contains(_normalizeExpLevel(e.experienceLevel)))
        .where((e) => !_isAvoidTier(e))
        .where((e) => _passesSafetyGate(e, level))
        // A reviewed exercise is gated by its review further down.
        .where((e) =>
            avoid.meta.containsKey(e.name) || _passesBeginnerGate(e, level))
        .where((e) =>
            _passesPhysicalSafetyGate(e, highAdiposity: highAdiposity, age: age))
        .where(avoid.allows)
        .toList();
    if (!compoundFirst) {
      if (seed != 0) filtered.shuffle(Random(seed));
      return filtered;
    }
    final strength = filtered
        .where((e) =>
            !_auxiliaryTypes.contains(e.exerciseType.trim().toLowerCase()))
        .where((e) => _passesLevelGates(e, level, avoid.meta[e.name]))
        .toList();
    final rnd = seed != 0 ? Random(seed) : null;
    final scored = <ExerciseModel, double>{
      for (final e in strength)
        e: scoreExercise(e, level: level, goal: goal) +
            (rnd == null ? 0.0 : rnd.nextDouble() * 1.5) +
            _reviewedGoalFit(avoid.meta[e.name], goal),
    };
    strength.sort((a, b) => scored[b]!.compareTo(scored[a]!));
    return strength;
  }

  /// Generic routine-option builder from a ready exercise pool.
  static List<RoutineModel> _optionsFromPool(
    List<ExerciseModel> pool, {
    required String label,
    required String level,
    required String goal,
    required String idPrefix,
    int variants = 3,
    int perRoutine = 5,
    String? repsOverride,
    int? restOverride,
    int? setsOverride,
    Map<String, double> history = const {},
    TrainingProfile profile = TrainingProfile.none,
  }) {
    if (pool.isEmpty) return const [];
    final maxVariants = (pool.length / perRoutine).floor().clamp(1, variants);
    final out = <RoutineModel>[];
    for (int v = 0; v < maxVariants; v++) {
      final start = (v * perRoutine) % pool.length;
      final picks = <ExerciseModel>[];
      for (int k = 0; k < perRoutine && k < pool.length; k++) {
        picks.add(pool[(start + k) % pool.length]);
      }
      final exercises = <RoutineExercise>[];
      for (int k = 0; k < picks.length; k++) {
        if (repsOverride != null) {
          exercises.add(RoutineExercise(
            name: picks[k].name,
            sets: setsOverride ?? 3,
            reps: repsOverride,
            restTime: restOverride ?? 45,
            muscleGroup: label,
            weight: 0,
          ));
        } else {
          exercises.add(_toRoutineExercise(picks[k], level, goal,
              focal: k == 0,
              muscle: label,
              history: history,
              profile: profile));
        }
      }
      out.add(RoutineModel(
        id: '${idPrefix}_$v',
        category: label,
        routineName: '${_levelLabel(level)} $label ${v + 1}',
        description: 'Personalized $label routine.',
        exercises: exercises,
      ));
    }
    return out;
  }

  /// Level + goal + seed aware options for ANY Quick-Log category, including the
  /// pseudo-categories that aren't their own Firebase MuscleGroup:
  /// Glutes (drawn from Legs), Cardio (conditioning/plyo), Full Body Fat Loss.
  /// Returns [] only when nothing suitable exists (caller may fall back).
  static List<RoutineModel> buildCategoryOptions(
    String category,
    String experienceLevel,
    Map<String, List<ExerciseModel>> catalog, {
    int variants = 3,
    int perRoutine = 5,
    TrainingProfile profile = TrainingProfile.none,
  }) {
    final level = normalizeLevel(experienceLevel);
    final goal = profile.normalizedGoal;
    final seed = profile.seed;

    switch (category) {
      case 'Glutes':
        final legs = catalog['Legs'] ?? const <ExerciseModel>[];
        final glutes = legs
            .where((e) => e.targetMuscleGroup.toLowerCase().contains('glute'))
            .toList();
        return _optionsFromPool(
          _filterByLevel(glutes, level,
              goal: goal,
              seed: seed,
              highAdiposity: profile.isHighAdiposity,
              age: profile.age, avoid: profile),
          label: 'Glutes',
          level: level,
          goal: goal,
          idPrefix: 'ql_${level}_glutes',
          variants: variants,
          perRoutine: perRoutine,
          history: profile.history,
          profile: profile,
        );
      case 'Cardio':
        final all = <ExerciseModel>[];
        for (final list in catalog.values) {
          all.addAll(list);
        }
        final cardio = all
            .where((e) => _cardioTypes.contains(e.exerciseType.toLowerCase()))
            .toList();
        return _optionsFromPool(
          _filterByLevel(cardio, level,
              seed: seed,
              compoundFirst: false,
              highAdiposity: profile.isHighAdiposity,
              age: profile.age, avoid: profile),
          label: 'Cardio',
          level: level,
          goal: goal,
          idPrefix: 'ql_${level}_cardio',
          variants: variants,
          perRoutine: perRoutine,
          repsOverride: '30-45 sec',
          restOverride: 30,
          setsOverride: 3,
        );
      case 'Full Body Fat Loss':
        return _fullBodyOptions(catalog, level, seed,
            variants: variants,
            history: profile.history,
            highAdiposity: profile.isHighAdiposity,
            age: profile.age, avoid: profile);
      default:
        if (catalog.containsKey(category)) {
          return buildMuscleOptions(
            category,
            experienceLevel,
            catalog,
            variants: variants,
            perRoutine: perRoutine,
            profile: profile,
          );
        }
        return const [];
    }
  }

  /// A personalized full-body fat-loss circuit (one move per major muscle).
  static List<RoutineModel> _fullBodyOptions(
    Map<String, List<ExerciseModel>> catalog,
    String level,
    int seed, {
    int variants = 2,
    Map<String, double> history = const {},
    bool highAdiposity = false,
    int age = 0,
    TrainingProfile avoid = TrainingProfile.none,
  }) {
    const groups = [
      'Legs',
      'Chest',
      'Back',
      'Shoulders',
      'Biceps',
      'Triceps',
      'Abs',
    ];
    final out = <RoutineModel>[];
    for (int v = 0; v < variants; v++) {
      final used = <String>{};
      final exercises = <RoutineExercise>[];
      for (final mg in groups) {
        final pool = _pool(catalog, mg, level,
            goal: 'fat_loss',
            seed: seed == 0 ? 0 : seed + v,
            highAdiposity: highAdiposity,
            age: age,
            avoid: avoid);
        if (pool.isEmpty) continue;
        final pick = pool.firstWhere(
          (e) => !used.contains(e.name),
          orElse: () => pool.first,
        );
        used.add(pick.name);
        // Fat-loss style reps/rest regardless of the player's stated goal.
        exercises.add(_toRoutineExercise(pick, level, 'fat_loss',
            focal: false, muscle: mg, history: history, profile: avoid));
      }
      if (exercises.isEmpty) continue;
      out.add(RoutineModel(
        id: 'ql_${level}_fullbody_$v',
        category: 'Full Body Fat Loss',
        routineName: '${_levelLabel(level)} Full Body ${v + 1}',
        description: 'Full-body fat-loss circuit.',
        exercises: exercises,
      ));
    }
    return out;
  }

  /// Default muscles for a custom day the player left empty.
  static const List<String> _customFallbackMuscles = [
    'Chest',
    'Back',
    'Legs',
    'Shoulders',
    'Biceps',
    'Triceps',
  ];

  /// Generates the full plan.
  ///
  /// For the "custom" split, [customDayMuscles] maps a weekday code (MON..SUN)
  /// to the muscle groups the player chose for that day; those drive each day
  /// directly (level-filtered) instead of the preset split mapping.
  static WorkoutPlanResult generate({
    required String experienceLevel,
    required int daysPerWeek,
    required String splitType,
    required List<String> trainingDays,
    required Map<String, List<ExerciseModel>> exerciseCatalog,
    required DateTime startDate,
    Map<String, List<String>> customDayMuscles = const {},
    TrainingProfile profile = TrainingProfile.none,
    int sessionMinutes = 0,
    List<String> focusMuscles = const [],
    int block = 0,
  }) {
    if (exerciseCatalog.isEmpty || trainingDays.isEmpty) {
      return WorkoutPlanResult.empty;
    }

    final level = normalizeLevel(experienceLevel);
    final goal = profile.normalizedGoal;
    final seed = profile.seed;
    final history = profile.history;
    final isCustom = splitType == 'custom';
    // The two splits whose days were rebuilt (see _categoryMapping) get their
    // own routine ids, so an edit a player saved on the OLD day — an Upper
    // day, say — is not laid over the new day in that slot (a Push day).
    // The old edits stay stored, unused; nothing is deleted.
    final layoutTag = splitType == 'ppl_ul' ||
            (splitType == 'advanced' && daysPerWeek >= 7)
        ? 'v2_'
        : '';

    // Build the ordered category list, looped/trimmed to the training-day count.
    var mapping = _categoryMapping(daysPerWeek, splitType);
    while (mapping.length < trainingDays.length) {
      mapping = [...mapping, ..._categoryMapping(daysPerWeek, splitType)];
    }
    mapping = mapping.take(trainingDays.length).toList();

    // The day's exercise count: the level's usual, or fewer when the
    // player's session is short.
    final fullTarget = sessionMinutes > 0
        ? min(_dayTarget(level),
            exercisesForMinutes(sessionMinutes, level, goal))
        : _dayTarget(level);
    // Short recovery: one exercise fewer a day, never under three.
    final target =
        profile.lowRecovery ? max(3, fullTarget - 1) : fullTarget;
    final cap = _perMuscleCap(level);
    // Over the months (intermediate and advanced; a beginner keeps the same
    // lifts and the same ranges — steady progress is the whole point then):
    //  * for muscle gain and recomp the blocks take turns — a muscle block,
    //    then a strength block where each muscle's main lift goes heavy
    //    (4-6 reps, longer rest), then a muscle block again;
    //  * every third block the main lift moves to the next of its best
    //    variants (bar bench → the next press, and back after three turns),
    //    so the same joints don't take the same lift for a year.
    final longTerm = level != 'beginner';
    final heavyBlock = longTerm &&
        (goal == 'muscle_gain' || goal == 'recomp') &&
        block.isOdd;
    final mainTurn = longTerm ? block ~/ mainLiftBlocks : 0;
    final used = <String>{}; // exercise names already placed this week (dedupe)
    final coveredMuscles = <String>{};
    final routines = <String, RoutineModel>{};

    // Holds, per generated routine id, the mutable exercise list (so the
    // gap-fill pass can append to the right day later).
    final routineExercises = <String, List<RoutineExercise>>{};
    final List<WorkoutDay> plan = [];
    final List<String> trainingRoutineIds = []; // training days, in order
    // Per generated routine id, the muscles its day is built from (so the
    // gap-fill can put a missing muscle on a day that belongs to it).
    final routineMuscles = <String, List<String>>{};

    // Weekly-once muscles (Traps, Forearms): pick the ONE day each is
    // trained — the first day of the split that names it, and a different
    // day for each when the split allows. Not for beginners (they skip
    // Traps and Forearms), and not for custom: those days are the player's
    // own and keep every muscle they chose.
    final beginner = level == 'beginner';
    final weeklyHost = <String, int>{};
    // Exercises each muscle has had so far this week (preset splits), so the
    // smaller muscles take turns across the days.
    final weekCounts = <String, int>{};
    if (!isCustom && !beginner) {
      final taken = <int>{};
      for (final mg in _weeklyOnceMuscles) {
        final candidates = <int>[
          for (int d = 0; d < mapping.length; d++)
            if (_musclesForCategories(mapping[d]).contains(mg)) d,
        ];
        if (candidates.isEmpty) continue; // the gap-fill places it
        final free = candidates.where((d) => !taken.contains(d));
        final host = free.isNotEmpty ? free.first : candidates.first;
        weeklyHost[mg] = host;
        taken.add(host);
      }
    }

    // Beginners (preset splits): repeat the lifts so progress is visible.
    //  * anchors — a big muscle's main lift, reused every time that muscle
    //    is trained this week;
    //  * abPicks — what an A day (or a B day) of a recurring day chose for
    //    each muscle, reused on the next A (or B) day.
    final repeatLifts = beginner && !isCustom;
    // Exercise name → compound movement? (for the day's training order).
    final compound = <String, bool>{};
    final anchors = <String, ExerciseModel>{};
    final abPicks = <String, List<ExerciseModel>>{};
    final daySeen = <String, int>{};

    int dayCount = 0;
    for (int i = 0; i < 7; i++) {
      final date = startDate.add(Duration(days: i));
      final dayName = _weekdayName(date.weekday);

      if (trainingDays.contains(dayName) && dayCount < mapping.length) {
        // Resolve this day's ordered muscle list (no duplicates) + display
        // categories. Custom days come straight from the player's choices.
        final List<String> cats;
        final muscles = <String>[];
        if (isCustom) {
          final chosen = customDayMuscles[dayName];
          final dayMuscles = (chosen == null || chosen.isEmpty)
              ? _customFallbackMuscles
              : chosen;
          for (final mg in dayMuscles) {
            if (!muscles.contains(mg)) muscles.add(mg);
          }
          cats = List<String>.from(muscles);
        } else {
          cats = mapping[dayCount];
          muscles.addAll(_musclesForCategories(cats));
        }
        final title = isCustom
            ? _titleForCustom(muscles)
            : _titleForCategories(cats);

        // The weekly-once muscles trained on THIS day; one hosted on
        // another day sits this one out.
        final weeklyToday = <String>{
          for (final e in weeklyHost.entries)
            if (e.value == dayCount) e.key,
        };
        final active = isCustom
            ? muscles.length
            : muscles
                .where((mg) =>
                    !_weeklyOnceMuscles.contains(mg) ||
                    weeklyToday.contains(mg))
                .length;
        final nMuscles = active == 0 ? 1 : active;
        // Focused days (1-2 muscles) may exceed the broad-day per-muscle cap,
        // but stay inside the evidence-based per-session ceiling for one
        // muscle (4-5 exercises) — more than that is junk volume.
        final effCap = nMuscles == 1
            ? _singleMuscleCap(level)
            : (nMuscles == 2 ? max(cap, 4) : cap);

        final counts = isCustom
            ? _allocateCustomDay(muscles, target: target, effCap: effCap)
            : _allocateDay(muscles,
                target: target,
                effCap: effCap,
                weeklyToday: weeklyToday,
                beginner: beginner,
                weekCounts: weekCounts,
                focus: focusMuscles);

        // Which turn of this kind of day it is: 1st, 3rd… = A, 2nd, 4th… = B.
        final daySig = muscles.join('+');
        final turn = daySeen[daySig] ?? 0;
        daySeen[daySig] = turn + 1;
        final abVariant = turn.isEven ? 'A' : 'B';

        final exercises = <RoutineExercise>[];
        // Movement patterns already placed today: never program two
        // near-identical movements in one session (e.g. two flat presses) —
        // variety of stimulus, not repetition.
        final dayPatterns = <String>{};
        for (int m = 0; m < muscles.length; m++) {
          final mg = muscles[m];
          final count = counts[m];
          if (count <= 0) continue; // no slot today (see _allocateDay)
          // A weekly-once muscle is an add-on at the end of the day, not the
          // day's anchor: normal sets, like the gap-fill's.
          final weeklyOnly = !isCustom && _weeklyOnceMuscles.contains(mg);
          final pool = _pool(exerciseCatalog, mg, level,
              goal: goal,
              seed: seed,
              highAdiposity: profile.isHighAdiposity,
              age: profile.age, avoid: profile);
          if (pool.isEmpty) continue;

          final chosen = <ExerciseModel>[];
          // Beginners: start from what this day chose last time (A or B),
          // or at least the muscle's main lift of the week.
          final abKey = '$daySig|$abVariant|$mg';
          if (repeatLifts) {
            for (final e in abPicks[abKey] ?? const <ExerciseModel>[]) {
              if (chosen.length >= count) break;
              chosen.add(e);
              dayPatterns.add(movementPatternOf(e.name));
            }
            final anchor = anchors[mg];
            if (chosen.isEmpty && anchor != null) {
              chosen.add(anchor);
              dayPatterns.add(movementPatternOf(anchor.name));
            }
          }

          void fillFrom(List<ExerciseModel> source, int upTo) {
            // Pass 1: unused this week AND a movement pattern new to today.
            for (final e in source) {
              if (chosen.length >= upTo) break;
              if (used.contains(e.name) || chosen.contains(e)) continue;
              final p = movementPatternOf(e.name);
              if (dayPatterns.contains(p)) continue;
              chosen.add(e);
              dayPatterns.add(p);
            }
            // Pass 2: relax the pattern rule (muscle pool too thin).
            for (final e in source) {
              if (chosen.length >= upTo) break;
              if (used.contains(e.name) || chosen.contains(e)) continue;
              chosen.add(e);
              dayPatterns.add(movementPatternOf(e.name));
            }
            // Pass 3: relax the weekly-dedupe rule as a last resort.
            for (final e in source) {
              if (chosen.length >= upTo) break;
              if (!chosen.contains(e)) chosen.add(e);
            }
          }

          // The muscle's main lift comes from its steady pool, so it stays
          // the same across training blocks; the rest come from a pool
          // reshuffled each block (every 5 weeks), so the accessory work
          // changes while the main lifts keep progressing.
          //
          // For Chest / Back / Shoulders / Legs the main lift must BE one (see
          // _mainLiftPatterns): a standard press, pull, overhead press or
          // squat — never a fly, a calf raise or an odd variant. The plain
          // fill after it is the fallback for when none is left (all
          // excluded, or missing from the gym's catalog).
          if (chosen.isEmpty &&
              !weeklyOnly &&
              _mainLiftPatterns.containsKey(mg)) {
            final mains = [for (final e in pool) if (_isMainLift(mg, e)) e];
            final int turn = mains.isEmpty
                ? 0
                : (mainTurn % (mains.length < 3 ? mains.length : 3)).toInt();
            fillFrom([...mains.skip(turn), ...mains.take(turn)],
                min(1, count));
          }
          fillFrom(pool, min(1, count));
          final accessories = block <= 0
              ? pool
              : _pool(exerciseCatalog, mg, level,
                  goal: goal,
                  seed: (seed == 0 ? 1 : seed) ^ (block * 0x2545F491),
                  highAdiposity: profile.isHighAdiposity,
                  age: profile.age,
                  avoid: profile);

          // Adds ONE exercise of [patterns] unless the muscle has one
          // today — a standard variant when there is one.
          void ensurePattern(Set<String> patterns) {
            if (chosen.length >= count) return;
            if (chosen.any((e) => patterns.contains(movementPatternOf(e.name)))) {
              return;
            }
            final fits = [
              for (final e in accessories)
                if (patterns.contains(movementPatternOf(e.name))) e,
            ];
            if (fits.isEmpty) return;
            final standard = [
              for (final e in fits)
                if (!_isOddVariant(e)) e,
            ];
            fillFrom(standard.isNotEmpty ? standard : fits, chosen.length + 1);
          }

          // A balanced muscle, not three of the same thing: with three or
          // more chest exercises one is a fly (it is trained last — see
          // _orderDay); with two or more back exercises there is a pull
          // from above AND a row. Before this, a chest day was three
          // presses and a back day three rows with no pull down.
          if (mg == 'Chest' && count >= 3) ensurePattern(const {'fly'});
          if (mg == 'Back' && count >= 2) {
            ensurePattern(const {'vertical_pull'});
            ensurePattern(const {'row'});
          }
          fillFrom(accessories, count);
          for (int k = 0; k < chosen.length; k++) {
            used.add(chosen[k].name);
            compound[chosen[k].name] =
                chosen[k].mechanics.trim().toLowerCase() == 'compound';
            exercises.add(
              _toRoutineExercise(chosen[k], level, goal,
                  focal: k == 0 && !weeklyOnly,
                  muscle: mg,
                  history: history,
                  focus: focusMuscles.contains(mg),
                  profile: profile,
                  heavy: heavyBlock),
            );
          }
          if (chosen.isNotEmpty) coveredMuscles.add(mg);
          weekCounts[mg] = (weekCounts[mg] ?? 0) + chosen.length;
          if (repeatLifts && chosen.isNotEmpty) {
            abPicks.putIfAbsent(abKey, () => List.of(chosen));
            if (_bigMuscles.contains(mg)) {
              anchors.putIfAbsent(mg, () => chosen.first);
            }
          }
        }

        final routineId =
            'gen_${level}_$layoutTag${dayCount}_${dayName.toLowerCase()}';
        routineExercises[routineId] = exercises;
        routineMuscles[routineId] = muscles;
        trainingRoutineIds.add(routineId);

        plan.add(WorkoutDay(
          dayName: dayName,
          date: date.day.toString(),
          fullDate: date.toIso8601String().split('T')[0],
          title: title,
          categories: cats,
          assignedRoutineId: routineId,
          assignedRoutineName: title,
        ));
        dayCount++;
      } else {
        plan.add(WorkoutDay(
          dayName: dayName,
          date: date.day.toString(),
          fullDate: date.toIso8601String().split('T')[0],
          title: 'Rest Day',
          categories: const [],
          isRest: true,
        ));
      }
    }

    // ── Gap-fill: guarantee every muscle group is trained at least once. ──
    // Skipped for custom: there we respect exactly the muscles the player chose.
    if (!isCustom && trainingRoutineIds.isNotEmpty) {
      List<String> daysWhere(bool Function(List<String> muscles) test) => [
            for (final id in trainingRoutineIds)
              if (test(routineMuscles[id] ?? const <String>[])) id,
          ];
      for (final mg in allMuscles) {
        if (coveredMuscles.contains(mg)) continue;
        final weeklyOnce = _weeklyOnceMuscles.contains(mg);
        if (weeklyOnce && beginner) continue; // beginners skip them
        final pool = _pool(exerciseCatalog, mg, level,
            goal: goal,
            seed: seed,
            highAdiposity: profile.isHighAdiposity,
            age: profile.age, avoid: profile);
        if (pool.isEmpty) continue;
        final pick = pool.firstWhere(
          (e) => !used.contains(e.name),
          orElse: () => pool.first,
        );
        // The day it lands on: one whose split already trains this muscle,
        // else (Traps / Forearms) one that trains a neighbour of it, else
        // any — and of those, the day with the fewest exercises so far.
        var hosts = daysWhere((ms) => ms.contains(mg));
        final related = _relatedMuscles[mg];
        if (hosts.isEmpty && related != null) {
          hosts = daysWhere((ms) => ms.any(related.contains));
        }
        if (hosts.isEmpty) hosts = trainingRoutineIds;
        // Room: a main muscle may take a day ONE past its count; Traps and
        // Forearms only go where the day still has a free slot. No room
        // anywhere → skipped (it is still worked by the bigger lifts).
        final ceiling = weeklyOnce ? target - 1 : target;
        hosts = [
          for (final h in hosts)
            if (routineExercises[h]!.length <= ceiling) h,
        ];
        if (hosts.isEmpty) continue;
        var id = hosts.first;
        for (final h in hosts) {
          if (routineExercises[h]!.length < routineExercises[id]!.length) {
            id = h;
          }
        }
        used.add(pick.name);
        compound[pick.name] = pick.mechanics.trim().toLowerCase() == 'compound';
        routineExercises[id]!.add(_toRoutineExercise(pick, level, goal,
            focal: false, muscle: mg, history: history, profile: profile));
        coveredMuscles.add(mg);
      }
    }

    // Power goal: each day opens with one explosive exercise for a muscle
    // it trains — only ones a coach has reviewed as a strong power choice,
    // that pass every safety gate, and never for a beginner. None reviewed
    // yet → no extra exercise; the main lifts still go fast and short.
    final powerPool = goal == 'power' && level != 'beginner'
        ? _powerPool(exerciseCatalog, level, profile)
        : const <(ExerciseModel, String)>[];
    final powerUsed = <String>{};
    final materialized = <String>{};

    // Materialize routines now that exercise lists are final.
    for (int d = 0; d < plan.length; d++) {
      final wd = plan[d];
      final id = wd.assignedRoutineId;
      if (id == null) continue;
      // A routine shared by two days is built once.
      if (!materialized.add(id)) continue;
      var exercises = _orderDay(routineExercises[id] ?? const [], compound);
      if (powerPool.isNotEmpty && exercises.isNotEmpty) {
        final dayMuscles = <String>{
          for (final c in wd.categories)
            ..._categoryMuscleKeys(c, exerciseCatalog),
        };
        (ExerciseModel, String)? pick;
        for (final p in powerPool) {
          if (!dayMuscles.contains(p.$2)) continue;
          if (exercises.any((x) => x.name == p.$1.name)) continue;
          if (pick == null || !powerUsed.contains(p.$1.name)) {
            pick = p;
            if (!powerUsed.contains(p.$1.name)) break;
          }
        }
        if (pick != null) {
          powerUsed.add(pick.$1.name);
          exercises = [
            _toRoutineExercise(pick.$1, level, 'power',
                    focal: true,
                    muscle: pick.$2,
                    history: history,
                    profile: profile)
                .copyWith(sets: 3, reps: '3-5'),
            ...exercises,
          ];
        }
      }
      routines[id] = RoutineModel(
        id: id,
        category: wd.categories.isNotEmpty ? wd.categories.first : 'Full Body',
        routineName: wd.title,
        description:
            'Auto-generated for ${_levelLabel(level)} • ${wd.categories.join(' · ')}',
        exercises: exercises,
      );
    }

    return WorkoutPlanResult(
      days: plan,
      routines: routines,
    );
  }


  /// Replaces ONE exercise the player doesn't like inside a routine with the
  /// next-best catalog alternative for the SAME muscle group — level-safe,
  /// score-ranked, and never a duplicate of anything in the routine or in
  /// [usedNames] (pass the rest of the week's exercises to keep the whole
  /// plan duplicate-free). Returns null when no suitable alternative exists.
  ///
  /// [prefer] is the exercise the player asked for (the AI chat): taken when
  /// it would be eligible anyway, otherwise the usual pick stands.
  static RoutineModel? replaceExercise({
    required RoutineModel routine,
    required String exerciseName,
    required Map<String, List<ExerciseModel>> catalog,
    required String experienceLevel,
    TrainingProfile profile = TrainingProfile.none,
    Set<String> usedNames = const {},
    String? prefer,
  }) {
    final idx = routine.exercises.indexWhere((e) => e.name == exerciseName);
    if (idx == -1) return null;
    final old = routine.exercises[idx];
    final oldMuscle = old.muscleGroup ?? '';
    // Resolve the muscle-group catalog key robustly so we almost never fail
    // with "no alternative": try the stored muscle, then the routine category,
    // then a case-insensitive match, and finally discover the muscle by
    // finding this exercise's real group anywhere in the catalog.
    String muscle = '';
    if (catalog.containsKey(oldMuscle)) {
      muscle = oldMuscle;
    } else if (catalog.containsKey(routine.category)) {
      muscle = routine.category;
    } else {
      for (final k in catalog.keys) {
        if (k.toLowerCase() == oldMuscle.toLowerCase() && oldMuscle.isNotEmpty) {
          muscle = k;
          break;
        }
      }
      if (muscle.isEmpty) {
        for (final entry in catalog.entries) {
          if (entry.value.any(
              (e) => e.name.toLowerCase() == exerciseName.toLowerCase())) {
            muscle = entry.key;
            break;
          }
        }
      }
    }
    final level = normalizeLevel(experienceLevel);
    // Muscles to search for a substitute: the resolved single muscle, or — for
    // a COMPOUND day (Push / Pull / Upper …) whose exercises carry no
    // muscleGroup and whose category isn't itself a catalog key — every muscle
    // that makes up that category. This is what makes "replace" work on
    // Push/Pull/Full-Body days instead of failing with "no alternative".
    final muscleKeys = muscle.isNotEmpty
        ? <String>[muscle]
        : _categoryMuscleKeys(routine.category, catalog);
    if (muscleKeys.isEmpty) return null;
    // Twist the seed per exercise so replacing the same exercise repeatedly
    // cycles through different (still high-scoring) alternatives.
    final seed =
        (profile.seed == 0 ? 1 : profile.seed) ^ exerciseName.hashCode;
    final pool = <ExerciseModel>[];
    final poolMuscle = <String, String>{};
    for (final mk in muscleKeys) {
      for (final e in _pool(catalog, mk, level,
          goal: profile.normalizedGoal,
          seed: seed,
          highAdiposity: profile.isHighAdiposity,
          age: profile.age, avoid: profile)) {
        if (poolMuscle.containsKey(e.name)) continue;
        poolMuscle[e.name] = mk;
        pool.add(e);
      }
    }
    final routineNames = routine.exercises.map((e) => e.name).toSet();
    bool eligible(ExerciseModel e) =>
        e.name != exerciseName &&
        !routineNames.contains(e.name) &&
        !usedNames.contains(e.name);
    // Prefer an alternative with the SAME movement pattern (a true
    // substitute: another flat press for a flat press); otherwise take the
    // best-scored eligible exercise of the muscle.
    final targetPattern = movementPatternOf(exerciseName);
    ExerciseModel? pick;
    for (final e in pool) {
      if (e.name == prefer && eligible(e)) {
        pick = e;
        break;
      }
    }
    // Then a coach's own list of substitutes.
    for (final alt in profile.meta[exerciseName]?.alternatives ??
        const <String>[]) {
      if (pick != null) break;
      for (final e in pool) {
        if (e.name == alt && eligible(e)) {
          pick = e;
          break;
        }
      }
      if (pick != null) break;
    }
    for (final e in pool) {
      if (pick != null) break;
      if (eligible(e) && movementPatternOf(e.name) == targetPattern) {
        pick = e;
        break;
      }
    }
    for (final e in pool) {
      if (pick != null) break;
      if (eligible(e)) pick = e;
    }
    // Last resort: rather than telling the player "no alternative", allow an
    // exercise that's used elsewhere in the week (still not one already in THIS
    // routine). Only truly fails when the muscle has ≤1 exercise in the DB.
    if (pick == null) {
      for (final e in pool) {
        if (e.name != exerciseName && !routineNames.contains(e.name)) {
          pick = e;
          break;
        }
      }
    }
    if (pick == null) return null;
    final replacement = _toRoutineExercise(pick, level, profile.normalizedGoal,
        focal: idx == 0,
        muscle: poolMuscle[pick.name] ?? muscleKeys.first,
        history: profile.history,
        profile: profile);
    final newExercises = [...routine.exercises];
    newExercises[idx] = replacement;
    return routine.copyWith(exercises: newExercises);
  }

  /// Component muscle-group catalog keys for a (possibly compound) routine
  /// category — reuses the [_categoryMuscles] taxonomy and intersects it with
  /// the muscles that actually exist in [catalog] (matched case-insensitively
  /// so 'chest' resolves to the real 'Chest' key). Falls back to every catalog
  /// muscle for unknown categories so "replace" always has a pool to draw from.
  static List<String> _categoryMuscleKeys(
    String category,
    Map<String, List<ExerciseModel>> catalog,
  ) {
    List<String>? wanted = _categoryMuscles[category];
    if (wanted == null) {
      final lc = category.trim().toLowerCase();
      for (final entry in _categoryMuscles.entries) {
        if (entry.key.toLowerCase() == lc) {
          wanted = entry.value;
          break;
        }
      }
    }
    final source = wanted ?? catalog.keys.toList();
    final out = <String>[];
    for (final w in source) {
      for (final k in catalog.keys) {
        if (k.toLowerCase() == w.toLowerCase() && !out.contains(k)) {
          out.add(k);
          break;
        }
      }
    }
    return out;
  }

  static String _levelLabel(String level) {
    switch (normalizeLevel(level)) {
      case 'advanced':
        return 'Advanced';
      case 'intermediate':
        return 'Intermediate';
      default:
        return 'Beginner';
    }
  }
}

/// Firebase exercise database grouped by MuscleGroup, ready for the engine.
final firebaseExerciseCatalogProvider =
    FutureProvider<Map<String, List<ExerciseModel>>>((ref) async {
  final groups = await ref.watch(allExercisesProvider.future);
  final map = <String, List<ExerciseModel>>{};
  for (final g in groups) {
    map.putIfAbsent(g.muscleGroup, () => []).addAll(g.exercises);
  }
  return map;
});
