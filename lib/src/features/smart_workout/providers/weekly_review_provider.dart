import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/report_error.dart';
import '../../auth/data/auth_repository.dart';
import '../data/training_repository.dart';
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
///   * a current injury (health check) → "how is it?": worse → see a doctor
///     and the coach is told (functions: onWeeklyReviewWritten); better two
///     weeks running → the plan offers to bring its movements back
///     gradually ([injuryBetterTwiceProvider]);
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
    this.muscles = const {},
    this.injuryStatus = '',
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

  /// Per catalog muscle ('Chest', 'Back', …), from the log: the week's
  /// working sets, whether its lifts went up / held / slipped, and its
  /// exercises that held flat. Read by the server's muscle-level rules
  /// (functions: onWeeklyReviewWritten).
  final Map<String, MuscleWeek> muscles;

  final DateTime? createdAt;

  /// How the player's current injury went this week: 'better' | 'same' |
  /// 'worse', or '' (no injury, or a review from before this was asked).
  final String injuryStatus;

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
      muscles: MuscleWeek.mapFrom(m['muscles']),
      injuryStatus:
          m['injuryStatus'] is String ? m['injuryStatus'] as String : '',
    );
  }
}

/// The answers to «كيف إصابتك؟».
const kInjuryStatuses = ['better', 'same', 'worse'];

/// One muscle's week, from the log.
class MuscleWeek {
  const MuscleWeek({
    required this.trend,
    required this.sets,
    this.stalled = const [],
  });

  /// 'up' | 'flat' | 'down' | 'unknown'.
  final String trend;

  /// Working sets done (not skipped).
  final int sets;

  /// Its exercises whose best set neither rose nor fell this week.
  final List<String> stalled;

  Map<String, dynamic> toJson() => {
        'trend': trend,
        'sets': sets,
        if (stalled.isNotEmpty) 'stalled': stalled,
      };

  static Map<String, MuscleWeek> mapFrom(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, MuscleWeek>{};
    raw.forEach((k, v) {
      if (v is! Map) return;
      out['$k'] = MuscleWeek(
        trend: v['trend'] is String ? v['trend'] as String : 'unknown',
        sets: (v['sets'] as num?)?.toInt() ?? 0,
        stalled: v['stalled'] is List
            ? (v['stalled'] as List).whereType<String>().toList()
            : const [],
      );
    });
    return out;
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

WeeklyReview? _first(List<TrainingRecord> q) =>
    q.isEmpty ? null : WeeklyReview.fromMap(q.first.id, q.first.data);

/// The most recent check-in, live.
final latestWeeklyReviewProvider = StreamProvider<WeeklyReview?>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(null);
  return ref
      .watch(trainingRepositoryProvider)
      .watchUserRecords(uid, 'weeklyReviews', orderBy: 'createdAt', limit: 1)
      .map(_first)
      .handleError((Object e) => logIgnoredError(e, 'workout.weeklyReview.watch'));
});

/// The player's last eight check-ins, newest first (the cycle review reads
/// the ones inside its block).
final recentWeeklyReviewsProvider = StreamProvider<List<WeeklyReview>>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(const []);
  return ref
      .watch(trainingRepositoryProvider)
      .watchUserRecords(uid, 'weeklyReviews', orderBy: 'weekStart', limit: 8)
      .map((q) => [for (final d in q) WeeklyReview.fromMap(d.id, d.data)])
      .handleError((Object e) => logIgnoredError(e, 'workout.weeklyReview.watch'));
});

/// A player's most recent check-in, for their coach.
final playerLatestWeeklyReviewProvider =
    StreamProvider.family<WeeklyReview?, String>((ref, uid) => ref
        .watch(trainingRepositoryProvider)
        .watchUserRecords(uid, 'weeklyReviews', orderBy: 'createdAt', limit: 1)
        .map(_first)
        .handleError((Object e) => logIgnoredError(e, 'workout.weeklyReview.watch')));

/// One muscle's status from the weekly reviews, written by the server
/// (functions: onWeeklyReviewWritten): 'progress' | 'steady' | 'watch' |
/// 'plateau' | 'strain'.
class MuscleSignal {
  const MuscleSignal({
    required this.status,
    required this.trend,
    required this.sets,
  });

  final String status;
  final String trend;
  final int sets;
}

/// A player's muscle statuses after their latest weekly review.
final playerTrainingSignalsProvider =
    StreamProvider.family<Map<String, MuscleSignal>, String>((ref, uid) =>
        ref
            .watch(trainingRepositoryProvider)
            .watchUserRecord(uid, 'trainingSignals', 'latest')
            .map((d) {
              final raw = d?['muscles'];
              if (raw is! Map) return const <String, MuscleSignal>{};
              final out = <String, MuscleSignal>{};
              raw.forEach((k, v) {
                if (v is! Map) return;
                out['$k'] = MuscleSignal(
                  status: v['status'] is String ? v['status'] as String : '',
                  trend: v['trend'] is String ? v['trend'] as String : '',
                  sets: (v['sets'] as num?)?.toInt() ?? 0,
                );
              });
              return out;
            })
            .handleError((Object e) => logIgnoredError(e, 'workout.weeklyReview.watch')));

/// The player's injury has been better two weekly check-ins running, both
/// since it was reported: time to offer bringing its movements back
/// gradually. [since] is when the injury was reported (HealthScreen.at).
bool injuryBetterTwice(List<WeeklyReview> newestFirst, DateTime? since) {
  if (newestFirst.length < 2) return false;
  for (final r in newestFirst.take(2)) {
    if (r.injuryStatus != 'better') return false;
    final at = r.createdAt;
    if (since != null && at != null && at.isBefore(since)) return false;
  }
  return true;
}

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
/// before (best estimated one-rep max per exercise, Epley) — overall and per
/// muscle. [muscleOf] maps an exercise name to its catalog muscle; a logged
/// `muscleGroup` is the fallback.
({int done, String trend, Map<String, MuscleWeek> muscles}) weekFromLog(
  List<CompletedSession> history,
  DateTime saturday, {
  Map<String, String> muscleOf = const {},
}) {
  final end = saturday.add(const Duration(days: 7));
  final before = saturday.subtract(const Duration(days: 21));
  int done = 0;
  final thisWeek = <String, double>{};
  final earlier = <String, double>{};
  final muscleFor = <String, String>{};
  final setsOf = <String, int>{};

  void collect(CompletedSession s, Map<String, double> into, {bool count = false}) {
    for (final e in s.exercisesLog ?? const []) {
      if (e is! Map) continue;
      final name = e['name'];
      final sets = e['sets'];
      if (name is! String || sets is! List) continue;
      final logged = e['muscleGroup'];
      final muscle = muscleOf[name] ?? (logged is String ? logged : null);
      if (muscle != null && muscle.isNotEmpty) muscleFor[name] = muscle;
      for (final st in sets) {
        if (st is! Map || st['skipped'] == true) continue;
        if (count && muscle != null && muscle.isNotEmpty) {
          setsOf[muscle] = (setsOf[muscle] ?? 0) + 1;
        }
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
      collect(s, thisWeek, count: true);
    } else if (!t.isBefore(before) && t.isBefore(saturday)) {
      collect(s, earlier);
    }
  }

  String verdict(int up, int down, int compared) => compared == 0
      ? 'unknown'
      : up > down
          ? 'up'
          : down > up
              ? 'down'
              : 'flat';

  int up = 0, down = 0, compared = 0;
  final perMuscle = <String, ({int up, int down, int compared})>{};
  final stalled = <String, List<String>>{};
  for (final e in thisWeek.entries) {
    final prev = earlier[e.key];
    if (prev == null || prev <= 0) continue;
    compared++;
    final change = (e.value - prev) / prev;
    final isUp = change > 0.02;
    final isDown = change < -0.03;
    if (isUp) {
      up++;
    } else if (isDown) {
      down++;
    }
    final m = muscleFor[e.key];
    if (m == null) continue;
    final c = perMuscle[m] ?? (up: 0, down: 0, compared: 0);
    perMuscle[m] = (
      up: c.up + (isUp ? 1 : 0),
      down: c.down + (isDown ? 1 : 0),
      compared: c.compared + 1,
    );
    if (!isUp && !isDown) (stalled[m] ??= []).add(e.key);
  }

  final muscles = <String, MuscleWeek>{
    for (final m in setsOf.keys)
      m: MuscleWeek(
        trend: perMuscle[m] == null
            ? 'unknown'
            : verdict(perMuscle[m]!.up, perMuscle[m]!.down,
                perMuscle[m]!.compared),
        sets: setsOf[m]!,
        stalled: stalled[m] ?? const [],
      ),
  };
  return (done: done, trend: verdict(up, down, compared), muscles: muscles);
}

class WeeklyReviewRepository {
  WeeklyReviewRepository(this._training);

  final TrainingRepository _training;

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
    Map<String, MuscleWeek> muscles = const {},
    String injuryStatus = '',
  }) {
    return _training.setUserRecord(uid, 'weeklyReviews', weekKeyOf(saturday), {
      'weekStart': weekKeyOf(saturday),
      'sleepBucket': sleepBucket,
      'energy': energy,
      'soreness': soreness,
      'painRegion': painRegion,
      'sessionsDone': sessionsDone,
      'sessionsPlanned': sessionsPlanned,
      'trend': trend,
      'muscles': {for (final e in muscles.entries) e.key: e.value.toJson()},
      if (injuryStatus.isNotEmpty) 'injuryStatus': injuryStatus,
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
    Provider<WeeklyReviewRepository>(
        (ref) => WeeklyReviewRepository(ref.watch(trainingRepositoryProvider)));
