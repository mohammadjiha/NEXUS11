import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../models/exercise_meta.dart';

/// exerciseMeta/{id}: the coach-reviewed facts about each exercise (see
/// [ExerciseMeta]). Everyone signed in reads it; only the super admin writes
/// it (firestore.rules).
CollectionReference<Map<String, dynamic>> get _col =>
    FirebaseFirestore.instance.collection('exerciseMeta');

Map<String, ExerciseMeta> _byName(QuerySnapshot<Map<String, dynamic>> q) => {
      for (final d in q.docs)
        if ((d.data()['name'] as String? ?? '').isNotEmpty)
          d.data()['name'] as String: ExerciseMeta.fromJson(d.data()),
    };

/// Every entry, drafts included — for the review screen.
final allExerciseMetaProvider =
    StreamProvider.autoDispose<Map<String, ExerciseMeta>>((ref) {
  return _col.snapshots().map(_byName);
});

/// Only what a coach has reviewed, by library name — the only entries the
/// plan engine and the session read.
final reviewedExerciseMetaProvider =
    StreamProvider<Map<String, ExerciseMeta>>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(const {});
  return _col
      .where('status', isEqualTo: 'reviewed')
      .snapshots()
      .map(_byName)
      .handleError((Object _) {});
});

class ExerciseMetaRepository {
  const ExerciseMetaRepository();

  /// Saves [drafts] as drafts — never over an entry that already exists.
  Future<int> addDrafts(
    Iterable<ExerciseMeta> drafts, {
    required Set<String> existing,
  }) async {
    var batch = FirebaseFirestore.instance.batch();
    var inBatch = 0;
    var added = 0;
    for (final m in drafts) {
      if (existing.contains(m.name)) continue;
      batch.set(_col.doc(ExerciseMeta.idFor(m.name)), {
        ...m.copyWith(reviewed: false).toJson(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      inBatch++;
      added++;
      if (inBatch == 400) {
        await batch.commit();
        batch = FirebaseFirestore.instance.batch();
        inBatch = 0;
      }
    }
    if (inBatch > 0) await batch.commit();
    return added;
  }

  /// Saves the coach's edits. [approve] marks it reviewed (who and when);
  /// otherwise it stays (or goes back to) a draft.
  Future<void> save(
    ExerciseMeta m, {
    required bool approve,
    required String byUid,
    required String byName,
  }) {
    return _col.doc(ExerciseMeta.idFor(m.name)).set({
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
    }, SetOptions(merge: true));
  }
}

final exerciseMetaRepositoryProvider =
    Provider<ExerciseMetaRepository>((_) => const ExerciseMetaRepository());
