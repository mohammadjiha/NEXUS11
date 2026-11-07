import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/report_error.dart';
import '../../auth/data/auth_repository.dart';
import '../data/training_repository.dart';
import '../services/workout_plan_engine.dart';
import 'split_setup_provider.dart';
import 'weekly_review_provider.dart';
import 'workout_history_provider.dart';

/// The cycle review: once per training block (5 weeks — 4 building, 1
/// lighter), how the block went and what the next one should be.
///
/// Open from the block's lighter week until the end of the next block's
/// first week. Stored at users/{uid}/cycleReviews/{block}.
///
/// What it changes (own plan): the volume step for the coming blocks
/// (SplitSetupData.volumeStep), the exercises swapped out for the next block
/// (cycleSwapOut), and — if the player changes it — the training goal. The
/// assistance exercises change every block anyway; the main lifts stay so
/// progress shows. A coach's plan follows the coach: the answers are for
/// them to read.
class CycleReview {
  const CycleReview({
    required this.block,
    required this.goalProgress,
    required this.volumeStep,
    required this.createdAt,
  });

  final int block;

  /// 'yes' | 'some' | 'no'.
  final String goalProgress;
  final int volumeStep;
  final DateTime? createdAt;

  factory CycleReview.fromMap(Map<String, dynamic> m) {
    final at = m['createdAt'];
    return CycleReview(
      block: (m['block'] as num?)?.toInt() ?? -1,
      goalProgress: m['goalProgress'] as String? ?? '',
      volumeStep: (m['volumeStep'] as num?)?.toInt() ?? 0,
      createdAt: at is Timestamp ? at.toDate() : null,
    );
  }
}

Stream<CycleReview?> _latest(Ref ref, String uid) => ref
    .watch(trainingRepositoryProvider)
    .watchUserRecords(uid, 'cycleReviews', orderBy: 'block', limit: 1)
    .map((q) => q.isEmpty ? null : CycleReview.fromMap(q.first.data))
    .handleError((Object e) => logIgnoredError(e, 'workout.cycleReview.watch'));

final latestCycleReviewProvider = StreamProvider<CycleReview?>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(null);
  return _latest(ref, uid);
});

/// A player's latest cycle review, for their coach.
final playerLatestCycleReviewProvider =
    StreamProvider.family<CycleReview?, String>((ref, uid) => _latest(ref, uid));

/// The block waiting for its review, or null: during a block's lighter week
/// (that block), or in the next block's first week (the one just ended).
final cycleReviewDueProvider = Provider<int?>((ref) {
  final setup = ref.watch(splitSetupDataProvider).value;
  if (setup == null || setup.experienceLevel.isEmpty) return null;
  final pos = WorkoutPlanEngine.blockOf(setup.blockAnchor, DateTime.now());
  final int block;
  if (pos.deload) {
    block = pos.block;
  } else if (pos.week == 0 && pos.block > 0) {
    block = pos.block - 1;
  } else {
    return null;
  }
  final latest = ref.watch(latestCycleReviewProvider);
  if (latest.isLoading) return null;
  final last = latest.asData?.value;
  if (last != null && last.block >= block) return null;
  // A block the player was away for (a break, then a new block on the way
  // back) has nothing to review.
  final range = blockRange(setup.blockAnchor, block);
  final trained = ref
      .watch(workoutHistoryProvider)
      .where((s) {
        final t = s.timestamp;
        return t != null && !t.isBefore(range.start) && t.isBefore(range.end);
      })
      .length;
  if (trained < 2) return null;
  return block;
});

/// When block [block] started and ended.
({DateTime start, DateTime end}) blockRange(DateTime? anchor, int block) {
  final a = anchor ?? DateTime.now();
  final start = DateTime(a.year, a.month, a.day)
      .add(Duration(days: block * WorkoutPlanEngine.blockWeeks * 7));
  return (
    start: start,
    end: start.add(const Duration(days: WorkoutPlanEngine.blockWeeks * 7)),
  );
}

/// What a block was, from the log and the weekly check-ins.
class CycleSummary {
  const CycleSummary({
    required this.start,
    required this.end,
    required this.done,
    required this.planned,
    required this.lifts,
    required this.liftsUp,
    required this.liftsDown,
    required this.reviewedWeeks,
    required this.fatiguedWeeks,
    required this.avgSleep,
  });

  final DateTime start;
  final DateTime end;
  final int done;

  /// 0 when not known (a coach's plan).
  final int planned;

  /// Best estimated one-rep max, first two weeks → the two before the
  /// lighter week, as a change: (exercise, fraction), biggest gain first.
  final List<(String, double)> lifts;
  final int liftsUp;
  final int liftsDown;

  final int reviewedWeeks;
  final int fatiguedWeeks;

  /// Average sleep bucket over the reviewed weeks (null without any).
  final double? avgSleep;

  double? get adherence => planned == 0 ? null : done / planned;

  Map<String, dynamic> toJson() => {
        'sessionsDone': done,
        'sessionsPlanned': planned,
        'liftsUp': liftsUp,
        'liftsDown': liftsDown,
        'topLifts': [
          for (final (n, c) in lifts.take(3))
            {'name': n, 'change': double.parse(c.toStringAsFixed(3))},
        ],
        'reviewedWeeks': reviewedWeeks,
        'fatiguedWeeks': fatiguedWeeks,
      };
}

CycleSummary cycleSummaryOf({
  required List<CompletedSession> history,
  required List<WeeklyReview> reviews,
  required DateTime start,
  required DateTime end,
  required int plannedPerWeek,
}) {
  final early = <String, double>{};
  final late = <String, double>{};
  var done = 0;
  final earlyEnd = start.add(const Duration(days: 14));
  final lateStart = start.add(const Duration(days: 14));
  final lateEnd = start.add(const Duration(days: 28));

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
    if (t == null || t.isBefore(start) || !t.isBefore(end)) continue;
    done++;
    if (t.isBefore(earlyEnd)) {
      collect(s, early);
    } else if (!t.isBefore(lateStart) && t.isBefore(lateEnd)) {
      collect(s, late);
    }
  }

  final lifts = <(String, double)>[];
  var up = 0, down = 0;
  for (final e in late.entries) {
    final before = early[e.key];
    if (before == null || before <= 0) continue;
    final change = (e.value - before) / before;
    lifts.add((e.key, change));
    if (change > 0.02) up++;
    if (change < -0.03) down++;
  }
  lifts.sort((a, b) => b.$2.compareTo(a.$2));

  final inBlock = [
    for (final r in reviews)
      if (DateTime.tryParse(r.weekKey) case final d?
          when !d.isBefore(start) && d.isBefore(end))
        r,
  ];
  final sleeps = [
    for (final r in inBlock)
      if (r.sleepBucket >= 0) r.sleepBucket,
  ];
  return CycleSummary(
    start: start,
    end: end,
    done: done,
    planned: plannedPerWeek * WorkoutPlanEngine.blockWeeks,
    lifts: lifts,
    liftsUp: up,
    liftsDown: down,
    reviewedWeeks: inBlock.length,
    fatiguedWeeks: inBlock.where((r) => r.fatigue).length,
    avgSleep: sleeps.isEmpty
        ? null
        : sleeps.reduce((a, b) => a + b) / sleeps.length,
  );
}

/// The volume step to suggest for the next block:
///  -1 (lighter) when two or more weeks of the block were hard — the body
///     isn't recovering from what it has;
///  +1 (a little more) when the goal isn't being reached although the block
///     was trained (80%+ of sessions), slept (6 h+) and not one hard week —
///     the plan is the limit, not recovery;
///   0 otherwise.
int recommendedVolumeStep(String goalProgress, CycleSummary s) {
  if (s.fatiguedWeeks >= 2) return -1;
  final trained = (s.adherence ?? 0) >= 0.8;
  final slept = (s.avgSleep ?? 2) >= 1;
  if (goalProgress != 'yes' && trained && slept && s.fatiguedWeeks == 0) {
    return 1;
  }
  return 0;
}

class CycleReviewRepository {
  CycleReviewRepository(this._training);

  final TrainingRepository _training;

  Future<void> save(
    String uid, {
    required int block,
    required CycleSummary summary,
    required String goalProgress,
    required bool timeChanged,
    required List<String> swapOut,
    required String goalNext,
    required int volumeStep,
  }) {
    return _training.setUserRecord(uid, 'cycleReviews', '$block', {
      'block': block,
      'start': Timestamp.fromDate(summary.start),
      'summary': summary.toJson(),
      'goalProgress': goalProgress,
      'timeChanged': timeChanged,
      'swapOut': swapOut,
      'goalNext': goalNext,
      'volumeStep': volumeStep,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}

final cycleReviewRepositoryProvider =
    Provider<CycleReviewRepository>(
        (ref) => CycleReviewRepository(ref.watch(trainingRepositoryProvider)));
