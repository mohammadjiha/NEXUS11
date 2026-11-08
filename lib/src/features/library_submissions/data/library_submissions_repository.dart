import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';

import '../../auth/data/auth_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../../gym/models/muscle_group_model.dart';

/// A suggested exercise or food, as `librarySubmissions/{id}` stores it.
///
/// Written only by the submitLibraryItem / reviewLibrarySubmission Cloud
/// Functions — the rules give the app read access to its own, nothing more.
class LibrarySubmission {
  LibrarySubmission({
    required this.id,
    required this.kind,
    required this.status,
    required this.uid,
    required this.submitterName,
    required this.submitterRole,
    required this.item,
    this.createdAt,
    this.reviewedAt,
    this.rejectReason,
  });

  final String id;

  /// 'exercise' or 'food'.
  final String kind;

  /// 'pending', 'approved' or 'rejected'.
  final String status;
  final String uid;
  final String submitterName;
  final String submitterRole;

  /// The library fields: all_exercises.json keys for an exercise, `foods`
  /// keys for a food.
  final Map<String, dynamic> item;
  final DateTime? createdAt;
  final DateTime? reviewedAt;
  final String? rejectReason;

  bool get isExercise => kind == 'exercise';
  bool get isPending => status == 'pending';

  String displayName(bool isAr) {
    final en = (isExercise ? item['Name'] : item['name']) as String? ?? '';
    final ar = (isExercise ? item['NameAr'] : item['nameAr']) as String? ?? '';
    if (isAr && ar.trim().isNotEmpty) return ar;
    return en.trim().isNotEmpty ? en : ar;
  }

  factory LibrarySubmission.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data() ?? const <String, dynamic>{};
    DateTime? date(Object? v) => v is Timestamp ? v.toDate() : null;
    return LibrarySubmission(
      id: doc.id,
      kind: d['kind'] as String? ?? 'exercise',
      status: d['status'] as String? ?? 'pending',
      uid: d['uid'] as String? ?? '',
      submitterName: d['submitterName'] as String? ?? '',
      submitterRole: d['submitterRole'] as String? ?? '',
      item: Map<String, dynamic>.from(d['item'] as Map? ?? const {}),
      createdAt: date(d['createdAt']),
      reviewedAt: date(d['reviewedAt']),
      rejectReason: d['rejectReason'] as String?,
    );
  }
}

class LibrarySubmissionsRepository {
  LibrarySubmissionsRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _db = firestore ?? FirebaseFirestore.instance,
        _fn = functions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFirestore _db;
  final FirebaseFunctions _fn;

  CollectionReference<Map<String, dynamic>> get _subs =>
      _db.collection('librarySubmissions');

  /// Sends a suggestion. Returns its id. A refusal — blocked word, duplicate,
  /// too many pending — throws [LibrarySubmissionException] with the
  /// server's Arabic message, ready to show as is.
  Future<String> submit({
    required String kind,
    required Map<String, dynamic> item,
  }) async {
    try {
      final res = await _fn
          .httpsCallable('submitLibraryItem')
          .call<Map<String, dynamic>>({'kind': kind, 'item': item});
      return (res.data['id'] as String?) ?? '';
    } on FirebaseFunctionsException catch (e) {
      throw LibrarySubmissionException.from(e);
    }
  }

  /// Super admin: approve (optionally with the item as edited at review) or
  /// reject with a reason the author will read.
  Future<void> review({
    required String id,
    required bool approve,
    Map<String, dynamic>? item,
    String? reason,
  }) async {
    try {
      await _fn.httpsCallable('reviewLibrarySubmission').call<dynamic>({
        'id': id,
        'decision': approve ? 'approve' : 'reject',
        'item': ?item,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      });
    } on FirebaseFunctionsException catch (e) {
      throw LibrarySubmissionException.from(e);
    }
  }

  Stream<List<LibrarySubmission>> watchMine(String uid) => _subs
      .where('uid', isEqualTo: uid)
      .snapshots()
      .map((s) => _sorted(s.docs.map(LibrarySubmission.fromDoc)));

  Stream<List<LibrarySubmission>> watchPending() => _subs
      .where('status', isEqualTo: 'pending')
      .snapshots()
      .map((s) => _sorted(s.docs.map(LibrarySubmission.fromDoc)));

  /// The super admin's own blocked words (moderation/library), added to the
  /// server's built-in list.
  Stream<List<String>> watchBlockedWords() => _db
      .collection('moderation')
      .doc('library')
      .snapshots()
      .map((s) => ((s.data()?['blockedWords'] as List?) ?? const [])
          .map((e) => '$e')
          .toList());

  Future<void> saveBlockedWords(List<String> words) => _db
      .collection('moderation')
      .doc('library')
      .set({
        'blockedWords': words,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  /// Newest first. Sorted here rather than with orderBy, which would need a
  /// composite index next to each where().
  static List<LibrarySubmission> _sorted(Iterable<LibrarySubmission> list) =>
      list.toList()
        ..sort((a, b) => (b.createdAt ?? DateTime(0))
            .compareTo(a.createdAt ?? DateTime(0)));
}

class LibrarySubmissionException implements Exception {
  LibrarySubmissionException(this.message);
  final String message;

  factory LibrarySubmissionException.from(FirebaseFunctionsException e) {
    final m = e.message?.trim() ?? '';
    // The server's own refusals are already Arabic sentences for the user.
    if (m.isNotEmpty && RegExp('[\u0600-\u06FF]').hasMatch(m)) {
      return LibrarySubmissionException(m);
    }
    return LibrarySubmissionException(switch (e.code) {
      'unauthenticated' => L.t('Sign in first', 'سجّل الدخول أولاً'),
      'permission-denied' => L.t("You don't have permission for this", 'ما عندك صلاحية لهالإجراء'),
      'unavailable' || 'deadline-exceeded' => L.t('Connection problem — try again', 'في مشكلة بالاتصال، جرّب كمان مرة'),
      _ => L.t("Couldn't send it — try again", 'ما زبط الإرسال، جرّب كمان مرة'),
    });
  }

  @override
  String toString() => message;
}

final librarySubmissionsRepositoryProvider =
    Provider<LibrarySubmissionsRepository>((ref) {
  return LibrarySubmissionsRepository();
});

/// The signed-in user's own suggestions, every status.
final mySubmissionsProvider =
    StreamProvider.autoDispose<List<LibrarySubmission>>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(const []);
  return ref.watch(librarySubmissionsRepositoryProvider).watchMine(uid);
});

/// Super admin: the queue.
final pendingSubmissionsProvider =
    StreamProvider.autoDispose<List<LibrarySubmission>>((ref) {
  return ref.watch(librarySubmissionsRepositoryProvider).watchPending();
});

/// The exercises this user suggested and may already use, grouped like the
/// library (users/{uid}/customExercises, written by submitLibraryItem).
///
/// Kept OUT of allExercisesProvider on purpose: that one feeds the plan
/// engine, and an exercise nobody has reviewed must not be put into anyone's
/// generated plan — the author's included. The library screen and the
/// name lookup (video, details) merge it in; nothing else sees it.
final myCustomExercisesProvider =
    StreamProvider<List<MuscleGroupModel>>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(const []);
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('customExercises')
      .snapshots()
      .map((s) {
    final byGroup = <String, MuscleGroupModel>{};
    for (final d in s.docs) {
      final data = d.data();
      final group = data['MuscleGroup'] as String? ?? 'Other';
      byGroup
          .putIfAbsent(
            group,
            () => MuscleGroupModel(
              muscleGroup: group,
              muscleGroupAr: data['MuscleGroupAr'] as String?,
              image: '',
              exercises: [],
            ),
          )
          .exercises
          .add(ExerciseModel.fromJson(data));
    }
    return byGroup.values.toList();
  }).handleError((_) => const <MuscleGroupModel>[]);
});

/// Names (lower-cased) of [myCustomExercisesProvider], to badge them
/// «بانتظار الموافقة» in the library list.
final myCustomExerciseNamesProvider = Provider<Set<String>>((ref) {
  final groups = ref.watch(myCustomExercisesProvider).asData?.value ?? const [];
  return {
    for (final g in groups)
      for (final e in g.exercises) e.name.toLowerCase().trim(),
  };
});
