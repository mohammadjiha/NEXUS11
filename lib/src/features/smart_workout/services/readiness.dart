import 'dart:math';

import '../models/routine_model.dart';
import '../providers/exercise_prefs_provider.dart' show PainRegion;
import 'workout_plan_engine.dart';

/// «جاهز اليوم؟» — three taps before a session: sleep, energy, how the
/// muscles feel. A tired day turns into a lighter session instead of a bad
/// one; pain stops the movements that load the sore area and tells the
/// coach.
///
/// Pure Dart; see test/unit/utils/plan_building_test.dart.

/// Each answer is 0 (good) … 2 (bad).
class Readiness {
  const Readiness({
    required this.sleep,
    required this.energy,
    required this.soreness,
    this.pain = false,
    this.painRegion = '',
  });

  /// 0 slept well, 1 a bit short, 2 badly.
  final int sleep;

  /// 0 full of energy, 1 normal, 2 drained.
  final int energy;

  /// 0 fresh, 1 a little stiff, 2 very sore.
  final int soreness;

  /// It HURTS (not soreness): [painRegion] is a PainRegion id, '' when it
  /// is somewhere else.
  final bool pain;
  final String painRegion;

  /// Normal energy is a normal day — it adds nothing; drained counts double.
  int get score => sleep + (energy == 2 ? 2 : 0) + soreness;

  ReadinessVerdict get verdict => score >= 5
      ? ReadinessVerdict.rest
      : score >= 3
          ? ReadinessVerdict.lighter
          : ReadinessVerdict.go;

  Map<String, dynamic> toJson() => {
        'sleep': sleep,
        'energy': energy,
        'soreness': soreness,
        'pain': pain,
        if (pain) 'painRegion': painRegion,
        'score': score,
      };
}

enum ReadinessVerdict {
  /// Train as planned.
  go,

  /// Offer the lighter session.
  lighter,

  /// Offer the lighter session — or a rest day instead.
  rest,
}

/// Today's session, lighter: one set fewer (never under 2), one more rep in
/// reserve (never over 4). The weights hold — no step up today (the session
/// screen keeps last time's weight).
List<RoutineExercise> lighterSession(List<RoutineExercise> exercises) => [
      for (final e in exercises)
        e.copyWith(
          sets: max(min(2, e.sets), e.sets - 1),
          targetRir: min(4, (e.targetRir ?? 2) + 1),
        ),
    ];

/// Whether [name] loads [region] — the same test the plan uses to rest a
/// sore area (TrainingProfile.avoidPatterns / avoidTokens).
bool loadsRegion(String name, PainRegion region) {
  if (region.patterns.contains(WorkoutPlanEngine.movementPatternOf(name))) {
    return true;
  }
  final lower = name.toLowerCase();
  return region.tokens.any((t) => TrainingProfile.nameHasToken(lower, t));
}
