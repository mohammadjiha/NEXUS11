import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../profile/providers/body_metrics_provider.dart';
import '../../smart_workout/models/routine_model.dart';
import '../../smart_workout/providers/coach_plan_provider.dart';
import '../../smart_workout/providers/exercise_history_provider.dart';
import '../../smart_workout/providers/exercise_meta_provider.dart';
import '../../smart_workout/providers/exercise_prefs_provider.dart';
import '../../smart_workout/providers/gym_training_provider.dart';
import '../../smart_workout/providers/health_screen_provider.dart';
import '../../smart_workout/providers/split_setup_provider.dart';
import '../../smart_workout/providers/weekly_review_provider.dart'
    show playerLatestWeeklyReviewProvider;
import '../../smart_workout/providers/workout_history_provider.dart';
import '../../smart_workout/services/training_conditions.dart';
import '../../smart_workout/services/workout_plan_engine.dart';

// 1. Workout History Provider for a specific player
final playerWorkoutHistoryProvider = StreamProvider.family<List<CompletedSession>, String>((ref, playerId) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(playerId)
      .collection('workoutHistory')
      .orderBy('timestampIso', descending: true)
      .snapshots()
      .map((snapshot) {
    // Parse each doc defensively: a single malformed/legacy workoutHistory
    // document (missing or wrong-typed field) used to throw inside .map() and
    // take down the ENTIRE stream, leaving the coach's monitoring screen blank
    // instead of just skipping the bad record. Now a bad doc is dropped and
    // the rest still render.
    final sessions = <CompletedSession>[];
    for (final doc in snapshot.docs) {
      try {
        sessions.add(CompletedSession.fromJson(doc.data()));
      } catch (_) {
        // skip corrupt/legacy doc
      }
    }
    return sessions;
  });
});

// 2. Body Metrics Provider for a specific player
final playerBodyMetricsProvider = StreamProvider.family<BodyMetrics, String>((ref, playerId) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(playerId)
      .collection('metrics')
      .doc('body_composition')
      .snapshots()
      .map((snapshot) {
    if (!snapshot.exists || snapshot.data() == null) {
      return const BodyMetrics();
    }
    return BodyMetrics.fromJson(snapshot.data()!);
  });
});

// 2b. Player lifting history (exercise name -> best weight) for progressive
// overload in the coach's view of the player's plan.
final playerExerciseHistoryProvider =
    StreamProvider.family<Map<String, double>, String>((ref, playerId) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(playerId)
      .collection('exerciseHistory')
      .doc('personal_records')
      .snapshots()
      .map((snapshot) {
    final records = snapshot.data()?['records'];
    final out = <String, double>{};
    if (records is Map<String, dynamic>) {
      records.forEach((name, value) {
        if (value is Map<String, dynamic>) {
          out[name] = (value['weight'] as num?)?.toDouble() ?? 0.0;
        }
      });
    }
    return out;
  });
});

// 2c. The player's full lifting records (best AND last session, with whether
// the last one hit every target) — what the player's own plan progresses
// from, so the coach's view shows the same suggested weights.
final playerPersonalRecordsProvider =
    StreamProvider.family<Map<String, PersonalRecord>, String>(
        (ref, playerId) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(playerId)
      .collection('exerciseHistory')
      .doc('personal_records')
      .snapshots()
      .map((snapshot) {
    final records = snapshot.data()?['records'];
    final out = <String, PersonalRecord>{};
    if (records is Map<String, dynamic>) {
      records.forEach((name, value) {
        if (value is Map<String, dynamic>) {
          out[name] = PersonalRecord.fromJson(value);
        }
      });
    }
    return out;
  });
});

/// The player's training profile exactly as their own app builds it: body
/// metrics, best and last weights, their exclusions (pain, not at the gym)
/// and the gym's hidden list. Seeded by the player id like the player's.
final playerTrainingProfileProvider =
    Provider.family<TrainingProfile, String>((ref, playerId) {
  final metrics = ref.watch(playerBodyMetricsProvider(playerId)).value;
  final records =
      ref.watch(playerPersonalRecordsProvider(playerId)).value ?? const {};
  final history = {
    for (final e in records.entries) e.key: e.value.weight,
  };
  final last = {
    for (final e in records.entries)
      e.key: (
        weight: e.value.lastWeight,
        reached: e.value.lastReachedTarget,
        reps: e.value.lastReps,
      ),
  };
  final prefs = ref.watch(playerExercisePrefsProvider(playerId)).value ??
      ExercisePrefs.empty;
  final now = DateTime.now();
  // The coach is in the player's gym, so the gym-wide "not here" list is
  // the coach's own.
  final excluded = {
    ...prefs.excludedNames,
    ...ref.watch(gymHiddenExerciseNamesProvider),
  };
  // The same seed the player's app uses — including their "rebuild my plan"
  // count. With the id alone, a player who had rebuilt their plan saw one
  // set of exercises and their coach another.
  final setup = ref.watch(playerSplitSetupProvider(playerId)).value;
  final variant = setup?.planVariant ?? 0;
  final seed = playerId.hashCode ^ (variant * 0x9E3779B9);
  // The player's current injury, as their own app applies it.
  final health = ref.watch(playerHealthScreenProvider(playerId)).asData?.value;
  final injury = injuryPlanOf(health);
  final returning = returningPlanOf(health);
  final avoidPatterns = {...prefs.avoidPatterns(now), ...injury.patterns};
  final avoidTokens = {...prefs.avoidTokens(now), ...injury.tokens};
  final base = metrics != null
      ? TrainingProfile.fromMetrics(metrics,
          seed: seed,
          history: history,
          excluded: excluded,
          avoidPatterns: avoidPatterns,
          avoidTokens: avoidTokens,
          last: last)
      : TrainingProfile(
          seed: seed,
          history: history,
          excluded: excluded,
          avoidPatterns: avoidPatterns,
          avoidTokens: avoidTokens,
          last: last);
  // The rest of what the player's own app adds (trainingProfileProvider):
  // where they train and with what, what they like, short recovery, and the
  // coach-reviewed exercise facts — so the coach sees the same plan.
  final review = ref.watch(playerLatestWeeklyReviewProvider(playerId)).value;
  final reviewAt = review?.createdAt;
  final tired = review != null &&
      review.fatigue &&
      reviewAt != null &&
      now.difference(reviewAt) < const Duration(days: 8);
  final comeback = ref.watch(playerComebackProvider(playerId));
  return base
      .withTraining(
        place: setup?.placeOn(now) ?? 'gym',
        homeEquipment: {...?setup?.kitOn(now)},
        preferred: {
          for (final n in setup?.preferredExercises ?? const <String>[])
            n.toLowerCase(),
        },
        lowRecovery: (setup?.sleepsShort ?? false) ||
            tired ||
            (setup?.ramadanOn(now) ?? false),
        goal: (setup?.trainingGoal ?? '').isEmpty ? null : setup!.trainingGoal,
        volumeStep: setup?.volumeStep ?? 0,
        extraExcluded: cycleSwapsNow(setup),
      )
      .withMeta(ref.watch(reviewedExerciseMetaProvider).value ?? const {})
      // The coach's gym is the player's: the same «أجهزة النادي».
      .withGym(ref.watch(gymAbsentEquipmentProvider).asData?.value ?? const {})
      .withInjury(
        cautionMuscles: injury.cautionMuscles,
        rehabNames: injury.rehabNames,
        returnPatterns: returning.patterns,
        returnTokens: returning.tokens,
      )
      .withComeback(comeback == null
          ? null
          : (
              factor: comeback.factor,
              setDrop: comeback.setDrop,
              rirPlus: comeback.rirPlus,
            ));
});

/// A player coming back after a break or after being sick, for their coach
/// — the same reading as the player's own app (comebackProvider).
final playerComebackProvider =
    Provider.family<Comeback?, String>((ref, playerId) {
  final history =
      ref.watch(playerWorkoutHistoryProvider(playerId)).value ?? const [];
  final setup = ref.watch(playerSplitSetupProvider(playerId)).value;
  return comebackOf(
    sessionTimes(history),
    DateTime.now(),
    sickUntil: setup?.sickUntil,
    answeredFrom: setup?.comebackFrom,
    tired: setup?.comebackTired ?? false,
  );
});

// Helper: Player Base + Modified Routines — real-time stream
final playerRoutinesProvider = StreamProvider.family<List<RoutineModel>, String>((ref, playerId) async* {
  // Load base routines from JSON once (static asset)
  List<RoutineModel> baseRoutines = [];
  try {
    final jsonString = await rootBundle.loadString('assets/data/ms_routines.json');
    final dynamic decoded = jsonDecode(jsonString);
    final List<dynamic> jsonData = decoded is Map ? decoded['routines'] : decoded;
    baseRoutines = jsonData.map((e) => RoutineModel.fromJson(e as Map<String, dynamic>)).toList();
  } catch (_) {
    baseRoutines = [];
  }

  // Stream the player's modified routines from Firestore in real-time
  yield* FirebaseFirestore.instance
      .collection('users')
      .doc(playerId)
      .collection('appData')
      .doc('modified_routines')
      .snapshots()
      .map((doc) {
    final decodedMods = doc.data()?['routines'];
    if (decodedMods is Map<String, dynamic>) {
      final newRoutines = List<RoutineModel>.from(baseRoutines);
      for (var i = 0; i < newRoutines.length; i++) {
        final id = newRoutines[i].id;
        if (decodedMods.containsKey(id)) {
          newRoutines[i] = RoutineModel.fromJson(decodedMods[id] as Map<String, dynamic>);
        }
      }
      return newRoutines;
    }
    return baseRoutines;
  });
});

// Helper: Player Split Setup
final playerSplitSetupProvider = StreamProvider.family<SplitSetupData, String>((ref, playerId) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(playerId)
      .collection('appData')
      .doc('split_setup')
      .snapshots()
      .map((snapshot) {
    final data = snapshot.data()?['setupData'];
    if (data is Map<String, dynamic>) {
      final setupData = SplitSetupData.fromJson(data);
      return setupData.planStartDate == null
          ? setupData.copyWith(planStartDate: DateTime.now())
          : setupData;
    }
    return SplitSetupData(planStartDate: DateTime.now());
  });
});

// Helper: Player Generated Plan Result — level-aware, built from the real
// Firebase exercise database. Rebuilds whenever the player's split setup or the
// exercise catalog changes. This is the SAME engine the player sees.
final playerWorkoutPlanResultProvider =
    StreamProvider.family<WorkoutPlanResult, String>((ref, playerId) {
  final splitAsync = ref.watch(playerSplitSetupProvider(playerId));
  final catalog = ref.watch(firebaseExerciseCatalogProvider).value ?? {};

  final splitSetupData =
      splitAsync.value ?? SplitSetupData(planStartDate: DateTime.now());

  if (catalog.isEmpty) return Stream.value(WorkoutPlanResult.empty);

  // Same personalization the player sees (see playerTrainingProfileProvider).
  final profile = ref.watch(playerTrainingProfileProvider(playerId));

  final result = WorkoutPlanEngine.generate(
    experienceLevel: splitSetupData.experienceLevel,
    daysPerWeek: splitSetupData.daysPerWeek,
    splitType: splitSetupData.splitType,
    trainingDays: splitSetupData.trainingDays,
    exerciseCatalog: catalog,
    startDate: splitSetupData.planStartDate ?? DateTime.now(),
    customDayMuscles: splitSetupData.customDayMuscles,
    profile: profile,
    sessionMinutes: splitSetupData.sessionMinutesOn(DateTime.now()),
    focusMuscles: splitSetupData.focusMuscles,
    block: WorkoutPlanEngine.blockOf(
            splitSetupData.blockAnchor, DateTime.now())
        .block,
  );

  return Stream.value(result);
});

final playerGeneratedPlanProvider =
    StreamProvider.family<List<WorkoutDay>, String>((ref, playerId) {
  final result =
      ref.watch(playerWorkoutPlanResultProvider(playerId)).value ??
          WorkoutPlanResult.empty;
  return Stream.value(result.days);
});

/// Real-time stream of THIS player's saved routine modifications
/// (id -> modified RoutineModel), read from their own Firestore doc.
final playerRoutineModificationsProvider =
    StreamProvider.family<Map<String, RoutineModel>, String>((ref, playerId) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(playerId)
      .collection('appData')
      .doc('modified_routines')
      .snapshots()
      .map((doc) {
    final decoded = doc.data()?['routines'];
    final out = <String, RoutineModel>{};
    if (decoded is Map<String, dynamic>) {
      decoded.forEach((id, value) {
        if (value is Map<String, dynamic>) {
          out[id] = RoutineModel.fromJson(value);
        }
      });
    }
    return out;
  });
});

/// Generated routines (id -> RoutineModel) for the player's current plan, with
/// the player's live modifications overlaid — so the coach follows every edit
/// the player makes (intensity, edits, quick-30…) in real time.
final playerGeneratedRoutinesProvider =
    Provider.family<Map<String, RoutineModel>, String>((ref, playerId) {
  final base =
      ref.watch(playerWorkoutPlanResultProvider(playerId)).value?.routines ??
          const <String, RoutineModel>{};
  final mods =
      ref.watch(playerRoutineModificationsProvider(playerId)).value ??
          const <String, RoutineModel>{};
  // The player's edits on top, and their excluded exercises swapped out —
  // the same overlay the player's own app applies.
  return Map<String, RoutineModel>.from(overlayPlanRoutines(
    base: base,
    mods: mods,
    profile: ref.watch(playerTrainingProfileProvider(playerId)),
    catalog: ref.watch(firebaseExerciseCatalogProvider).value ?? const {},
    level: ref.watch(playerSplitSetupProvider(playerId)).value?.experienceLevel ??
        'beginner',
  ));
});

/// What the player actually trains this week: [playerGeneratedRoutinesProvider]
/// with the lighter week applied (fewer sets) when their block is on it.
/// For SHOWING the plan; the coach's plan builder copies the full-size
/// routines instead, so a lighter week never leaks into a coach plan.
final playerShownRoutinesProvider =
    Provider.family<Map<String, RoutineModel>, String>((ref, playerId) {
  return deloadIfLighterWeek(
    ref.watch(playerGeneratedRoutinesProvider(playerId)),
    ref.watch(playerSplitSetupProvider(playerId)).value?.blockAnchor,
  );
});

// 3. Routine Provider — today's routine, updates in real-time
final playerRoutineProvider =
    StreamProvider.family<List<RoutineModel>, String>((ref, playerId) {
  final plan = ref.watch(playerGeneratedPlanProvider(playerId)).value ?? [];
  final today = plan.isNotEmpty ? plan.first : null;

  // If this player is following their coach's plan, show the coach's
  // authored routine for today (same source of truth as the player app) —
  // not the auto-generated one, so the Monitor screen never disagrees with
  // what the player actually sees.
  final planPrefs = ref.watch(playerPlanSourceProvider(playerId)).value ??
      const PlanPrefs();
  if (planPrefs.isCoach) {
    final coachPlan = ref.watch(playerCoachPlanProvider(playerId)).value;
    final coachRoutine =
        coachPlan?.routineFor(today?.dayName ?? _weekdayCode(DateTime.now()));
    return Stream.value(coachRoutine != null ? [coachRoutine] : []);
  }

  if (today == null || today.isRest) return Stream.value([]);
  if (today.assignedRoutineId == null) return Stream.value([]);
  final generated = ref.watch(playerShownRoutinesProvider(playerId));
  final match = generated[today.assignedRoutineId];
  return Stream.value(match != null ? [match] : []);
});

String _weekdayCode(DateTime date) {
  const weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  return weekdays[date.weekday - 1];
}

// 4. Daily Nutrition Provider for a specific player
final playerNutritionHistoryProvider = StreamProvider.family<Map<String, dynamic>?, String>((ref, uid) {
  final now = DateTime.now();
  final dateStr = now.toIso8601String().split('T').first;

  // B7: the date was captured once at subscribe time, so a screen left open
  // past midnight kept showing yesterday. Rebuild this provider just after
  // midnight so it re-targets the new day's document.
  final nextMidnight = DateTime(now.year, now.month, now.day + 1);
  final rollover = Timer(
    nextMidnight.difference(now) + const Duration(seconds: 1),
    () => ref.invalidateSelf(),
  );
  ref.onDispose(rollover.cancel);

  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('daily_nutrition')
      .doc(dateStr)
      .snapshots()
      .map((snapshot) {
    if (snapshot.exists && snapshot.data() != null) {
      return snapshot.data() as Map<String, dynamic>;
    }
    return null;
  });
});
