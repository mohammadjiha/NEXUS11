part of '../workout_plan_engine.dart';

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

  /// Per exercise, its logged sessions (newest first) — what «قرار الكوتش»
  /// (progression_engine.dart) decides the next weight from: reps against
  /// the range, reps left, form, pain, rest and machine. Empty = only [last]
  /// is known.
  final Map<String, List<ExerciseAppearance>> recent;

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

  /// An injury healed in the last two weeks, assessed: the movements it
  /// kept out are back, at [returnFactor] of the last weight and held there
  /// (return_guide.dart: the specialist's start via the coach, or the 70 %
  /// estimate). Unassessed, they are not here: they stay in avoid….
  final Set<String> returnPatterns;
  final Set<String> returnTokens;
  final double returnFactor;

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
    this.recent = const {},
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
    this.returnFactor = 0.7,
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
    double? returnFactor,
    double? comebackFactor,
    int? comebackSetDrop,
    int? comebackRirPlus,
    Set<String>? gymAbsent,
    Map<String, List<ExerciseAppearance>>? recent,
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
        recent: recent ?? this.recent,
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
        returnFactor: returnFactor ?? this.returnFactor,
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
    double returnFactor = 0.7,
  }) =>
      _copy(
        cautionMuscles: cautionMuscles,
        rehabNames: rehabNames,
        returnPatterns: returnPatterns,
        returnTokens: returnTokens,
        returnFactor: returnFactor,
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

  /// This profile with the player's logged sessions per exercise.
  TrainingProfile withRecent(Map<String, List<ExerciseAppearance>> recent) =>
      recent.isEmpty ? this : _copy(recent: recent);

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
    // "Gain weight" / "زيادة وزن" is a surplus goal, not fat loss.
    if ((g.contains('gain') || g.contains('زياد') || g.contains('bulk')) &&
        (g.contains('weight') || g.contains('وزن'))) {
      return 'muscle_gain';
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
