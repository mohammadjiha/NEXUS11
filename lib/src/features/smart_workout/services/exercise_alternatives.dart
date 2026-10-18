import '../../gym/models/exercise_model.dart';
import 'workout_plan_engine.dart';

/// Why the player wants a different exercise — «ما بناسبني». Decides which
/// alternatives are offered first, and what the app remembers.
enum NotForMe {
  /// No reason: a change for today only.
  today,

  /// The machine or the bar isn't there. Same movement first — the nearest
  /// thing to what the plan wanted.
  missing,

  /// It hurts. The SAME movement is exactly what not to offer: a different
  /// movement for the same muscle, steadier equipment (machine, cable) first.
  pain,

  /// Too hard. An easier version for the same muscle: a lower level, a
  /// machine or a cable before free weights.
  hard,

  /// They don't like it. Same movement first, like [missing].
  dislike,
}

/// Exclusion reasons as ExercisePrefs stores them (excluded.{slug}.reason,
/// the values of ExcludeReason).
String? excludeReasonFor(NotForMe r) => switch (r) {
      NotForMe.today => null,
      NotForMe.missing => 'missing',
      NotForMe.pain => 'pain',
      NotForMe.hard => 'hard',
      NotForMe.dislike => 'dislike',
    };

const _loadable = {
  'barbell', 'dumbbell', 'machine', 'cable', 'ez bar', 'trap bar',
};

int _levelRank(String level) => switch (level.toLowerCase().trim()) {
      'beginner' => 0,
      'intermediate' => 1,
      'advanced' => 2,
      _ => 1,
    };

/// Steadier first: a machine or a cable guides the path, free weights don't.
int _steadiness(String equipment) => switch (equipment.toLowerCase().trim()) {
      'machine' => 0,
      'cable' => 1,
      'dumbbell' || 'bodyweight' || 'bands' => 2,
      'ez bar' => 3,
      'barbell' || 'trap bar' => 4,
      _ => 3,
    };

/// Alternatives for [current] — same target muscle — in the order [reason]
/// asks for. [excluded] (lower-case names the player took out) never comes
/// back; [avoidPatterns] / [avoidTokens] (an injury, a sore area being
/// rested) are left out too, so a swap can't put back what the plan is
/// keeping away.
List<ExerciseModel> alternativesFor(
  List<ExerciseModel> all,
  ExerciseModel current, {
  NotForMe reason = NotForMe.today,
  Set<String> excluded = const {},
  Set<String> avoidPatterns = const {},
  Set<String> avoidTokens = const {},
  int limit = 20,
}) {
  final muscle = current.targetMuscleGroup.toLowerCase().trim();
  if (muscle.isEmpty) return const [];
  final pattern = WorkoutPlanEngine.movementPatternOf(current.name);
  final level = _levelRank(current.experienceLevel);

  bool avoided(ExerciseModel e) {
    if (avoidPatterns.contains(WorkoutPlanEngine.movementPatternOf(e.name))) {
      return true;
    }
    final lower = e.name.toLowerCase();
    return avoidTokens.any((t) => TrainingProfile.nameHasToken(lower, t));
  }

  final pool = [
    for (final e in all)
      if (e.name != current.name &&
          !excluded.contains(e.name.toLowerCase()) &&
          e.targetMuscleGroup.toLowerCase().trim() == muscle &&
          !avoided(e) &&
          // Pain: never the movement that hurt.
          !(reason == NotForMe.pain &&
              WorkoutPlanEngine.movementPatternOf(e.name) == pattern))
        e,
  ];

  int rank(ExerciseModel e) {
    final same = WorkoutPlanEngine.movementPatternOf(e.name) == pattern;
    final eq = e.equipmentRequired.toLowerCase().trim();
    final shortName = cleanExerciseName(e.name).length ~/ 6;
    switch (reason) {
      case NotForMe.hard:
        final l = _levelRank(e.experienceLevel);
        // Easier than or as easy as the one dropped, then steadier, and the
        // same movement as a tie-breaker (it still trains what the plan
        // meant to train).
        return (l > level ? 1000 : 0) +
            l * 100 +
            _steadiness(eq) * 20 +
            (same ? 0 : 10) +
            shortName;
      case NotForMe.pain:
        return _steadiness(eq) * 20 +
            _levelRank(e.experienceLevel) * 10 +
            shortName;
      case NotForMe.today:
      case NotForMe.missing:
      case NotForMe.dislike:
        var r = 0;
        if (same) r -= 100;
        if (_loadable.contains(eq)) r -= 10;
        return r + shortName;
    }
  }

  pool.sort((a, b) => rank(a).compareTo(rank(b)));
  return pool.take(limit).toList();
}
