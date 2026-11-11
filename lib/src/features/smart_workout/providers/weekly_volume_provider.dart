import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/workout_plan_engine.dart';
import 'coach_plan_provider.dart';
import 'split_setup_provider.dart';
import 'workout_history_provider.dart';

/// Hard sets for one muscle this week: done (from logged sessions) and
/// planned (from the app's own plan; 0 on a coach's plan).
class MuscleVolume {
  final String muscle;
  final int done;
  final int planned;

  /// Sets done this week in which this muscle only HELPED (a secondary
  /// muscle of the exercise, from the catalog): shown apart, as an
  /// estimate. Never added to [done], never used by the plan.
  final int indirect;

  const MuscleVolume({
    required this.muscle,
    required this.done,
    required this.planned,
    this.indirect = 0,
  });
}

/// The catalog's secondary-muscle names → the muscles this card shows.
const Map<String, String> _secondaryGroup = {
  'chest': 'Chest',
  'shoulders': 'Shoulders',
  'triceps': 'Triceps',
  'biceps': 'Biceps',
  'abs': 'Abs',
  'traps': 'Traps',
  'forearms': 'Forearms',
  'upper back': 'Back',
  'middle back': 'Back',
  'lower back': 'Back',
  'lats': 'Back',
  'glutes': 'Legs',
  'hamstrings': 'Legs',
  'quads': 'Legs',
  'calves': 'Legs',
  'adductors': 'Legs',
  'abductors': 'Legs',
  'hip flexors': 'Legs',
};

/// The muscles that help in an exercise of [primary] whose catalog lists
/// [secondary] ("Shoulders, Triceps"), once each, without [primary] itself.
Set<String> helperMusclesOf(String secondary, String primary) => {
  for (final part in secondary.split(','))
    if (_secondaryGroup[part.trim().toLowerCase()] case final g?)
      if (g != primary) g,
};

/// Done sets per helper muscle: for each logged exercise ([name] → its
/// done set count), every helper muscle gets that count once. A set counts
/// once per muscle, whatever the number of helpers listed for it.
Map<String, int> indirectSets(
  Map<String, int> doneSetsByExercise,
  Map<String, ({String primary, String secondary})> catalogOf,
) {
  final out = <String, int>{};
  for (final e in doneSetsByExercise.entries) {
    final c = catalogOf[e.key];
    if (c == null || e.value <= 0) continue;
    for (final g in helperMusclesOf(c.secondary, c.primary)) {
      out[g] = (out[g] ?? 0) + e.value;
    }
  }
  return out;
}

/// The useful weekly range of hard sets per muscle for a level: enough to
/// grow, not so much that recovery suffers. Beginners need less to progress.
({int low, int high}) weeklySetRange(String level) =>
    switch (WorkoutPlanEngine.normalizeLevel(level)) {
      'advanced' => (low: 12, high: 22),
      'intermediate' => (low: 10, high: 20),
      _ => (low: 6, high: 12),
    };

/// The muscles shown, in this order. Traps / Forearms only when they have
/// sets (beginners don't train them directly).
const List<String> _shownMuscles = [
  'Chest', 'Back', 'Legs', 'Shoulders', 'Biceps', 'Triceps', 'Abs',
];

/// This calendar week (Saturday first, like the rest of the plan), per
/// muscle: sets done so far and sets the plan has for the whole week.
/// The DIRECT sets since [since]: every set not skipped, counted for the
/// exercise's own muscle ([muscleOf]) only — a bench press is chest sets,
/// never triceps sets. Also by exercise, for [indirectSets]. This is the
/// number the card shows as done; the helper estimate never joins it.
({Map<String, int> byMuscle, Map<String, int> byExercise}) directSets(
  Iterable<CompletedSession> history,
  Map<String, String> muscleOf, {
  required DateTime since,
}) {
  final byMuscle = <String, int>{};
  final byExercise = <String, int>{};
  for (final s in history) {
    final at = s.timestamp;
    if (at == null || at.isBefore(since)) continue;
    for (final ex in s.exercisesLog ?? const <dynamic>[]) {
      if (ex is! Map) continue;
      final name = ex['name'];
      if (name is! String) continue;
      final mg = muscleOf[name];
      if (mg == null) continue;
      final sets = ex['sets'];
      if (sets is! List) continue;
      final n = sets.where((x) => x is Map && x['skipped'] != true).length;
      if (n > 0) {
        byMuscle[mg] = (byMuscle[mg] ?? 0) + n;
        byExercise[name] = (byExercise[name] ?? 0) + n;
      }
    }
  }
  return (byMuscle: byMuscle, byExercise: byExercise);
}

final weeklyVolumeProvider = Provider<List<MuscleVolume>>((ref) {
  final catalog = ref.watch(firebaseExerciseCatalogProvider).value ?? const {};
  // Exercise name → its catalog muscle.
  final muscleOf = <String, String>{
    for (final e in catalog.entries)
      for (final ex in e.value) ex.name: e.key,
  };
  final helpersOf = <String, ({String primary, String secondary})>{
    for (final e in catalog.entries)
      for (final ex in e.value)
        ex.name: (primary: e.key, secondary: ex.secondaryMuscles),
  };

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final weekStart =
      today.subtract(Duration(days: (now.weekday - DateTime.saturday + 7) % 7));

  // Done: every set not skipped, in sessions logged since Saturday.
  final direct = directSets(ref.watch(workoutHistoryProvider), muscleOf,
      since: weekStart);
  final done = direct.byMuscle;
  final doneByExercise = direct.byExercise;

  // Planned: the app's own plan only (a coach's plan is the coach's).
  final planned = <String, int>{};
  final isCoach = ref.watch(planSourceProvider).asData?.value.isCoach ?? false;
  if (!isCoach) {
    final routines = ref.watch(generatedRoutinesProvider);
    for (final day in ref.watch(workoutPlanResultProvider).days) {
      if (day.isRest || day.assignedRoutineId == null) continue;
      final r = routines[day.assignedRoutineId];
      if (r == null) continue;
      for (final ex in r.exercises) {
        final mg = muscleOf[ex.name] ?? ex.muscleGroup ?? '';
        if (mg.isEmpty) continue;
        planned[mg] = (planned[mg] ?? 0) + ex.sets;
      }
    }
  }

  final indirect = indirectSets(doneByExercise, helpersOf);

  return [
    for (final mg in [..._shownMuscles, 'Traps', 'Forearms'])
      if (_shownMuscles.contains(mg) ||
          (done[mg] ?? 0) > 0 ||
          (planned[mg] ?? 0) > 0)
        MuscleVolume(
          muscle: mg,
          done: done[mg] ?? 0,
          planned: planned[mg] ?? 0,
          indirect: indirect[mg] ?? 0,
        ),
  ];
});
