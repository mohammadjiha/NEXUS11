import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../smart_workout/models/routine_model.dart';
import '../../smart_workout/providers/coach_plan_provider.dart';
import '../../smart_workout/providers/split_setup_provider.dart';

/// The weekly plan the player actually follows right now, as a
/// weekday-code → routine map — regardless of source:
/// - 'coach'  → the coach-authored plan (appData/coach_plan)
/// - 'self'   → the player's own generated split (split_setup + generators)
///
/// READ ONLY — AI Tracking uses this to reference real exercise names in
/// prompts and to seed the AI plan copy. It never writes back to either.
final followedWeeklyPlanProvider = Provider<Map<String, RoutineModel>>((ref) {
  const dayCodes = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

  final prefs = ref.watch(planSourceProvider).asData?.value;

  // ── Coach plan ─────────────────────────────────────────────────────────────
  if (prefs?.isCoach ?? false) {
    final plan = ref.watch(coachPlanProvider).asData?.value;
    return plan != null ? Map<String, RoutineModel>.from(plan.days) : {};
  }

  // ── Self plan ──────────────────────────────────────────────────────────────
  final hasPlan = ref.watch(splitSetupStatusProvider).value ?? false;
  if (!hasPlan) return {};

  final setup = ref.watch(splitSetupDataProvider).value;
  final start = setup?.planStartDate;
  if (start == null) return {};

  final plan = ref.watch(generatedPlanProvider);
  final routines = ref.watch(generatedRoutinesProvider);

  final out = <String, RoutineModel>{};
  for (var i = 0; i < plan.length && i < 7; i++) {
    final day = plan[i];
    final routineId = day.assignedRoutineId;
    if (day.isRest || routineId == null) continue;
    final date = start.add(Duration(days: i));
    final code = dayCodes[date.weekday - 1];
    final routine = routines[routineId];
    if (routine != null) out[code] = routine;
  }
  return out;
});
