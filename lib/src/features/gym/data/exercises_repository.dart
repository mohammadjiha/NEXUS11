import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/exercise_model.dart';
import '../models/muscle_group_model.dart';

class ExercisesRepository {
  final FirebaseFirestore _firestore;

  ExercisesRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  /// The bundled asset is the BASE; Firestore is an overlay on top of it.
  ///
  /// WHY IT IS NOT "FIRESTORE IF PRESENT, ELSE ASSET"
  /// ────────────────────────────────────────────────
  /// It used to be exactly that:
  ///
  ///   if (firestoreGroups.isNotEmpty) return firestoreGroups;
  ///   return _loadExercisesFromAsset();
  ///
  /// All or nothing. The collection was empty, so the app read all 1,189
  /// exercises from the asset and everything worked — but the first moment a
  /// single exercise was written to Firestore, that one document became the
  /// ENTIRE library and the other 1,188 vanished from every screen. Adding one
  /// exercise would have deleted the app's content.
  ///
  /// Making Firestore an overlay also keeps the bill and the cold start sane.
  /// Mirroring the whole library into Firestore would be the other way to stay
  /// safe, but it costs 1,189 document reads and ~2.2 MB on every launch, per
  /// player — past the free read tier at roughly 42 daily users, and slow on a
  /// phone data connection. As an overlay, Firestore carries only what actually
  /// differs: today 23 documents, ~30 KB.
  ///
  /// The asset also means the library still works with no network at all.
  ///
  /// THE OVERLAY IS NOT ALLOWED TO HOLD UP THE BASE
  /// ──────────────────────────────────────────────
  /// Awaiting the Firestore read unconditionally made every screen that reads
  /// the library wait for the network before it could draw anything — most
  /// visibly the exercise video sheet, which sat on a spinner while a coach
  /// waited to see what a movement looked like. The asset had been local and
  /// instant until the overlay was added in front of it.
  ///
  /// [_overlayTimeout] bounds that wait. Past it the base is returned on its
  /// own, which is exactly what the app did before the overlay existed — so
  /// the worst case is the old behaviour rather than a stall. The provider
  /// calling this is keepAlive, so this happens once per launch, and
  /// Firestore's own cache usually answers the next launch immediately.
  ///
  /// A timeout here means the overlay is missing for this session, not that
  /// it is lost: a coach's Firestore-only exercise falls back to its asset
  /// entry, or to "no video" if it has none — degraded, never wrong.
  static const _overlayTimeout = Duration(seconds: 4);

  Future<List<MuscleGroupModel>> loadExercises() async {
    final base = await _loadExercisesFromAsset();
    final overlay = await _loadExercisesFromFirestore().timeout(
      _overlayTimeout,
      onTimeout: () {
        debugPrint(
          'Exercises: Firestore overlay timed out after '
          '${_overlayTimeout.inSeconds}s — using the bundled library alone.',
        );
        return const <MuscleGroupModel>[];
      },
    );
    if (overlay.isEmpty) return base;
    if (base.isEmpty) return overlay;
    return _merge(base, overlay);
  }

  /// Lays [overlay] over [base], matching on the exercise's English name.
  ///
  /// Name is the merge key because it is already the app's join key everywhere
  /// else — favourites, saved routines, and exerciseByNameProvider (which finds
  /// an exercise's video) all match on it. Anything else would let a Firestore
  /// edit and the rest of the app disagree about which exercise is which.
  ///
  /// Same name  → the Firestore entry REPLACES the asset one, so an existing
  ///              exercise can be given an Arabic name or a new video without
  ///              shipping a build.
  /// New name   → appended to its muscle group.
  /// New group  → appended to the list.
  static List<MuscleGroupModel> _merge(
    List<MuscleGroupModel> base,
    List<MuscleGroupModel> overlay,
  ) {
    String key(String name) => name.trim().toLowerCase();

    // Flatten the overlay so a document can override an exercise regardless of
    // which muscle group Firestore filed it under.
    final overrides = <String, ExerciseModel>{};
    for (final group in overlay) {
      for (final exercise in group.exercises) {
        overrides[key(exercise.name)] = exercise;
      }
    }

    final used = <String>{};
    final merged = <MuscleGroupModel>[];

    for (final group in base) {
      final exercises = <ExerciseModel>[];
      for (final exercise in group.exercises) {
        final k = key(exercise.name);
        final override = overrides[k];
        if (override != null) {
          used.add(k);
          exercises.add(override);
        } else {
          exercises.add(exercise);
        }
      }
      merged.add(
        MuscleGroupModel(
          muscleGroup: group.muscleGroup,
          muscleGroupAr: group.muscleGroupAr,
          image: group.image,
          exercises: exercises,
        ),
      );
    }

    // Whatever the overlay held that the asset has no exercise for is genuinely
    // new — file it under its own muscle group, creating the group if needed.
    for (final group in overlay) {
      for (final exercise in group.exercises) {
        if (used.contains(key(exercise.name))) continue;
        final index = merged.indexWhere(
          (m) => key(m.muscleGroup) == key(group.muscleGroup),
        );
        if (index == -1) {
          merged.add(
            MuscleGroupModel(
              muscleGroup: group.muscleGroup,
              muscleGroupAr: group.muscleGroupAr,
              image: group.image,
              exercises: [exercise],
            ),
          );
        } else {
          merged[index].exercises.add(exercise);
        }
      }
    }

    return merged;
  }

  Future<List<MuscleGroupModel>> _loadExercisesFromFirestore() async {
    try {
      final snapshot = await _firestore
          .collection('exercises')
          .orderBy('sortIndex')
          .get();
      if (snapshot.docs.isEmpty) return [];

      final grouped = <String, List<ExerciseModel>>{};
      final groupImages = <String, String>{};
      final groupNamesAr = <String, String>{};

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final exercise = ExerciseModel.fromJson(data);
        final group =
            data['MuscleGroup'] as String? ?? exercise.targetMuscleGroup;
        grouped.putIfAbsent(group, () => []).add(exercise);
        groupImages[group] =
            data['Image'] as String? ?? groupImages[group] ?? '';
        groupNamesAr[group] =
            data['MuscleGroupAr'] as String? ?? groupNamesAr[group] ?? '';
      }

      return grouped.entries.map((entry) {
        return MuscleGroupModel(
          muscleGroup: entry.key,
          muscleGroupAr: groupNamesAr[entry.key],
          image: groupImages[entry.key] ?? '',
          exercises: entry.value,
        );
      }).toList();
    } catch (e) {
      debugPrint('Error loading Firestore exercises: $e');
      return [];
    }
  }

  Future<List<MuscleGroupModel>> _loadExercisesFromAsset() async {
    try {
      final String response = await rootBundle.loadString(
        'assets/data/all_exercises.json',
      );
      // all_exercises.json is ~2.2 MB. Decoding + mapping it on the UI isolate
      // blocked the main thread long enough to drop hundreds of frames at
      // startup ("Skipped 403 frames" in the logs) — the app was frozen, even
      // the loading spinner stopped animating. compute() moves the work to a
      // background isolate so the UI keeps rendering while it parses.
      //
      // This does NOT make parsing faster (it's marginally slower, since the
      // result must be copied between isolates). It stops it from freezing
      // the app, which is what was actually being felt.
      return await compute(_parseMuscleGroups, response);
    } catch (e) {
      debugPrint('Error loading exercises: $e');
      return [];
    }
  }
}

/// Runs on a background isolate — must stay top-level and must not touch any
/// state from the main isolate (they don't share memory).
List<MuscleGroupModel> _parseMuscleGroups(String rawJson) {
  final List<dynamic> data = json.decode(rawJson) as List<dynamic>;
  return data
      .map((e) => MuscleGroupModel.fromJson(e as Map<String, dynamic>))
      .toList();
}

final exercisesRepositoryProvider = Provider<ExercisesRepository>((ref) {
  return ExercisesRepository();
});

final allExercisesProvider = FutureProvider<List<MuscleGroupModel>>((
  ref,
) async {
  // keepAlive: parsed once, never re-parsed on rebuild.
  ref.keepAlive();
  final repository = ref.watch(exercisesRepositoryProvider);
  return repository.loadExercises();
});
