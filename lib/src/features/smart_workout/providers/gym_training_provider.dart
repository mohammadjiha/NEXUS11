import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import 'exercise_prefs_provider.dart' show exerciseSlug;

// ─────────────────────────────────────────────────────────────────────────────
// The gym's own training facts, set by its owner or a coach.
//
// gyms/{gymId}/training/equipment: { absent: [lower-case equipment…],
//   updatedAt, updatedBy }
//   «أجهزة النادي» — what the gym does NOT have. Nothing listed = everything
//   is there, so a gym that never opens the screen loses nothing. The plan
//   leaves out what needs a missing piece (TrainingProfile.gymAbsent).
//
// gyms/{gymId}/exercise_alternatives/{slug}: { name, alternatives: [names],
//   updatedAt, updatedBy }
//   «بدائل النادي» — for an exercise, what a coach of this gym says to do
//   instead (the same movement on what the floor has). Offered first when a
//   player swaps it (ExerciseSwapSheet).
//
// Members read both; staff of the gym write them (firestore.rules).
// ─────────────────────────────────────────────────────────────────────────────

/// Pieces of equipment a gym can say it lacks, as the library writes them
/// (lower case), with their names. Bodyweight is never missing.
const List<(String, String, String)> kGymEquipment = [
  ('barbell', 'Barbell', 'بار حديد'),
  ('dumbbell', 'Dumbbells', 'دمبلز'),
  ('machine', 'Machines', 'أجهزة'),
  ('cable', 'Cable station', 'كيبل'),
  ('smith machine', 'Smith machine', 'سميث'),
  ('bench', 'Benches', 'بنشات'),
  ('ez bar', 'EZ bar', 'بار EZ'),
  ('trap bar', 'Trap bar', 'تراب بار'),
  ('kettle bells', 'Kettlebells', 'كيتل بل'),
  ('bands', 'Resistance bands', 'حبال مطاطية'),
  ('landmine', 'Landmine', 'لاندماين'),
  ('sled', 'Sled', 'زلاجة'),
  ('rings', 'Rings', 'حلقات'),
  ('medicine ball', 'Medicine ball', 'كرة طبية'),
  ('exercise ball', 'Exercise ball', 'كرة تمارين'),
  ('box', 'Plyo box', 'صندوق قفز'),
];

/// Most alternatives one exercise keeps.
const int kMaxGymAlternatives = 8;

DocumentReference<Map<String, dynamic>> _equipmentDoc(String gymId) =>
    FirebaseFirestore.instance
        .collection('gyms')
        .doc(gymId)
        .collection('training')
        .doc('equipment');

CollectionReference<Map<String, dynamic>> _altCol(String gymId) =>
    FirebaseFirestore.instance
        .collection('gyms')
        .doc(gymId)
        .collection('exercise_alternatives');

final _myGymIdProvider = Provider<String?>((ref) {
  final id = ref.watch(currentUserModelProvider).asData?.value?.gymId;
  return id == null || id.isEmpty ? null : id;
});

/// What the signed-in user's gym said it doesn't have (lower case).
final gymAbsentEquipmentProvider = StreamProvider<Set<String>>((ref) {
  final gymId = ref.watch(_myGymIdProvider);
  if (gymId == null) return Stream.value(const <String>{});
  return _equipmentDoc(gymId).snapshots().map((d) {
    final list = d.data()?['absent'];
    return list is List
        ? {for (final x in list) if (x is String) x.toLowerCase()}
        : const <String>{};
  }).handleError((Object _) {});
});

/// The gym's alternatives, by lower-case exercise name.
final gymAlternativesProvider =
    StreamProvider<Map<String, List<String>>>((ref) {
  final gymId = ref.watch(_myGymIdProvider);
  if (gymId == null) return Stream.value(const <String, List<String>>{});
  return _altCol(gymId).snapshots().map((snap) {
    final out = <String, List<String>>{};
    for (final d in snap.docs) {
      final name = d.data()['name'];
      final alts = d.data()['alternatives'];
      if (name is! String || alts is! List) continue;
      final list = [for (final a in alts) if (a is String && a.isNotEmpty) a];
      if (list.isNotEmpty) out[name.toLowerCase()] = list;
    }
    return out;
  }).handleError((Object _) {});
});

class GymTrainingRepository {
  const GymTrainingRepository();

  Future<void> setAbsent(String gymId, String uid, Set<String> absent) =>
      _equipmentDoc(gymId).set({
        'absent': absent.toList()..sort(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
      });

  /// [alternatives] empty removes the link.
  Future<void> setAlternatives(
    String gymId,
    String uid,
    String name,
    List<String> alternatives,
  ) {
    final doc = _altCol(gymId).doc(exerciseSlug(name));
    if (alternatives.isEmpty) return doc.delete();
    return doc.set({
      'name': name,
      'alternatives': alternatives.take(kMaxGymAlternatives).toList(),
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': uid,
    });
  }
}

final gymTrainingRepositoryProvider =
    Provider<GymTrainingRepository>((_) => const GymTrainingRepository());
