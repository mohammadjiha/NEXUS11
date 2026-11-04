import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../gym/data/exercises_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../../library_submissions/data/library_submissions_repository.dart';

/// Looks an exercise up in the bundled library by name.
///
/// A RoutineModel exercise carries a name, sets and reps — not the library
/// entry it came from, and therefore not its VideoLink. exercise_video_sheet
/// already solved this with a linear name search; this pulls that same search
/// out of the widget so the session screen can reuse it instead of copying it.
///
/// Read-only: it watches allExercisesProvider, which is a keepAlive FutureProvider
/// over the bundled asset. Nothing new is fetched, parsed or stored.
final exerciseByNameProvider = Provider.family<ExerciseModel?, String>((
  ref,
  name,
) {
  final library = ref.watch(allExercisesProvider).asData?.value;
  if (library == null || name.trim().isEmpty) return null;
  // The user's own suggested exercises too, so one they put in a routine
  // while it waits for review still finds its video and details.
  final groups = [
    ...library,
    ...?ref.watch(myCustomExercisesProvider).asData?.value,
  ];

  final needle = name.toLowerCase().trim();

  // PASS 1 — exact name.
  //
  // This pass did not exist, and its absence silently returned the wrong
  // video for any exercise whose name is a substring of a longer one:
  //
  //   "Plank"                  -> Push Up to Side Plank
  //   "Pull Up"                -> Wide Grip Pull Up
  //   "Machine Shoulder Press" -> Smith Machine Shoulder Press
  //
  // All three exist in the library under exactly those names. Pass 2 returns
  // the first candidate that merely CONTAINS the needle, and the longer
  // variant is reached first, so the shorter exercise was unreachable — in
  // saved routines, in favourites, everywhere a video is resolved by name.
  //
  // Compared both raw and cleaned, because library names carry the
  // " Video Exercise Guide" suffix while a routine stores the name without it.
  for (final group in groups) {
    for (final exercise in group.exercises) {
      if (exercise.name.toLowerCase().trim() == needle ||
          cleanExerciseName(exercise.name).toLowerCase() == needle) {
        return exercise;
      }
    }
  }

  // PASS 2 — loose, in BOTH directions, exactly as before.
  //
  // Kept because routine names and library names genuinely drift apart
  // ("Bench Press" vs "Barbell Bench Press Video Exercise Guide"), and
  // exact-only matching finds almost nothing. It just no longer gets to
  // answer for a name the library holds verbatim.
  for (final group in groups) {
    for (final exercise in group.exercises) {
      final candidate = exercise.name.toLowerCase();
      if (candidate.contains(needle) || needle.contains(candidate)) {
        return exercise;
      }
    }
  }
  return null;
});

/// YouTube's own thumbnail for an exercise's video, or null when there isn't one.
///
/// Free, no extra package, no asset to ship, and it updates itself the day a
/// new exercise is added to the library — which is why the session screen uses
/// this rather than a folder of generated images.
///
/// hqdefault is the safest size: maxresdefault is missing for plenty of older
/// uploads and would 404 into a broken box.
final exerciseThumbnailProvider = Provider.family<String?, String>((ref, name) {
  final exercise = ref.watch(exerciseByNameProvider(name));
  final link = exercise?.videoLink ?? '';
  if (link.isEmpty || link == 'None') return null;

  final id = _youTubeId(link);
  return id == null ? null : 'https://img.youtube.com/vi/$id/hqdefault.jpg';
});

/// Pulls the 11-character video id out of any of YouTube's URL shapes.
///
/// The bundled library uses the /embed/ form, but a coach-entered link could be
/// watch?v= or youtu.be, so all three are handled rather than assuming.
String? _youTubeId(String url) {
  final patterns = [
    RegExp(r'youtube\.com/embed/([A-Za-z0-9_-]{6,})'),
    RegExp(r'youtube\.com/watch\?v=([A-Za-z0-9_-]{6,})'),
    RegExp(r'youtu\.be/([A-Za-z0-9_-]{6,})'),
  ];
  for (final p in patterns) {
    final m = p.firstMatch(url);
    if (m != null) return m.group(1);
  }
  return null;
}

/// The local hero image for an exercise, keyed by its muscle group.
///
/// Nine images cover all 1,189 exercises, because every library entry carries a
/// targetMuscleGroup and the library only has nine of them. Per-exercise art
/// would mean 1,189 files; per-group means nine and still fits any exercise
/// added later.
///
/// MuscleGroupModel.image exists but is unusable — the bundled JSON stores an
/// absolute Windows path from the machine that generated it
/// (C:\Users\...\chest.png), so it resolves to nothing on a phone.
String exerciseImageFor(ExerciseModel? exercise) {
  final group = (exercise?.targetMuscleGroup ?? '').toLowerCase().trim();
  const table = <String, String>{
    'chest': 'chest',
    'back': 'back',
    'shoulder': 'shoulders',
    'leg': 'legs',
    'trap': 'traps',
    'tricep': 'triceps',
    'bicep': 'biceps',
    'ab': 'abs',
    'core': 'abs',
    'forearm': 'forearms',
  };
  for (final entry in table.entries) {
    if (group.contains(entry.key)) return entry.value;
  }
  return 'default';
}

/// Everything the session header needs to draw its hero, in priority order.
class ExerciseHero {
  const ExerciseHero({required this.assetPath, this.thumbnailUrl});

  /// Local image, tried first — a picture chosen for this app beats a random
  /// frame grabbed out of someone's YouTube upload.
  final String assetPath;

  /// YouTube fallback, used only when the asset is missing.
  final String? thumbnailUrl;
}

final exerciseHeroProvider = Provider.family<ExerciseHero, String>((ref, name) {
  final exercise = ref.watch(exerciseByNameProvider(name));
  return ExerciseHero(
    assetPath: 'assets/images/muscles/${exerciseImageFor(exercise)}.webp',
    thumbnailUrl: ref.watch(exerciseThumbnailProvider(name)),
  );
});
