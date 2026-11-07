part of '../quick_log_screen.dart';

/// Small value bundle returned by the sets/reps/weight bottom sheet used
/// when adding or editing a manually-searched exercise.
class _ExerciseInput {
  final int sets;
  final String reps;
  final double weight;
  const _ExerciseInput(this.sets, this.reps, this.weight);
}
