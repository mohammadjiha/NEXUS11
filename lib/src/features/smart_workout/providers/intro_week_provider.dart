import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/intro_week.dart';
import 'coach_plan_provider.dart';
import 'exercise_history_provider.dart';
import 'split_setup_provider.dart';
import 'workout_history_provider.dart';

/// The signed-in player's intro week (intro_week.dart): on while they are
/// brand new to the app's own plan, off for good after their first week.
///
/// Derived, never stored — from the sessions they have logged on their own
/// plan, like the rest of the plan's state (week_pool_engine.dart).
///
/// The exercise records decide who is new, because they load as one known
/// value: the session list starts empty and fills in a moment later, which
/// on its own would make every experienced player look new for a second.
/// Any record not written in an intro week means they trained before.
final introWeekProvider = Provider<IntroWeek>((ref) {
  final records = ref.watch(exerciseHistoryProvider);
  if (!records.hasValue) return IntroWeek.off;
  if (records.value!.values.any((r) => !r.lastIntro)) return IntroWeek.off;
  final coach = ref.watch(planSourceProvider).asData?.value.isCoach ?? false;
  final setup = ref.watch(splitSetupDataProvider).value;
  final own = [
    for (final s in ref.watch(workoutHistoryProvider))
      if (s.source != 'coach') ?s.timestamp,
  ];
  return introWeekOf(
    ownSessions: own,
    daysPerWeek: setup?.daysPerWeek ?? 3,
    now: DateTime.now(),
    coachPlan: coach,
  );
});
