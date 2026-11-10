part of '../workout_plan_engine.dart';

/// Exercises a coach has reviewed as a strong power choice that [level]
/// may do safely, with their catalog muscle — seeded order per player.
List<(ExerciseModel, String)> _powerPool(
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

RoutineExercise _toRoutineExercise(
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
  final rir = WorkoutPlanEngine.targetRirFor(level,
          isolation: isolation, goal: g, lowRecovery: profile.lowRecovery) +
      (caution ? 1 : 0) +
      profile.comebackRirPlus;
  final reps = _reps(level, g, focal, isolation: isolation);
  return RoutineExercise(
    name: ex.name,
    sets: sets,
    reps: reps,
    restTime: _rest(level, g, focal, isolation: isolation),
    muscleGroup: muscle ?? ex.targetMuscleGroup,
    weight: _weightFor(ex, history, focal,
        level: level,
        profile: profile,
        muscle: muscle,
        reps: reps,
        targetRir: min(4, rir),
        isolation: isolation),
    targetRir: min(4, rir),
  );
}

/// Library name without the scraped suffix, lower case — how
/// TrainingProfile.rehabNames are written.
String _plainName(String name) {
  final n = name.toLowerCase().trim();
  const suffix = ' video exercise guide';
  return n.endsWith(suffix) ? n.substring(0, n.length - suffix.length) : n;
}

bool _needsRehab(
    RoutineModel r, TrainingProfile profile, String rehabName) {
  if (r.exercises.isEmpty) return false;
  if (r.exercises.any((x) => x.name == rehabName || x.note == WorkoutPlanEngine.rehabNote)) {
    return false;
  }
  return r.exercises
      .any((x) => profile.cautionMuscles.contains(x.muscleGroup ?? ''));
}

// Exercise types treated as "cardio/conditioning" for the Cardio category.
const Set<String> _cardioTypes = {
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
List<ExerciseModel> _filterByLevel(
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
      e: WorkoutPlanEngine.scoreExercise(e, level: level, goal: goal) +
          (rnd == null ? 0.0 : rnd.nextDouble() * 1.5) +
          _reviewedGoalFit(avoid.meta[e.name], goal),
  };
  strength.sort((a, b) => scored[b]!.compareTo(scored[a]!));
  return strength;
}

/// Generic routine-option builder from a ready exercise pool.
List<RoutineModel> _optionsFromPool(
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

/// A personalized full-body fat-loss circuit (one move per major muscle).
List<RoutineModel> _fullBodyOptions(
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
const List<String> _customFallbackMuscles = [
  'Chest',
  'Back',
  'Legs',
  'Shoulders',
  'Biceps',
  'Triceps',
];

/// Component muscle-group catalog keys for a (possibly compound) routine
/// category — reuses the [_categoryMuscles] taxonomy and intersects it with
/// the muscles that actually exist in [catalog] (matched case-insensitively
/// so 'chest' resolves to the real 'Chest' key). Falls back to every catalog
/// muscle for unknown categories so "replace" always has a pool to draw from.
List<String> _categoryMuscleKeys(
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

String _levelLabel(String level) {
  switch (WorkoutPlanEngine.normalizeLevel(level)) {
    case 'advanced':
      return 'Advanced';
    case 'intermediate':
      return 'Intermediate';
    default:
      return 'Beginner';
  }
}
