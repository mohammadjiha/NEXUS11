import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../user/data/user_repository.dart' show firestoreProvider;
import '../models/exercise_prefs.dart';
import '../models/exercise_slug.dart';

final exercisePrefsRepositoryProvider = Provider<ExercisePrefsRepository>(
  (ref) => ExercisePrefsRepository(ref.watch(firestoreProvider)),
);

final gymMissingRepositoryProvider = Provider<GymMissingRepository>(
  (ref) => GymMissingRepository(ref.watch(firestoreProvider)),
);

/// A player's exclusions: users/{uid}/appData/exercise_prefs.
class ExercisePrefsRepository {
  ExercisePrefsRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _prefsDoc(String uid) =>
      _db.collection('users').doc(uid).collection('appData').doc('exercise_prefs');

  /// [uid]'s exclusions, live. A read error means nothing is excluded.
  Stream<ExercisePrefs> watchPrefs(String uid) => _prefsDoc(uid)
      .snapshots()
      .map((d) => ExercisePrefs.fromMap(d.data()))
      .handleError(
          (Object e) => logIgnoredError(e, 'workout.exercisePrefs.watch'));

  /// Takes [name] out of the player's plan for good (until restored).
  Future<void> exclude(
    String uid,
    String name, {
    required String reason,
    String region = '',
  }) =>
      _prefsDoc(uid).set({
        'excluded': {
          exerciseSlug(name): {
            'name': name,
            'reason': reason,
            'region': region,
            'at': FieldValue.serverTimestamp(),
          },
        },
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  /// Puts [name] back into the pool the plan picks from.
  Future<void> restore(String uid, String name) =>
      _prefsDoc(uid).update({
        FieldPath(['excluded', exerciseSlug(name)]): FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// Keeps the movements that load [regionId] out of the plan for
  /// [days] days.
  Future<void> avoidRegion(
    String uid,
    String regionId, {
    int days = kAvoidRegionDays,
  }) =>
      _prefsDoc(uid).set({
        'avoid': {
          regionId: Timestamp.fromDate(
            DateTime.now().add(Duration(days: days)),
          ),
        },
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  /// Ends the rest for [regionId] early.
  Future<void> clearRegion(String uid, String regionId) =>
      _prefsDoc(uid).update({
        FieldPath(['avoid', regionId]): FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
}

/// "Not at this gym" votes: gyms/{gymId}/missing_exercises/{slug}.
class GymMissingRepository {
  GymMissingRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _missingCol(String gymId) =>
      _db.collection('gyms').doc(gymId).collection('missing_exercises');

  /// Every report at [gymId], live, as (slug, fields).
  Stream<List<({String id, Map<String, dynamic> data})>> watchMissing(
          String gymId) =>
      _missingCol(gymId)
          .snapshots()
          .map((s) => [for (final d in s.docs) (id: d.id, data: d.data())]);

  /// The signed-in member says [name] isn't at [gymId]. Voting twice is a
  /// no-op (the rules refuse it; the error is reported, not thrown).
  Future<void> vote(String gymId, String uid, String name) async {
    try {
      await _missingCol(gymId).doc(exerciseSlug(name)).set({
        'name': name,
        'voters': FieldValue.arrayUnion([uid]),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e, st) {
      reportSilentError(e, st, 'workout.exercisePrefs.vote');
    }
  }

  /// Staff: "it IS here" — clears the votes so it comes back to plans.
  Future<void> clear(String gymId, String slug) =>
      _missingCol(gymId).doc(slug).delete();
}
