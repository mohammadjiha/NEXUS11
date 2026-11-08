import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/report_error.dart';
import '../../auth/data/auth_repository.dart';
import '../data/training_repository.dart';
import '../models/exercise_meta.dart';

/// exerciseMeta/{id}: the coach-reviewed facts about each exercise (see
/// [ExerciseMeta]). Everyone signed in reads it; only the super admin writes
/// it (firestore.rules).
Map<String, ExerciseMeta> _byName(List<Map<String, dynamic>> docs) => {
      for (final d in docs)
        if ((d['name'] as String? ?? '').isNotEmpty)
          d['name'] as String: ExerciseMeta.fromJson(d),
    };

/// Every entry, drafts included — for the review screen.
final allExerciseMetaProvider =
    StreamProvider.autoDispose<Map<String, ExerciseMeta>>((ref) {
  return ref.watch(trainingRepositoryProvider).watchExerciseMeta().map(_byName);
});

/// Only what a coach has reviewed, by library name — the only entries the
/// plan engine and the session read.
final reviewedExerciseMetaProvider =
    StreamProvider<Map<String, ExerciseMeta>>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(const {});
  return ref
      .watch(trainingRepositoryProvider)
      .watchExerciseMeta(reviewedOnly: true)
      .map(_byName)
      .handleError((Object e) => logIgnoredError(e, 'workout.exerciseMeta.watch'));
});

class ExerciseMetaRepository {
  ExerciseMetaRepository(this._training);

  final TrainingRepository _training;

  /// Saves [drafts] as drafts — never over an entry that already exists.
  Future<int> addDrafts(
    Iterable<ExerciseMeta> drafts, {
    required Set<String> existing,
  }) async {
    final byId = <String, Map<String, dynamic>>{
      for (final m in drafts)
        if (!existing.contains(m.name))
          ExerciseMeta.idFor(m.name): {
            ...m.copyWith(reviewed: false).toJson(),
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
    };
    await _training.addExerciseMeta(byId);
    return byId.length;
  }

  /// Saves the coach's edits. [approve] marks it reviewed (who and when);
  /// otherwise it stays (or goes back to) a draft.
  Future<void> save(
    ExerciseMeta m, {
    required bool approve,
    required String byUid,
    required String byName,
  }) {
    return _training.setExerciseMeta(ExerciseMeta.idFor(m.name), merge: true, {
      ...m.copyWith(reviewed: approve).toJson(),
      'updatedAt': FieldValue.serverTimestamp(),
      if (approve) ...{
        'reviewedBy': byUid,
        'reviewedByName': byName,
        'reviewedAt': FieldValue.serverTimestamp(),
      } else ...{
        'reviewedBy': FieldValue.delete(),
        'reviewedByName': FieldValue.delete(),
        'reviewedAt': FieldValue.delete(),
      },
    });
  }
}

final exerciseMetaRepositoryProvider =
    Provider<ExerciseMetaRepository>(
        (ref) => ExerciseMetaRepository(ref.watch(trainingRepositoryProvider)));
