import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../auth/data/auth_repository.dart';
import '../data/exercise_prefs_repository.dart';
import '../models/exercise_prefs.dart';

export '../data/exercise_prefs_repository.dart';
export '../models/exercise_prefs.dart';
export '../models/exercise_slug.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Exercises a player took OUT of the app's plan, and body areas to go easy on.
//
// Stored at users/{uid}/appData/exercise_prefs:
//   excluded: { <slug>: { name, reason, region, at } }
//   avoid:    { <regionId>: <Timestamp until> }
//
// The plan engine reads both through TrainingProfile: an excluded exercise is
// never picked again (the next-best one for that muscle takes its place), and
// while a region is being avoided the movements that load it are skipped.
// Only the app's own plan follows this — a coach's plan is the coach's call;
// they hear about pain through the post-workout feedback as before.
// ─────────────────────────────────────────────────────────────────────────────

/// Why an exercise left the plan.
abstract final class ExcludeReason {
  static const pain = 'pain';
  static const missing = 'missing'; // not at this gym
  static const manual = 'manual';
  // «ما بناسبني» (exercise_alternatives.dart): out for good, like the rest.
  static const hard = 'hard';
  static const dislike = 'dislike';
}

/// The signed-in player's exclusions.
final exercisePrefsProvider = StreamProvider<ExercisePrefs>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(ExercisePrefs.empty);
  return ref.watch(exercisePrefsRepositoryProvider).watchPrefs(uid);
});

/// A given player's exclusions — for the coach's view of that player's plan,
/// so it matches what the player sees.
final playerExercisePrefsProvider =
    StreamProvider.family<ExercisePrefs, String>(
        (ref, uid) => ref.watch(exercisePrefsRepositoryProvider).watchPrefs(uid));

// ─────────────────────────────────────────────────────────────────────────────
// "Not at this gym", for the whole gym.
//
// gyms/{gymId}/missing_exercises/{slug}: { name, voters: [uid…] }
// Each member can add only their own vote (firestore.rules). Once
// [kMissingVotesToHide] different members have said an exercise isn't on the
// floor, every app-made plan in that gym leaves it out. Staff clear the votes
// to bring it back.
// ─────────────────────────────────────────────────────────────────────────────

const int kMissingVotesToHide = 3;

class MissingExercise {
  final String slug;
  final String name;
  final int votes;
  final DateTime? updatedAt;

  const MissingExercise({
    required this.slug,
    required this.name,
    required this.votes,
    this.updatedAt,
  });

  bool get hidden => votes >= kMissingVotesToHide;
}

/// Every "missing" report in the signed-in user's gym, most votes first.
final gymMissingExercisesProvider =
    StreamProvider<List<MissingExercise>>((ref) {
  final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
  if (gymId == null || gymId.isEmpty) {
    return Stream.value(const <MissingExercise>[]);
  }
  return ref.watch(gymMissingRepositoryProvider).watchMissing(gymId).map((docs) {
    final out = <MissingExercise>[];
    for (final d in docs) {
      final data = d.data;
      final name = data['name'];
      if (name is! String || name.isEmpty) continue;
      final voters = data['voters'];
      final at = data['updatedAt'];
      out.add(MissingExercise(
        slug: d.id,
        name: name,
        votes: voters is List ? voters.length : 0,
        updatedAt: at is Timestamp ? at.toDate() : null,
      ));
    }
    out.sort((a, b) => b.votes.compareTo(a.votes));
    return out;
  }).handleError((Object e) => logIgnoredError(e, 'workout.gymMissing.watch'));
});

/// Lower-case names hidden for the whole gym.
final gymHiddenExerciseNamesProvider = Provider<Set<String>>((ref) {
  final list = ref.watch(gymMissingExercisesProvider).asData?.value ??
      const <MissingExercise>[];
  return {
    for (final m in list)
      if (m.hidden) m.name.toLowerCase(),
  };
});
