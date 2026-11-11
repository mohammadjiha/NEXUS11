part of '../split_setup_provider.dart';

final splitSetupDataProvider =
    AsyncNotifierProvider<SplitSetupDataNotifier, SplitSetupData>(() {
      return SplitSetupDataNotifier();
    });

/// The player's personalization profile: InBody/body-composition metrics, a
/// stable per-player seed (mixed with [SplitSetupData.planVariant] so a plan
/// REBUILD produces different picks), and lifting history for progressive
/// overload. Shared by plan generation AND single-exercise replacement so
/// both use the exact same personalization.
final trainingProfileProvider = Provider<TrainingProfile>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
  final metrics = ref.watch(bodyMetricsProvider).asData?.value;
  final records = ref.watch(exerciseHistoryProvider).asData?.value ?? const {};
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
  final variant = ref.watch(splitSetupDataProvider).value?.planVariant ?? 0;
  // Golden-ratio mixing keeps consecutive variants well spread out.
  final seed = uid.hashCode ^ (variant * 0x9E3779B9);
  // What the player took out of their plan, and sore areas being rested.
  final prefs =
      ref.watch(exercisePrefsProvider).asData?.value ?? ExercisePrefs.empty;
  final now = DateTime.now();
  // …plus what enough members said isn't at this gym.
  final excluded = {
    ...prefs.excludedNames,
    ...ref.watch(gymHiddenExerciseNamesProvider),
  };
  // A current injury from the health check: its movements stay out for as
  // long as the answer is "yes" (the pain button rests an area for two
  // weeks; an injury is until the player says it has healed).
  final health = ref.watch(healthScreenProvider).asData?.value;
  final injury = injuryPlanOf(health);
  // A healed injury coming back (return_guide.dart): not assessed, or
  // hurting again since → its movements stay out, no load suggested; the
  // specialist's ruled-out movements stay out too.
  final comingBack = ref.watch(injuryReturnProvider);
  final returning = returningPlanOf(health);
  final avoidPatterns = {
    ...prefs.avoidPatterns(now),
    ...injury.patterns,
    if (comingBack.blocksLoad) ...returning.patterns,
    ...comingBack.avoid.patterns,
  };
  final avoidTokens = {
    ...prefs.avoidTokens(now),
    ...injury.tokens,
    if (comingBack.blocksLoad) ...returning.tokens,
    ...comingBack.avoid.tokens,
  };
  final setup = ref.watch(splitSetupDataProvider).value;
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
  final comeback = ref.watch(comebackProvider);
  return base.withTraining(
    // Travelling: what is at hand on the trip, like home.
    place: setup?.placeOn(now) ?? 'gym',
    homeEquipment: {...?setup?.kitOn(now)},
    preferred: {
      for (final n in setup?.preferredExercises ?? const <String>[])
        n.toLowerCase(),
    },
    // Short sleep, a hard week in the latest weekly review, or Ramadan.
    lowRecovery: (setup?.sleepsShort ?? false) ||
        ref.watch(recentFatigueProvider) ||
        (setup?.ramadanOn(now) ?? false),
    goal: (setup?.trainingGoal ?? '').isEmpty ? null : setup!.trainingGoal,
    volumeStep: setup?.volumeStep ?? 0,
    extraExcluded: cycleSwapsNow(setup),
  )
      .withMeta(ref.watch(reviewedExerciseMetaProvider).value ?? const {})
      // The logged sessions per exercise: what «قرار الكوتش» weighs the
      // next weight from (progression_engine.dart).
      .withRecent(appearancesByName([
        for (final s in ref.watch(workoutHistoryProvider))
          (at: s.timestamp, log: s.exercisesLog),
      ]))
      // «أجهزة النادي»: what the gym said it doesn't have.
      .withGym(ref.watch(gymAbsentEquipmentProvider).asData?.value ?? const {})
      .withInjury(
        cautionMuscles: injury.cautionMuscles,
        rehabNames: injury.rehabNames,
        returnPatterns:
            comingBack.blocksLoad ? const <String>{} : returning.patterns,
        returnTokens:
            comingBack.blocksLoad ? const <String>{} : returning.tokens,
        returnFactor: comingBack.startFactor,
      )
      .withComeback(comeback == null
          ? null
          : (
              factor: comeback.factor,
              setDrop: comeback.setDrop,
              rirPlus: comeback.rirPlus,
            ));
});

/// The signed-in player coming back after a break or after being sick
/// (training_conditions.dart), or null.
final comebackProvider = Provider<Comeback?>((ref) {
  final setup = ref.watch(splitSetupDataProvider).value;
  return comebackOf(
    sessionTimes(ref.watch(workoutHistoryProvider)),
    DateTime.now(),
    sickUntil: setup?.sickUntil,
    answeredFrom: setup?.comebackFrom,
    tired: setup?.comebackTired ?? false,
  );
});

/// The exercises the cycle review swapped out, while their block runs.
Set<String> cycleSwapsNow(SplitSetupData? setup) {
  if (setup == null || setup.cycleSwapOut.isEmpty) return const {};
  final block =
      WorkoutPlanEngine.blockOf(setup.blockAnchor, DateTime.now()).block;
  if (block != setup.cycleSwapBlock) return const {};
  return {for (final n in setup.cycleSwapOut) n.toLowerCase()};
}

/// The AI-built plan, tied to the exact answers that produced it, and the
/// split it is on (for «الذكاء يختار لك», the one the AI picked).
///
/// Saved in appData/ai_workout_plan, so it is still the player's plan after
/// the app is closed: it used to live in memory only, and the next launch
/// quietly showed the rule engine's plan instead. When the answers change the
/// signature no longer matches; the plan then shows the rule engine's
/// (which already follows the new answers) until [aiPlanKeeperProvider] has
/// the AI rebuild it.
class AiWorkoutPlan {
  final String signature;
  final WorkoutPlanResult result;
  final String split;
  const AiWorkoutPlan(this.signature, this.result, {this.split = ''});

  Map<String, dynamic> toFirestore() => {
        'signature': signature,
        'split': split,
        'days': [
          for (final d in result.days)
            {
              'dayName': d.dayName,
              'date': d.date,
              'fullDate': d.fullDate,
              'title': d.title,
              'categories': d.categories,
              'assignedRoutineId': d.assignedRoutineId,
              'assignedRoutineName': d.assignedRoutineName,
              'isRest': d.isRest,
            },
        ],
        'routines': {
          for (final e in result.routines.entries) e.key: e.value.toJson(),
        },
        'updatedAt': FieldValue.serverTimestamp(),
      };

  /// Null for a missing or unreadable document: the rule engine's plan
  /// shows, as it would without an AI plan.
  static AiWorkoutPlan? fromFirestore(Map<String, dynamic>? d) {
    if (d == null || d['signature'] is! String) return null;
    try {
      return AiWorkoutPlan(
        d['signature'] as String,
        WorkoutPlanResult(
          days: [
            for (final x in d['days'] as List)
              _dayOf(Map<String, dynamic>.from(x as Map)),
          ],
          routines: {
            for (final e in (d['routines'] as Map).entries)
              '${e.key}': RoutineModel.fromJson(
                  Map<String, dynamic>.from(e.value as Map)),
          },
        ),
        split: d['split'] as String? ?? '',
      );
    } catch (e) {
      debugPrint('Unreadable AI workout plan: $e');
      return null;
    }
  }

  static WorkoutDay _dayOf(Map<String, dynamic> x) => WorkoutDay(
        dayName: x['dayName'] as String,
        date: x['date'] as String,
        fullDate: x['fullDate'] as String?,
        title: x['title'] as String,
        categories: [for (final c in x['categories'] as List) '$c'],
        assignedRoutineId: x['assignedRoutineId'] as String?,
        assignedRoutineName: x['assignedRoutineName'] as String?,
        isRest: x['isRest'] as bool? ?? false,
      );
}

/// Everything the AI plan was built from that the player chose: the setup
/// answers, the goal, where they train and with what, the exercises they
/// like, their injury, and the 5-week block (the rule engine rotates
/// exercises every block; the AI rebuilds instead). Not their weight or
/// their logged sets — those change every week and the plan's loads already
/// follow them.
String _planSignature(
  SplitSetupData d,
  TrainingProfile profile,
  List<String> injuries,
) {
  final now = DateTime.now();
  List<String> sorted(Iterable<String> x) => x.toList()..sort();
  return [
    d.experienceLevel,
    d.daysPerWeek,
    d.splitType,
    sorted(d.trainingDays).join(','),
    d.planVariant,
    d.sessionMinutesOn(now),
    d.focusMuscles.join(','),
    profile.normalizedGoal,
    d.placeOn(now),
    sorted(d.kitOn(now)).join(','),
    sorted(d.preferredExercises.map((n) => n.toLowerCase())).join(','),
    sorted(injuries).join(','),
    d.sleepBucket,
    d.yearsTraining,
    WorkoutPlanEngine.blockOf(d.blockAnchor, now).block,
    sorted(cycleSwapsNow(d)).join(','),
  ].join('|');
}

/// The player's injury, as the plan prompt names it.
List<String> _injuries(AsyncValue<HealthScreen> health) => [
      for (final id in health.asData?.value.knownInjuryAreas ?? const <String>[])
        injuryLabel(id, ar: false),
    ];

/// The signature of the player's answers right now ([_planSignature]).
final aiPlanSignatureProvider = Provider<String>((ref) {
  final setup = ref.watch(splitSetupDataProvider).value ??
      SplitSetupData(planStartDate: DateTime.now());
  return _planSignature(setup, ref.watch(trainingProfileProvider),
      _injuries(ref.watch(healthScreenProvider)));
});

/// The saved AI plan (null = none: the rule engine's plan).
final aiWorkoutPlanProvider = StreamProvider<AiWorkoutPlan?>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(null);
  return ref.watch(trainingRepositoryProvider).watchAppData(uid, 'ai_workout_plan')
      .map((doc) => AiWorkoutPlan.fromFirestore(doc));
});

/// True while the AI is building a plan (drives the button's loader).
final aiPlanGeneratingProvider = StateProvider<bool>((ref) => false);

/// Builds the plan with the AI for the CURRENT answers and saves it.
///
/// A provider rather than a function on the screen's ref: a build takes up to
/// a minute, and the setup screen is gone as soon as the player taps finish —
/// the build must still land.
final aiPlanBuilderProvider = Provider<AiPlanBuilder>(AiPlanBuilder.new);

class AiPlanBuilder {
  AiPlanBuilder(this._ref);
  final Ref _ref;

  /// Signatures the AI already failed on this session: not retried on their
  /// own (the player can still press rebuild).
  final Set<String> failed = {};

  /// Safe: never throws. Returns whether the AI actually built the plan; when
  /// it fell back to the rule engine nothing is saved — the screen already
  /// shows the rule engine's plan — so nothing claims "AI-built" for a plan
  /// the AI never touched.
  Future<bool> build() async {
    // Off for now: no AI call; the plan stays the rule engine's.
    if (!FeatureFlags.aiPlanBuilder) return false;
    final ref = _ref;
    if (ref.read(aiPlanGeneratingProvider)) return false;
    final setup = ref.read(splitSetupDataProvider).value ??
        SplitSetupData(planStartDate: DateTime.now());
    final catalog = ref.read(firebaseExerciseCatalogProvider).value ?? {};
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (catalog.isEmpty || uid == null) return false;
    final profile = ref.read(trainingProfileProvider);
    final injuries = _injuries(ref.read(healthScreenProvider));
    final signature = _planSignature(setup, profile, injuries);

    ref.read(aiPlanGeneratingProvider.notifier).state = true;
    try {
      final result = await GeminiWorkoutService.generate(
        experienceLevel: setup.experienceLevel,
        daysPerWeek: setup.daysPerWeek,
        splitType: setup.splitType,
        trainingDays: setup.trainingDays,
        exerciseCatalog: catalog,
        startDate: setup.planStartDate ?? DateTime.now(),
        customDayMuscles: setup.customDayMuscles,
        profile: profile,
        sessionMinutes: setup.sessionMinutesOn(DateTime.now()),
        focusMuscles: setup.focusMuscles,
        yearsTraining: setup.yearsTraining,
        sleepBucket: setup.sleepBucket,
        injuries: injuries,
      );
      if (!result.ai) {
        failed.add(signature);
        return false;
      }
      await ref.read(trainingRepositoryProvider).setAppData(uid, 'ai_workout_plan', AiWorkoutPlan(signature, result.plan, split: result.split)
              .toFirestore());
      return true;
    } catch (e) {
      debugPrint('AI plan build failed: $e');
      failed.add(signature);
      return false;
    } finally {
      ref.read(aiPlanGeneratingProvider.notifier).state = false;
    }
  }
}

/// [AiPlanBuilder.build] from a screen.
Future<bool> generateAiWorkoutPlan(WidgetRef ref) =>
    ref.read(aiPlanBuilderProvider).build();

/// Keeps an AI-built plan in step with the player's answers: when they
/// change anything the plan was built from (goal, days, liked exercises, an
/// injury…), the AI builds it again. Only for a player whose plan the AI
/// built and who is on their own plan, set up; a player on the rule engine's
/// plan keeps it until they redo «جهّز خطتك». Kept alive by the player's
/// dashboard.
final aiPlanKeeperProvider = Provider<void>((ref) {
  void check() {
    final saved = ref.read(aiWorkoutPlanProvider).asData?.value;
    final signature = ref.read(aiPlanSignatureProvider);
    final builder = ref.read(aiPlanBuilderProvider);
    final setup = ref.read(splitSetupDataProvider).value;
    final ownPlan = (ref.read(splitSetupStatusProvider).value ?? false) &&
        !(ref.read(planSourceProvider).asData?.value.isCoach ?? false);
    if (saved == null ||
        saved.signature == signature ||
        !ownPlan ||
        setup == null ||
        setup.splitType == 'custom' ||
        builder.failed.contains(signature)) {
      return;
    }
    // After this frame: a build changes providers, which mustn't happen
    // while they are being read.
    unawaited(Future.microtask(builder.build));
  }

  ref.listen(aiPlanSignatureProvider, (_, _) => check());
  ref.listen(aiWorkoutPlanProvider, (_, _) => check());
  ref.listen(splitSetupStatusProvider, (_, _) => check());
  check();
});

/// Full generated plan: the 7-day schedule plus the level-aware routines it
/// references, built from the real Firebase exercise database.
final workoutPlanResultProvider = Provider<WorkoutPlanResult>((ref) {
  final setupData =
      ref.watch(splitSetupDataProvider).value ??
      SplitSetupData(planStartDate: DateTime.now());
  final catalog = ref.watch(firebaseExerciseCatalogProvider).value ?? {};
  if (catalog.isEmpty) return WorkoutPlanResult.empty;

  // Prefer a cached AI plan when it matches the CURRENT setup exactly.
  //
  // …but run it through the day swaps first.
  //
  // THIS LINE WAS THE BUG. The cached result is the plan as it was GENERATED,
  // before the player moved anything. Returning it as-is meant swappedDates
  // was silently ignored for every player on an AI plan: rescheduling saved
  // to Firestore, showed "Swapped!", and the card did not move — because the
  // card was being served from a cache the swap never reached.
  //
  final profile = ref.watch(trainingProfileProvider);
  final ai = ref.watch(aiWorkoutPlanProvider).asData?.value;
  if (ai != null && ai.signature == ref.watch(aiPlanSignatureProvider)) {
    return ai.result;
  }

  return WorkoutPlanEngine.generate(
    experienceLevel: setupData.experienceLevel,
    daysPerWeek: setupData.daysPerWeek,
    splitType: setupData.splitType,
    trainingDays: setupData.trainingDays,
    exerciseCatalog: catalog,
    startDate: setupData.planStartDate ?? DateTime.now(),
    customDayMuscles: setupData.customDayMuscles,
    profile: profile,
    // Ramadan: shorter sessions.
    sessionMinutes: setupData.sessionMinutesOn(DateTime.now()),
    focusMuscles: setupData.focusMuscles,
    block: WorkoutPlanEngine.blockOf(setupData.blockAnchor, DateTime.now())
        .block,
  );
});

final generatedPlanProvider = Provider<List<WorkoutDay>>((ref) {
  return ref.watch(workoutPlanResultProvider).days;
});

/// Generated routines (id -> RoutineModel) for the current plan, with the
/// player's saved modifications overlaid on top (edits, intensity, quick-30…).
final generatedRoutinesProvider = Provider<Map<String, RoutineModel>>((ref) {
  final base = ref.watch(workoutPlanResultProvider).routines;
  final mods = ref.watch(routineModificationsProvider).value ?? const {};
  final profile = ref.watch(trainingProfileProvider);
  final out = overlayPlanRoutines(
    base: base,
    mods: mods,
    profile: profile,
    catalog: ref.watch(firebaseExerciseCatalogProvider).value ?? const {},
    level:
        ref.watch(splitSetupDataProvider).value?.experienceLevel ?? 'beginner',
  );
  // Every 5th week of a block is the lighter week: fewer sets everywhere,
  // the player's own edits included — unless nothing calls for it
  // ([lighterWeekNeededProvider]): then the same sets, more in reserve.
  final start = ref.watch(splitSetupDataProvider).value?.blockAnchor;
  return deloadIfLighterWeek(out, start,
      needed: ref.watch(lighterWeekNeededProvider));
});

/// Why the player's lighter week (the 5th of a block) is the full one with
/// fewer sets, or null when a normal week (one more rep in reserve) does —
/// see [lighterWeekReasonFor]. Null outside the lighter week too.
final lighterWeekReasonProvider = Provider<LighterWeekReason?>((ref) {
  final setup = ref.watch(splitSetupDataProvider).value;
  if (setup == null) return null;
  final now = DateTime.now();
  if (!WorkoutPlanEngine.blockOf(setup.blockAnchor, now).deload) return null;
  return lighterWeekReasonFor(
    setup: setup,
    sessions: ref.watch(workoutHistoryProvider),
    latestReview: ref.watch(latestWeeklyReviewProvider).value,
    now: now,
  );
});

/// Whether the player's lighter week is the full one: a reason for it, and
/// the player didn't choose to keep going this block.
final lighterWeekNeededProvider = Provider<bool>((ref) {
  final setup = ref.watch(splitSetupDataProvider).value;
  if (setup == null) return true;
  final now = DateTime.now();
  final pos = WorkoutPlanEngine.blockOf(setup.blockAnchor, now);
  if (!pos.deload) return true;
  return lighterWeekNeeded(
    setup: setup,
    reason: ref.watch(lighterWeekReasonProvider),
    now: now,
  );
});

/// [reason] for the lighter week stands unless the player chose to keep
/// going this block — then never, whatever the reason (their call; the
/// card says why it was suggested).
bool lighterWeekNeeded({
  required SplitSetupData setup,
  required LighterWeekReason? reason,
  required DateTime now,
}) {
  final block = WorkoutPlanEngine.blockOf(setup.blockAnchor, now).block;
  if (setup.keepGoingBlock == block) return false;
  return reason != null;
}

/// Why [setup]'s current block ends with the full lighter week, or null
/// when a normal week with one more rep in reserve does instead
/// (lighterWeekReason). Shared by the player's app and the coach's view.
LighterWeekReason? lighterWeekReasonFor({
  required SplitSetupData setup,
  required List<CompletedSession> sessions,
  required WeeklyReview? latestReview,
  required DateTime now,
}) {
  final a = setup.blockAnchor ?? now;
  final block = WorkoutPlanEngine.blockOf(setup.blockAnchor, now).block;
  final blockStart = DateTime(a.year, a.month, a.day)
      .add(Duration(days: block * WorkoutPlanEngine.blockWeeks * 7));
  final sickUntil = setup.sickUntil;
  final reviewAt = latestReview?.createdAt;
  return lighterWeekReason(
    beginner:
        WorkoutPlanEngine.normalizeLevel(setup.experienceLevel) == 'beginner',
    sessions: [for (final s in sessions) (at: s.timestamp, log: s.exercisesLog)],
    blockStart: blockStart,
    now: now,
    sick: sickUntil != null && !sickUntil.isBefore(blockStart),
    tired: latestReview != null &&
        latestReview.fatigue &&
        reviewAt != null &&
        !reviewAt.isBefore(blockStart),
  );
}

/// [routines] as they are on a building week. When [blockAnchor] puts
/// today in the lighter week of a block: fewer sets on every exercise, or —
/// when nothing calls for it ([needed] false) — the same sets with one more
/// rep in reserve.
Map<String, RoutineModel> deloadIfLighterWeek(
  Map<String, RoutineModel> routines,
  DateTime? blockAnchor, {
  bool needed = true,
}) {
  if (!WorkoutPlanEngine.blockOf(blockAnchor, DateTime.now()).deload) {
    return routines;
  }
  return {
    for (final e in routines.entries)
      e.key: needed
          ? WorkoutPlanEngine.deloadRoutine(e.value)
          : WorkoutPlanEngine.easierWeekRoutine(e.value),
  };
}

/// The generated routines with the player's saved edits on top, and any
/// exercise they took out of their plan swapped for the next-best one.
/// Shared by the player's app and the coach's view of that player, so both
/// show the same plan.
Map<String, RoutineModel> overlayPlanRoutines({
  required Map<String, RoutineModel> base,
  required Map<String, RoutineModel> mods,
  required TrainingProfile profile,
  required Map<String, List<ExerciseModel>> catalog,
  required String level,
}) {
  // A current injury: sessions near it open with a rehab exercise.
  Map<String, RoutineModel> rehab(Map<String, RoutineModel> r) =>
      WorkoutPlanEngine.withRehab(r, catalog: catalog, profile: profile);
  if (mods.isEmpty && !profile.hasExclusions) return rehab(base);
  final out = <String, RoutineModel>{...base};
  for (final id in base.keys) {
    final modified = mods[id];
    if (modified != null) out[id] = modified;
  }
  if (!profile.hasExclusions) return rehab(out);

  // The engine already leaves excluded exercises out of what it builds, but
  // not out of the player's own saved edits or a cached AI plan. Swap each
  // one there for the next-best exercise of the same muscle (or drop it when
  // there is none) — read-time only, nothing saved is rewritten.
  final used = <String>{
    for (final r in out.values)
      for (final e in r.exercises) e.name,
  };
  for (final id in out.keys.toList()) {
    var r = out[id]!;
    for (final name in [for (final e in r.exercises) e.name]) {
      if (profile.allowsName(name)) continue;
      final next = catalog.isEmpty
          ? null
          : WorkoutPlanEngine.replaceExercise(
              routine: r,
              exerciseName: name,
              catalog: catalog,
              experienceLevel: level,
              profile: profile,
              usedNames: used,
            );
      r = next ??
          r.copyWith(exercises: [
            for (final x in r.exercises)
              if (x.name != name) x,
          ]);
      for (final x in r.exercises) {
        used.add(x.name);
      }
    }
    out[id] = r;
  }
  return rehab(out);
}

/// Every routine a generated plan day might reference: the static asset catalog
/// plus the dynamically generated, level-aware routines. Resolve
/// `WorkoutDay.assignedRoutineId` against THIS (not `msRoutinesProvider`).
final resolvedRoutinesProvider = Provider<List<RoutineModel>>((ref) {
  final base = ref.watch(msRoutinesProvider).value ?? const <RoutineModel>[];
  final generated = ref.watch(generatedRoutinesProvider).values.toList();
  return [...base, ...generated];
});
