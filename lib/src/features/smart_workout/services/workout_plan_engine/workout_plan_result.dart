part of '../workout_plan_engine.dart';

/// Result of generating a workout plan: the 7-day schedule plus the generated
/// routines (keyed by their generated id) that the schedule days point to.
class WorkoutPlanResult {
  final List<WorkoutDay> days;
  final Map<String, RoutineModel> routines;

  const WorkoutPlanResult({required this.days, required this.routines});

  static const WorkoutPlanResult empty =
      WorkoutPlanResult(days: <WorkoutDay>[], routines: {});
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
