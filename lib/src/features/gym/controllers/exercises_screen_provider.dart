import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../library_submissions/data/library_submissions_repository.dart';
import '../data/exercises_repository.dart';
import '../models/exercise_model.dart';

final selectedCategoryProvider = StateProvider<String>((ref) => 'All');

final searchQueryProvider = StateProvider<String>((ref) => '');

class ExerciseFilters {
  final String equipment;
  final String level;

  ExerciseFilters({this.equipment = 'All', this.level = 'All'});

  ExerciseFilters copyWith({String? equipment, String? level}) {
    return ExerciseFilters(
      equipment: equipment ?? this.equipment,
      level: level ?? this.level,
    );
  }
}

final filtersProvider = StateProvider<ExerciseFilters>(
  (ref) => ExerciseFilters(),
);

/// How the results list is ordered.
///
/// The Figma reference put a "Popularity" dropdown here. Nothing in the app
/// counts a view, a start or a favourite for an exercise, so a popularity
/// order would have been an arbitrary sort wearing a label that claims to
/// mean something. These three are orders the data can actually support.
enum ExerciseSort { name, level, muscle }

final exerciseSortProvider = StateProvider<ExerciseSort>(
  (ref) => ExerciseSort.name,
);

/// Beginner → Intermediate → Advanced, so the level sort reads as a ramp
/// rather than alphabetically (which would give Advanced, Beginner,
/// Intermediate — a meaningless order that still looks sorted).
int _levelRank(String level) {
  switch (level.toLowerCase().trim()) {
    case 'beginner':
      return 0;
    case 'intermediate':
      return 1;
    case 'advanced':
      return 2;
    default:
      // Anything unlabelled sorts last rather than silently joining the
      // beginners.
      return 3;
  }
}

final filteredExercisesProvider = Provider<AsyncValue<List<ExerciseModel>>>((
  ref,
) {
  final allExercisesAsync = ref.watch(allExercisesProvider);
  final selectedCategory = ref.watch(selectedCategoryProvider);
  final searchQuery = ref.watch(searchQueryProvider).toLowerCase();
  final filters = ref.watch(filtersProvider);
  // The player's own suggestions, usable by them while they wait for review.
  // Only here and in exerciseByNameProvider — never in the plan engine.
  final mine = ref.watch(myCustomExercisesProvider).asData?.value ?? const [];

  return allExercisesAsync.whenData((muscleGroups) {
    List<ExerciseModel> allExs = [];
    final seen = <String>{};

    for (var group in [...muscleGroups, ...mine]) {
      if (selectedCategory == 'All' ||
          group.muscleGroup.toLowerCase() == selectedCategory.toLowerCase()) {
        // An approved suggestion is briefly in both lists — the library has
        // it before the private copy's deletion arrives.
        for (final ex in group.exercises) {
          if (seen.add(ex.name.toLowerCase().trim())) allExs.add(ex);
        }
      }
    }

    if (searchQuery.isNotEmpty) {
      allExs = allExs.where((ex) => ex.matchesSearch(searchQuery)).toList();
    }

    if (filters.equipment != 'All') {
      allExs = allExs
          .where(
            (ex) =>
                ex.equipmentRequired.toLowerCase() ==
                filters.equipment.toLowerCase(),
          )
          .toList();
    }

    if (filters.level != 'All') {
      allExs = allExs
          .where(
            (ex) =>
                ex.experienceLevel.toLowerCase() == filters.level.toLowerCase(),
          )
          .toList();
    }

    // Sorted last, after every filter, so the order is over what is actually
    // on screen. compareTo on the raw English name (not the localized one)
    // keeps the order stable when the app language changes mid-session.
    switch (ref.watch(exerciseSortProvider)) {
      case ExerciseSort.name:
        allExs.sort((a, b) => a.name.compareTo(b.name));
      case ExerciseSort.level:
        allExs.sort((a, b) {
          final byLevel = _levelRank(
            a.experienceLevel,
          ).compareTo(_levelRank(b.experienceLevel));
          // Ties broken by name, otherwise the order inside a level shuffles
          // on every rebuild.
          return byLevel != 0 ? byLevel : a.name.compareTo(b.name);
        });
      case ExerciseSort.muscle:
        allExs.sort((a, b) {
          final byMuscle = a.targetMuscleGroup.compareTo(b.targetMuscleGroup);
          return byMuscle != 0 ? byMuscle : a.name.compareTo(b.name);
        });
    }

    return allExs;
  });
});
