import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../models/routine_model.dart';
import '../services/week_pool_engine.dart';
import 'coach_plan_provider.dart';
import 'split_setup_provider.dart';
import 'workout_history_provider.dart';

/// The routines this week's pool is made of, in the order the plan lists them.
///
/// Separate from [weekPoolProvider] because the pool engine deals in ids and
/// names, while the picker needs the whole routine to show sets, exercises and
/// to start a session from.
final weekRoutinesProvider = Provider<List<RoutineModel>>((ref) {
  final prefs = ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs();

  if (prefs.isCoach) {
    final coachPlan = ref.watch(effectiveCoachPlanProvider);
    const order = ['SAT', 'SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI'];
    final keys = coachPlan.days.keys.toList()
      ..sort((a, b) => order.indexOf(a).compareTo(order.indexOf(b)));
    return [
      for (final k in keys)
        if (coachPlan.days[k] != null) coachPlan.days[k]!,
    ];
  }

  final generated = ref.watch(generatedRoutinesProvider);
  final out = <RoutineModel>[];
  for (final d in ref.watch(generatedPlanProvider)) {
    if (d.isRest) continue;
    final r = generated[d.assignedRoutineId];
    if (r != null) out.add(r);
  }
  // A busy week on the backup plan: what was trained before it, then its
  // merged sessions in place of the rest.
  final backup = ref.watch(backupWeekProvider);
  if (backup != null) {
    return [
      for (final r in out)
        if (backup.keepIds.contains(r.id)) r,
      ...backup.sessions,
    ];
  }
  return out;
});

/// «الجدول الاحتياطي» taken for THIS week (backup_week.dart), or null. The
/// player's own plan only; next week the usual plan is back by itself.
typedef ActiveBackup = ({
  List<String> keepIds,
  List<RoutineModel> sessions,
  List<DateTime> days,
  List<String> left,
});

final backupWeekProvider = Provider<ActiveBackup?>((ref) {
  final prefs = ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs();
  if (prefs.isCoach) return null;
  final b = ref.watch(splitSetupDataProvider).value?.backupWeek ?? const {};
  final start = DateTime.tryParse('${b['weekStart'] ?? ''}');
  if (start == null) return null;
  final now = weekStartSaturday(DateTime.now());
  if (start.year != now.year || start.month != now.month || start.day != now.day) {
    return null;
  }
  List<String> strings(Object? v) =>
      v is List ? [for (final x in v) if (x is String) x] : const [];
  final sessions = <RoutineModel>[];
  for (final r in b['sessions'] is List ? b['sessions'] as List : const []) {
    if (r is! Map) continue;
    try {
      sessions.add(RoutineModel.fromJson(Map<String, dynamic>.from(r)));
    } catch (e, s) {
      reportSilentError(e, s, 'week_pool_provider.backupWeek');
    }
  }
  if (sessions.isEmpty) return null;
  return (
    keepIds: strings(b['keepIds']),
    sessions: sessions,
    days: [for (final d in strings(b['days'])) ?DateTime.tryParse(d)],
    left: strings(b['left']),
  );
});

/// The pool entries still untrained this week, as routines.
final remainingRoutinesProvider = Provider<List<RoutineModel>>((ref) {
  final week = ref.watch(weekPoolProvider);
  final all = ref.watch(weekRoutinesProvider);
  // Consume one match per done entry, so a pool holding the same routine
  // twice still offers the second copy after the first is trained.
  final pool = List<RoutineModel>.from(all);
  for (final name in week.done) {
    final i = pool.indexWhere(
      (r) => r.routineName.trim().toLowerCase() == name.trim().toLowerCase(),
    );
    if (i >= 0) pool.removeAt(i);
  }
  return pool;
});

/// This week's pool, assembled from whichever plan the player follows.
///
/// WHY ONE PROVIDER FOR BOTH PLAN SOURCES
/// ──────────────────────────────────────
/// A player is either on their coach's plan or their own, and the rest of the
/// app asks that question in several places with slightly different answers.
/// The pool does not care: it needs a list of workouts for the week, and both
/// sources can give one. Resolving it here means every screen that shows the
/// week reads the same list, in the same order, from the same rule.
///
/// The coach plan is stored as a weekday map (MON..SUN) because that is how
/// it was authored. Those keys are now IGNORED — only the routines matter.
/// Sorting by weekday order keeps the coach's intended sequence, which is
/// still meaningful as an ORDER even when it is no longer a schedule.

final weekPoolProvider = Provider<WeekPool>((ref) {
  final prefs = ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs();

  final pool = <PoolItem>[];

  if (prefs.isCoach) {
    final coachPlan = ref.watch(effectiveCoachPlanProvider);
    const order = ['SAT', 'SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI'];
    final keys = coachPlan.days.keys.toList()
      ..sort((a, b) => order.indexOf(a).compareTo(order.indexOf(b)));
    for (final k in keys) {
      final r = coachPlan.days[k];
      if (r == null) continue;
      pool.add((id: r.id, name: r.routineName));
    }
  } else {
    // The player's own plan. Rest days are not pool entries — the pool is
    // what there is to train, and "rest" is now what a day WITHOUT training
    // turns out to be, not something to schedule in advance.
    final backup = ref.watch(backupWeekProvider);
    if (backup != null) {
      // The backup week: the same list the picker shows.
      for (final r in ref.watch(weekRoutinesProvider)) {
        pool.add((id: r.id, name: r.routineName));
      }
    } else {
      final plan = ref.watch(generatedPlanProvider);
      for (final d in plan) {
        if (d.isRest) continue;
        pool.add((
          id: d.assignedRoutineId ?? 'day_${d.dayName}',
          name: d.assignedRoutineName ?? d.title,
        ));
      }
    }
  }

  // Sessions come from the history the app already writes on finish. Anything
  // with an unparseable timestamp is skipped rather than guessed at — a
  // session on the wrong day would mark the wrong workout done.
  final sessions = <LoggedSession>[];
  // A NotifierProvider, so this is the list itself — not an AsyncValue.
  for (final s in ref.watch(workoutHistoryProvider)) {
    final t = s.timestamp;
    if (t == null) continue;
    sessions.add((
      date: t,
      routineId: s.routineId,
      name: s.routineName,
      source: s.source,
    ));
  }

  return computeWeek(
    pool: pool,
    sessions: sessions,
    now: DateTime.now(),
    // Which plan's progress the pool below is measuring. Sessions from the
    // other plan still fill in the week's days — they just do not tick items
    // off this list.
    planSource: prefs.isCoach ? 'coach' : 'self',
  );
});
