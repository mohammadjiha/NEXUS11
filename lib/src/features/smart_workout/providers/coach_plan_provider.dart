import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../data/coach_plan_repository.dart';
import '../models/coach_plan.dart';
import '../models/routine_model.dart';
import 'routines_provider.dart';

export '../data/coach_plan_repository.dart';
export '../models/coach_plan.dart';

/// The player's own coach plan (real-time).
final coachPlanProvider = StreamProvider<CoachPlan>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(const CoachPlan());
  return ref.watch(coachPlanRepositoryProvider).watchCoachPlan(user.uid);
});

/// The coach plan the player actually SEES: the coach's own days with the
/// player's saved edits laid over the top.
///
/// WHY THIS EXISTS
/// ───────────────
/// Every edit in the app — trim the sets, drop the intensity, swap an exercise
/// — is written to `users/{uid}/appData/modified_routines`, keyed by routine
/// id. That overlay was applied in exactly one place, generatedRoutinesProvider,
/// which builds the player's OWN plan.
///
/// The coach plan never passed through it. So a player following their coach
/// could open the editor, change something, watch it save successfully, and
/// find the card unchanged — the write landed in Firestore and nothing on any
/// screen ever read it back.
///
/// THE COACH'S DOCUMENT IS NOT TOUCHED. `appData/coach_plan` stays exactly as
/// the coach wrote it; this composes a view on top of it. And the ids cannot
/// collide with the self plan's `gen_*` ids, so an edit made on one plan can
/// never leak onto the other.
///
/// A coach who does not want their plan edited already has the switch:
/// `lockedByCoach` hides the pencil entirely.
final effectiveCoachPlanProvider = Provider<CoachPlan>((ref) {
  final plan = ref.watch(coachPlanProvider).asData?.value ?? const CoachPlan();
  final mods = ref.watch(routineModificationsProvider).value ?? const {};
  if (plan.days.isEmpty || mods.isEmpty) return plan;

  final merged = <String, RoutineModel>{};
  plan.days.forEach((day, routine) {
    merged[day] = mods[routine.id] ?? routine;
  });

  // coachId carried through: the banner uses it to notify the right coach.
  return CoachPlan(days: merged, coachId: plan.coachId);
});

/// A specific player's coach plan — used by the coach while authoring it.
final playerCoachPlanProvider = StreamProvider.family<CoachPlan, String>((
  ref,
  playerId,
) {
  return ref.watch(coachPlanRepositoryProvider).watchCoachPlan(playerId);
});

final planSourceProvider = StreamProvider<PlanPrefs>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(const PlanPrefs());
  return ref.watch(coachPlanRepositoryProvider).watchPlanPrefs(user.uid);
});

/// A specific player's plan-source preference — used by the coach (e.g. on
/// the Monitor screen) so it reflects whichever plan the player actually
/// follows (coach vs self), instead of assuming the coach plan is active.
final playerPlanSourceProvider = StreamProvider.family<PlanPrefs, String>((
  ref,
  playerId,
) {
  return ref.watch(coachPlanRepositoryProvider).watchPlanPrefs(playerId);
});

/// The signed-in coach's own templates. Unchanged from before sharing
/// existed, deliberately — see the note in [coachWorkoutTemplatesProvider].
final _ownTemplatesProvider =
    StreamProvider.autoDispose<List<CoachWorkoutTemplate>>((ref) {
  final authUser = ref.watch(authStateProvider).asData?.value;
  final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
  if (authUser == null || gymId == null || gymId.isEmpty) {
    return Stream.value(const <CoachWorkoutTemplate>[]);
  }
  return ref
      .watch(coachPlanRepositoryProvider)
      .watchOwnTemplates(gymId: gymId, coachId: authUser.uid);
});

/// Templates shared with this coach's gym, or with every gym.
///
/// Separate so that a failure here — a missing composite index, or rules that
/// have not been deployed yet — surfaces as an error on THIS provider and
/// leaves the coach's own templates showing.
final _sharedTemplatesProvider =
    StreamProvider.autoDispose<List<CoachWorkoutTemplate>>((ref) {
  final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
  if (gymId == null || gymId.isEmpty) {
    return Stream.value(const <CoachWorkoutTemplate>[]);
  }
  return ref.watch(coachPlanRepositoryProvider).watchSharedTemplates(gymId);
});

final coachWorkoutTemplatesProvider =
    StreamProvider.autoDispose<List<CoachWorkoutTemplate>>((ref) {
      final authUser = ref.watch(authStateProvider).asData?.value;
      final userModel = ref.watch(currentUserModelProvider).asData?.value;
      final gymId = userModel?.gymId;
      if (authUser == null || gymId == null || gymId.isEmpty) {
        return Stream.value(const <CoachWorkoutTemplate>[]);
      }
      // TWO QUERIES, NOT ONE
      // ────────────────────
      // A coach's own templates are found by coachId, exactly as before.
      // Templates handed down from the admin panel are found by the gyms they
      // were shared with. Firestore cannot express "mine OR shared with my
      // gym" as one indexed query across different fields — and more to the
      // point it should not: leaving the own-templates query untouched means
      // a coach's view of their own work cannot be broken by a field that
      // only the second query reads. Templates written before sharing existed
      // carry no visibleToGyms and simply never match the second.
      //
      // '*' is the every-gym marker, so arrayContainsAny covers a gym-specific
      // share and a global one in the same pass.
      //
      // Combined by watching the two as separate providers rather than
      // merging streams by hand: Riverpod already caches, re-emits and
      // disposes them, and an error in one arrives as an AsyncError on that
      // one alone — which is what keeps a failing shared query (a missing
      // index, or rules not yet deployed) from blanking the coach's own list.
      final mine = ref.watch(_ownTemplatesProvider).asData?.value ?? const [];
      final shared = ref.watch(_sharedTemplatesProvider).asData?.value ?? const [];

      // By id, so a template that matches both queries appears once.
      final byId = <String, CoachWorkoutTemplate>{};
      for (final t in [...mine, ...shared]) {
        byId.putIfAbsent(t.id, () => t);
      }
      final templates = byId.values.toList();
      templates.sort((x, y) {
        // Staff templates first — they are the program the gym is meant to be
        // running, and burying them under a coach's drafts is how a
        // handed-down plan goes unused.
        if (x.isFromStaff != y.isFromStaff) return x.isFromStaff ? -1 : 1;
        final xd =
            x.updatedAt ?? x.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final yd =
            y.updatedAt ?? y.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return yd.compareTo(xd);
      });
      return Stream.value(templates);
    });


