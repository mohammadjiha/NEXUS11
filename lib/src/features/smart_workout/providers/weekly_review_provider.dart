import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import 'coach_plan_provider.dart';
import 'split_setup_provider.dart';
import 'workout_history_provider.dart';

/// The weekly check-in: how the week went, from the player and from their
/// log. Stored at users/{uid}/weeklyReviews/{weekKey}, weekKey being the
/// Saturday that starts the Saturday–Friday week (yyyy-MM-dd).
///
/// What it changes:
///   * fatigue (poor sleep, low energy, or heavy soreness in two areas) →
///     the plan goes a notch lighter until a better week is reported — one
///     exercise fewer a day and one more rep kept in reserve
///     (TrainingProfile.lowRecovery) — and the server holds every "do more"
///     suggestion (functions: onWorkoutFeedback);
///   * new pain → that area is rested for two weeks, the same as the pain
///     button in a session (exercise_prefs avoidRegion);
///   * adherence and the performance trend are computed from the log, not
///     asked, and kept with the answers for the coach and for later
///     reviews.
class WeeklyReview {
  const WeeklyReview({
    required this.weekKey,
    required this.sleepBucket,
    required this.energy,
    required this.soreness,
    required this.painRegion,
    required this.sessionsDone,
    required this.sessionsPlanned,
    required this.trend,
    required this.createdAt,
  });

  final String weekKey;

  /// 0 = under 6 h, 1 = 6–7 h, 2 = 7–8 h, 3 = 8 h+.
  final int sleepBucket;

  /// 1 (drained) … 5 (fresh).
  final int energy;

  /// Area → 0 none, 1 some, 2 a lot. Areas: chest, back, shoulders, legs,
  /// arms.
  final Map<String, int> soreness;

  /// A pain region id (exercise_prefs kPainRegions) reported this week, or ''.
  final String painRegion;

  final int sessionsDone;
  final int sessionsPlanned;

  /// 'up' | 'flat' | 'down' | 'unknown' — from the log.
  final String trend;

  final DateTime? createdAt;

  /// A week to go easier after.
  bool get fatigue => isFatigued(
        sleepBucket: sleepBucket,
        energy: energy,
        soreness: soreness,
      );

  static bool isFatigued({
    required int sleepBucket,
    required int energy,
    required Map<String, int> soreness,
  }) =>
      sleepBucket == 0 ||
      energy <= 2 ||
      soreness.values.where((v) => v >= 2).length >= 2;

  factory WeeklyReview.fromMap(String id, Map<String, dynamic> m) {
    final sore = <String, int>{};
    final raw = m['soreness'];
    if (raw is Map) {
      raw.forEach((k, v) {
        if (v is num) sore['$k'] = v.toInt();
      });
    }
    final at = m['createdAt'];
    return WeeklyReview(
      weekKey: id,
      sleepBucket: (m['sleepBucket'] as num?)?.toInt() ?? -1,
      energy: (m['energy'] as num?)?.toInt() ?? 3,
      soreness: sore,
      painRegion: m['painRegion'] is String ? m['painRegion'] as String : '',
      sessionsDone: (m['sessionsDone'] as num?)?.toInt() ?? 0,
      sessionsPlanned: (m['sessionsPlanned'] as num?)?.toInt() ?? 0,
      trend: m['trend'] is String ? m['trend'] as String : 'unknown',
      createdAt: at is Timestamp ? at.toDate() : null,
    );
  }
}

// ── Weeks ─────────────────────────────────────────────────────────────────────

/// The Saturday that starts [d]'s Saturday–Friday week, at midnight.
DateTime weekStartSaturday(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  final sinceSat = (day.weekday - DateTime.saturday + 7) % 7;
  return day.subtract(Duration(days: sinceSat));
}

String weekKeyOf(DateTime saturday) =>
    '${saturday.year.toString().padLeft(4, '0')}-'
    '${saturday.month.toString().padLeft(2, '0')}-'
    '${saturday.day.toString().padLeft(2, '0')}';

/// The week a check-in is open for at [now]: the current one from Thursday
/// (its last two days), the one just ended until Monday; none on Tuesday
/// and Wednesday — too far from either end to remember it well.
DateTime? reviewWeekFor(DateTime now) {
  switch (now.weekday) {
    case DateTime.thursday:
    case DateTime.friday:
      return weekStartSaturday(now);
    case DateTime.saturday:
    case DateTime.sunday:
    case DateTime.monday:
      return weekStartSaturday(now).subtract(const Duration(days: 7));
    default:
      return null;
  }
}

// ── Providers ─────────────────────────────────────────────────────────────────

CollectionReference<Map<String, dynamic>> _reviews(String uid) =>
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('weeklyReviews');

/// The most recent check-in, live.
final latestWeeklyReviewProvider = StreamProvider<WeeklyReview?>((ref) {
  final uid = ref.watch(authStateProvider).asData?.value?.uid;
  if (uid == null) return Stream.value(null);
  return _reviews(uid)
      .orderBy('createdAt', descending: true)
      .limit(1)
      .snapshots()
      .map((q) => q.docs.isEmpty
          ? null
          : WeeklyReview.fromMap(q.docs.first.id, q.docs.first.data()))
      .handleError((Object _) {});
});

/// A player's most recent check-in, for their coach.
final playerLatestWeeklyReviewProvider =
    StreamProvider.family<WeeklyReview?, String>((ref, uid) => _reviews(uid)
        .orderBy('createdAt', descending: true)
        .limit(1)
        .snapshots()
        .map((q) => q.docs.isEmpty
            ? null
            : WeeklyReview.fromMap(q.docs.first.id, q.docs.first.data()))
        .handleError((Object _) {}));

/// The latest check-in called the week hard, and it is recent enough (eight
/// days) to still speak for now.
final recentFatigueProvider = Provider<bool>((ref) {
  final r = ref.watch(latestWeeklyReviewProvider).asData?.value;
  if (r == null || !r.fatigue) return false;
  final at = r.createdAt;
  return at != null &&
      DateTime.now().difference(at) < const Duration(days: 8);
});

/// The Saturday of the week waiting for a check-in, or null.
final weeklyReviewDueProvider = Provider<DateTime?>((ref) {
  final week = reviewWeekFor(DateTime.now());
  if (week == null) return null;
  // Only for someone actually following a plan — their own or a coach's.
  final setup = ref.watch(splitSetupDataProvider).value;
  final coach = ref.watch(planSourceProvider).asData?.value.isCoach ?? false;
  if (!coach && (setup == null || setup.experienceLevel.isEmpty)) return null;
  final latest = ref.watch(latestWeeklyReviewProvider);
  if (latest.isLoading) return null;
  if (latest.asData?.value?.weekKey == weekKeyOf(week)) return null;
  return week;
});

/// What the log says about the week starting [saturday]: sessions done, and
/// whether the lifts went up, held or slipped against the three weeks
/// before (best estimated one-rep max per exercise, Epley).
({int done, String trend}) weekFromLog(
  List<CompletedSession> history,
  DateTime saturday,
) {
  final end = saturday.add(const Duration(days: 7));
  final before = saturday.subtract(const Duration(days: 21));
  int done = 0;
  final thisWeek = <String, double>{};
  final earlier = <String, double>{};

  void collect(CompletedSession s, Map<String, double> into) {
    for (final e in s.exercisesLog ?? const []) {
      if (e is! Map) continue;
      final name = e['name'];
      final sets = e['sets'];
      if (name is! String || sets is! List) continue;
      for (final st in sets) {
        if (st is! Map || st['skipped'] == true) continue;
        final kg = double.tryParse('${st['kg']}') ?? 0;
        final reps = int.tryParse('${st['reps']}') ?? 0;
        if (kg <= 0 || reps <= 0) continue;
        final e1rm = kg * (1 + reps / 30);
        if (e1rm > (into[name] ?? 0)) into[name] = e1rm;
      }
    }
  }

  for (final s in history) {
    final t = s.timestamp;
    if (t == null) continue;
    if (!t.isBefore(saturday) && t.isBefore(end)) {
      done++;
      collect(s, thisWeek);
    } else if (!t.isBefore(before) && t.isBefore(saturday)) {
      collect(s, earlier);
    }
  }

  int up = 0, down = 0, compared = 0;
  for (final e in thisWeek.entries) {
    final prev = earlier[e.key];
    if (prev == null || prev <= 0) continue;
    compared++;
    final change = (e.value - prev) / prev;
    if (change > 0.02) {
      up++;
    } else if (change < -0.03) {
      down++;
    }
  }
  final trend = compared == 0
      ? 'unknown'
      : up > down
          ? 'up'
          : down > up
              ? 'down'
              : 'flat';
  return (done: done, trend: trend);
}

class WeeklyReviewRepository {
  const WeeklyReviewRepository();

  Future<void> save(
    String uid, {
    required DateTime saturday,
    required int sleepBucket,
    required int energy,
    required Map<String, int> soreness,
    required String painRegion,
    required int sessionsDone,
    required int sessionsPlanned,
    required String trend,
  }) {
    return _reviews(uid).doc(weekKeyOf(saturday)).set({
      'weekStart': weekKeyOf(saturday),
      'sleepBucket': sleepBucket,
      'energy': energy,
      'soreness': soreness,
      'painRegion': painRegion,
      'sessionsDone': sessionsDone,
      'sessionsPlanned': sessionsPlanned,
      'trend': trend,
      'fatigue': WeeklyReview.isFatigued(
        sleepBucket: sleepBucket,
        energy: energy,
        soreness: soreness,
      ),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}

final weeklyReviewRepositoryProvider =
    Provider<WeeklyReviewRepository>((_) => const WeeklyReviewRepository());
