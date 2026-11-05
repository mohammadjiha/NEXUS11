import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../auth/data/auth_repository.dart';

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

/// A body area the player said hurts, and the movements that load it.
///
/// [patterns] are WorkoutPlanEngine movement-pattern keys; [tokens] catch the
/// few named lifts no pattern covers. Kept conservative: enough is left for
/// every muscle to still be trained while the area rests.
class PainRegion {
  final String id;
  final String en;
  final String ar;
  final Set<String> patterns;
  final List<String> tokens;

  const PainRegion({
    required this.id,
    required this.en,
    required this.ar,
    this.patterns = const {},
    this.tokens = const [],
  });
}

const List<PainRegion> kPainRegions = [
  PainRegion(
    id: 'shoulder',
    en: 'Shoulder',
    ar: 'الكتف',
    patterns: {
      'overhead_press',
      'upright_row',
      'dip',
      'front_raise',
      'pullover',
    },
    tokens: ['behind the neck'],
  ),
  PainRegion(
    id: 'elbow',
    en: 'Elbow',
    ar: 'الكوع',
    patterns: {'tri_skull', 'tri_overhead', 'dip', 'curl_reverse'},
    tokens: ['close grip', 'close-grip'],
  ),
  PainRegion(
    id: 'wrist',
    en: 'Wrist',
    ar: 'الرسغ',
    patterns: {'wrist', 'curl_reverse'},
    tokens: ['front squat', 'push up', 'push-up'],
  ),
  PainRegion(
    id: 'lower_back',
    en: 'Lower back',
    ar: 'أسفل الظهر',
    patterns: {'hinge'},
    tokens: ['bent over', 'barbell squat', 'good morning'],
  ),
  PainRegion(
    id: 'hip',
    en: 'Hip',
    ar: 'الورك',
    patterns: {'lunge'},
    tokens: ['sumo'],
  ),
  PainRegion(
    id: 'knee',
    en: 'Knee',
    ar: 'الركبة',
    patterns: {'lunge', 'leg_extension'},
    tokens: ['jump', 'sissy'],
  ),
];

PainRegion? painRegionById(String id) {
  for (final r in kPainRegions) {
    if (r.id == id) return r;
  }
  return null;
}

/// How long a sore area is kept out of the plan.
const int kAvoidRegionDays = 14;

/// A stable map key for an exercise name.
String exerciseSlug(String name) {
  final s = name
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return s.isEmpty ? 'x${name.hashCode.abs()}' : s;
}

class ExcludedExercise {
  final String name;
  final String reason;
  final String region;
  final DateTime? at;

  const ExcludedExercise({
    required this.name,
    required this.reason,
    this.region = '',
    this.at,
  });
}

class ExercisePrefs {
  final Map<String, ExcludedExercise> excluded;
  final Map<String, DateTime> avoidUntil;

  const ExercisePrefs({
    this.excluded = const {},
    this.avoidUntil = const {},
  });

  static const ExercisePrefs empty = ExercisePrefs();

  factory ExercisePrefs.fromMap(Map<String, dynamic>? data) {
    if (data == null) return empty;
    final excluded = <String, ExcludedExercise>{};
    final rawEx = data['excluded'];
    if (rawEx is Map) {
      rawEx.forEach((key, value) {
        if (value is! Map) return;
        final name = value['name'];
        if (name is! String || name.isEmpty) return;
        final at = value['at'];
        excluded['$key'] = ExcludedExercise(
          name: name,
          reason: value['reason'] is String ? value['reason'] as String : '',
          region: value['region'] is String ? value['region'] as String : '',
          at: at is Timestamp ? at.toDate() : null,
        );
      });
    }
    final avoid = <String, DateTime>{};
    final rawAvoid = data['avoid'];
    if (rawAvoid is Map) {
      rawAvoid.forEach((key, value) {
        if (value is Timestamp) avoid['$key'] = value.toDate();
      });
    }
    return ExercisePrefs(excluded: excluded, avoidUntil: avoid);
  }

  /// Lower-case names of every excluded exercise.
  Set<String> get excludedNames =>
      {for (final e in excluded.values) e.name.toLowerCase()};

  /// Regions still being rested at [now].
  List<PainRegion> activeRegions(DateTime now) {
    final out = <PainRegion>[];
    for (final e in avoidUntil.entries) {
      if (!e.value.isAfter(now)) continue;
      final r = painRegionById(e.key);
      if (r != null) out.add(r);
    }
    return out;
  }

  Set<String> avoidPatterns(DateTime now) =>
      {for (final r in activeRegions(now)) ...r.patterns};

  Set<String> avoidTokens(DateTime now) =>
      {for (final r in activeRegions(now)) ...r.tokens};

  bool get isEmpty =>
      excluded.isEmpty && activeRegions(DateTime.now()).isEmpty;
}

DocumentReference<Map<String, dynamic>> _prefsDoc(String uid) =>
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('appData')
        .doc('exercise_prefs');

Stream<ExercisePrefs> _watch(String uid) => _prefsDoc(uid)
    .snapshots()
    .map((d) => ExercisePrefs.fromMap(d.data()))
    .handleError((Object _) {}); // a read error = nothing excluded

/// The signed-in player's exclusions.
final exercisePrefsProvider = StreamProvider<ExercisePrefs>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(ExercisePrefs.empty);
  return _watch(uid);
});

/// A given player's exclusions — for the coach's view of that player's plan,
/// so it matches what the player sees.
final playerExercisePrefsProvider =
    StreamProvider.family<ExercisePrefs, String>((ref, uid) => _watch(uid));

class ExercisePrefsRepository {
  const ExercisePrefsRepository();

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

final exercisePrefsRepositoryProvider =
    Provider<ExercisePrefsRepository>((_) => const ExercisePrefsRepository());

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

CollectionReference<Map<String, dynamic>> _missingCol(String gymId) =>
    FirebaseFirestore.instance
        .collection('gyms')
        .doc(gymId)
        .collection('missing_exercises');

/// Every "missing" report in the signed-in user's gym, most votes first.
final gymMissingExercisesProvider =
    StreamProvider<List<MissingExercise>>((ref) {
  final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
  if (gymId == null || gymId.isEmpty) {
    return Stream.value(const <MissingExercise>[]);
  }
  return _missingCol(gymId).snapshots().map((snap) {
    final out = <MissingExercise>[];
    for (final d in snap.docs) {
      final data = d.data();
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
  }).handleError((Object _) {});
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

class GymMissingRepository {
  const GymMissingRepository();

  /// The signed-in member says [name] isn't at [gymId]. Voting twice is a
  /// no-op (the rules refuse it; the error is swallowed).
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

final gymMissingRepositoryProvider =
    Provider<GymMissingRepository>((_) => const GymMissingRepository());
