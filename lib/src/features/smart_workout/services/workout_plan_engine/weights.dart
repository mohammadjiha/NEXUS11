part of '../workout_plan_engine.dart';

String _normalizeExpLevel(String raw) {
  final r = raw.trim().toLowerCase();
  if (r.startsWith('adv')) return 'Advanced';
  if (r.startsWith('int')) return 'Intermediate';
  if (r.startsWith('beg')) return 'Beginner';
  // Unknown/None -> treat as Beginner so it's usable for everyone.
  return 'Beginner';
}

double _round2_5(double w) => (w / 2.5).round() * 2.5;

/// A cautious first working weight (kg) for an exercise the player has
/// never logged, from their body weight, level and sex — roughly what a
/// ~10-rep set should start at, rounded to what the gym has. 0 for
/// bodyweight moves and for anything this table doesn't know (the player
/// picks). It is a starting point to adjust, not a test.
///
/// Fractions are of body weight for a beginner man; per hand for
/// dumbbells. Women ×0.65 upper body / ×0.8 lower body; intermediate ×1.3,
/// advanced ×1.6. Unknown body weight: 75 kg (men) / 60 kg (women).
const Map<String, Map<String, double>> _startFractions = {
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

const Set<String> _lowerBodyPatterns = {
  'squat', 'hinge', 'leg_extension', 'leg_curl', 'calf', 'lunge',
  'glute_bridge',
};

double _startingWeight(
  ExerciseModel ex,
  String level,
  TrainingProfile profile,
) {
  final eq = ex.equipmentRequired.trim().toLowerCase();
  if (eq.isEmpty || eq == 'bodyweight' || eq == 'none') return 0;
  final pattern = WorkoutPlanEngine.movementPatternOf(ex.name);
  final fraction = _startFractions[pattern]?[eq];
  if (fraction == null) return 0;
  final female = profile._isFemale;
  final body = profile.weight > 0 ? profile.weight : (female ? 60.0 : 75.0);
  final sexFactor = !female
      ? 1.0
      : (_lowerBodyPatterns.contains(pattern) ? 0.8 : 0.65);
  final levelFactor = switch (WorkoutPlanEngine.normalizeLevel(level)) {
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

/// What a condition does to [name]'s weight, or null when none applies
/// (the usual double progression then):
///   back after an injury healed and assessed (TrainingProfile.isReturning)
///     → its start (TrainingProfile.returnFactor: the specialist's, entered
///     by the coach, or the 70 % estimate), held;
///   back after a break (TrainingProfile.comingBack) → its factor;
///     (the lower of the two when both)
///   a muscle around a current injury → the same weight, no step up;
///   a new rep range ([reps] against the last session's [lastReps]) →
///     heavier for 4-6 after 8-12, lighter the other way.
/// [factor] multiplies the last weight; [hold] = no step up.
({double factor, bool hold})? _condition(
  String name,
  String muscle,
  TrainingProfile profile, {
  int lastReps = 0,
  String? reps,
}) {
  var factor = 1.0;
  var hold = false;
  if (profile.isReturning(name)) {
    factor = profile.returnFactor;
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
double _weightFor(
  ExerciseModel ex,
  Map<String, double> history,
  bool focal, {
  required String level,
  required TrainingProfile profile,
  String? muscle,
  String? reps,
  int? targetRir,
  bool isolation = false,
}) {
  final last = profile.last[ex.name];
  final lastW = last != null && last.weight > 0 ? last.weight : 0.0;
  final before = lastW > 0 ? lastW : (history[ex.name] ?? 0);
  if (before <= 0) return _startingWeight(ex, level, profile);
  final c = _condition(ex.name, muscle ?? ex.targetMuscleGroup, profile,
      lastReps: last?.reps ?? 0, reps: reps);
  if (c == null) {
    // «قرار الكوتش»: the logged sessions decide, the same way the session
    // screen does — not one step up after any full session.
    final recent = profile.recent[ex.name];
    if (recent != null && recent.isNotEmpty && reps != null) {
      final d = ProgressionEngine.decide(
        history: recent,
        reps: reps,
        targetRir: targetRir ?? 2,
        equipment: ex.equipmentRequired,
        level: level,
        isolation: isolation,
      );
      if (d.weightKg > 0) return d.weightKg;
    }
    return _progressiveWeight(ex, history, focal,
        level: level, profile: profile);
  }
  if (c.factor != 1.0) {
    return _roundForEquipment(ex.equipmentRequired, before * c.factor);
  }
  return lastW > 0 ? lastW : _round2_5(before);
}

/// [kg] rounded the way [equipment] is loaded (as [_startingWeight] does).
double _roundForEquipment(String equipment, double kg) {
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
double _stepKgFor(String equipment) {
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
double _progressiveWeight(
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
