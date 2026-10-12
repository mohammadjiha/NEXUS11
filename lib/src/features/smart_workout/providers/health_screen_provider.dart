import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';

/// The short health check before an automatic plan (pre-participation
/// screening). The app does not diagnose anything: a "yes" to any question
/// stops the AUTOMATIC plan and hands the player to their coach, who looks
/// at it and either clears them or builds their plan by hand.
///
/// On users/{uid}:
///   healthScreen     { answers: {id: bool}, flagged, at }  — the player's
///                    own answers (self-editable in firestore.rules);
///   healthClearance  { at, byUid, byName }                 — the coach's
///                    "reviewed, the automatic plan may go ahead"; only gym
///                    staff and the super admin can write it.
/// A clearance counts only if it is newer than the answers: answering again
/// with a "yes" asks for a fresh look.
class HealthScreen {
  const HealthScreen({
    required this.answers,
    required this.at,
    required this.clearedAt,
    required this.clearedBy,
  });

  /// Question ids, in the order they are asked.
  static const questions = ['heart', 'symptoms', 'injury', 'meds', 'other'];

  final Map<String, bool> answers;
  final DateTime? at;
  final DateTime? clearedAt;
  final String clearedBy;

  bool get answered => answers.isNotEmpty;
  bool get flagged => answers.values.any((v) => v);

  /// A "yes" nobody has looked at since it was given.
  bool get needsReview {
    if (!flagged) return false;
    final c = clearedAt;
    if (c == null) return true;
    final a = at;
    return a != null && c.isBefore(a);
  }

  static const empty = HealthScreen(
    answers: {},
    at: null,
    clearedAt: null,
    clearedBy: '',
  );

  factory HealthScreen.fromUserDoc(Map<String, dynamic>? d) {
    if (d == null) return empty;
    final hs = d['healthScreen'];
    final hc = d['healthClearance'];
    final answers = <String, bool>{};
    DateTime? at;
    if (hs is Map) {
      final raw = hs['answers'];
      if (raw is Map) {
        raw.forEach((k, v) {
          if (v is bool) answers['$k'] = v;
        });
      }
      final t = hs['at'];
      if (t is Timestamp) at = t.toDate();
    }
    DateTime? clearedAt;
    var clearedBy = '';
    if (hc is Map) {
      final t = hc['at'];
      if (t is Timestamp) clearedAt = t.toDate();
      if (hc['byName'] is String) clearedBy = hc['byName'] as String;
    }
    return HealthScreen(
      answers: answers,
      at: at,
      clearedAt: clearedAt,
      clearedBy: clearedBy,
    );
  }
}

Stream<HealthScreen> _watch(String uid) => FirebaseFirestore.instance
    .collection('users')
    .doc(uid)
    .snapshots()
    .map((s) => HealthScreen.fromUserDoc(s.data()))
    .handleError((Object _) {});

/// The signed-in player's screening.
final healthScreenProvider = StreamProvider<HealthScreen>((ref) {
  final uid = ref.watch(authStateProvider).asData?.value?.uid;
  if (uid == null) return Stream.value(HealthScreen.empty);
  return _watch(uid);
});

/// A player's screening, for their coach.
final playerHealthScreenProvider =
    StreamProvider.family<HealthScreen, String>((ref, uid) => _watch(uid));

/// The automatic plan is on hold for the signed-in player.
final autoPlanOnHoldProvider = Provider<bool>((ref) =>
    ref.watch(healthScreenProvider).asData?.value.needsReview ?? false);

class HealthScreenRepository {
  const HealthScreenRepository();

  Future<void> saveAnswers(String uid, Map<String, bool> answers) =>
      FirebaseFirestore.instance.collection('users').doc(uid).update({
        'healthScreen': {
          'answers': answers,
          'flagged': answers.values.any((v) => v),
          'at': FieldValue.serverTimestamp(),
        },
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// The coach has looked at the answers and the automatic plan may run.
  Future<void> clear(
    String playerUid, {
    required String byUid,
    required String byName,
  }) =>
      FirebaseFirestore.instance.collection('users').doc(playerUid).update({
        'healthClearance': {
          'at': FieldValue.serverTimestamp(),
          'byUid': byUid,
          'byName': byName,
        },
      });
}

final healthScreenRepositoryProvider =
    Provider<HealthScreenRepository>((_) => const HealthScreenRepository());
