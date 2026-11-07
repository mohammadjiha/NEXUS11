part of '../workout_plan_engine.dart';

/// The body of [WorkoutPlanEngine.generate].
WorkoutPlanResult _generatePlan({
  required String experienceLevel,
  required int daysPerWeek,
  required String splitType,
  required List<String> trainingDays,
  required Map<String, List<ExerciseModel>> exerciseCatalog,
  required DateTime startDate,
  Map<String, List<String>> customDayMuscles = const {},
  TrainingProfile profile = TrainingProfile.none,
  int sessionMinutes = 0,
  List<String> focusMuscles = const [],
  int block = 0,
}) {
  if (exerciseCatalog.isEmpty || trainingDays.isEmpty) {
    return WorkoutPlanResult.empty;
  }

  final level = WorkoutPlanEngine.normalizeLevel(experienceLevel);
  final goal = profile.normalizedGoal;
  final seed = profile.seed;
  final history = profile.history;
  final isCustom = splitType == 'custom';
  // The two splits whose days were rebuilt (see _categoryMapping) get their
  // own routine ids, so an edit a player saved on the OLD day — an Upper
  // day, say — is not laid over the new day in that slot (a Push day).
  // The old edits stay stored, unused; nothing is deleted.
  final layoutTag = splitType == 'ppl_ul' ||
          (splitType == 'advanced' && daysPerWeek >= 7)
      ? 'v2_'
      : '';

  // Build the ordered category list, looped/trimmed to the training-day count.
  var mapping = _categoryMapping(daysPerWeek, splitType);
  while (mapping.length < trainingDays.length) {
    mapping = [...mapping, ..._categoryMapping(daysPerWeek, splitType)];
  }
  mapping = mapping.take(trainingDays.length).toList();

  // The day's exercise count: the level's usual, or fewer when the
  // player's session is short.
  final fullTarget = sessionMinutes > 0
      ? min(_dayTarget(level),
          WorkoutPlanEngine.exercisesForMinutes(sessionMinutes, level, goal))
      : _dayTarget(level);
  // Short recovery: one exercise fewer a day, never under three.
  final target =
      profile.lowRecovery ? max(3, fullTarget - 1) : fullTarget;
  final cap = _perMuscleCap(level);
  // Over the months (intermediate and advanced; a beginner keeps the same
  // lifts and the same ranges — steady progress is the whole point then):
  //  * for muscle gain and recomp the blocks take turns — a muscle block,
  //    then a strength block where each muscle's main lift goes heavy
  //    (4-6 reps, longer rest), then a muscle block again;
  //  * every third block the main lift moves to the next of its best
  //    variants (bar bench → the next press, and back after three turns),
  //    so the same joints don't take the same lift for a year.
  final longTerm = level != 'beginner';
  final heavyBlock = longTerm &&
      (goal == 'muscle_gain' || goal == 'recomp') &&
      block.isOdd;
  final mainTurn = longTerm ? block ~/ WorkoutPlanEngine.mainLiftBlocks : 0;
  final used = <String>{}; // exercise names already placed this week (dedupe)
  final coveredMuscles = <String>{};
  final routines = <String, RoutineModel>{};

  // Holds, per generated routine id, the mutable exercise list (so the
  // gap-fill pass can append to the right day later).
  final routineExercises = <String, List<RoutineExercise>>{};
  final List<WorkoutDay> plan = [];
  final List<String> trainingRoutineIds = []; // training days, in order
  // Per generated routine id, the muscles its day is built from (so the
  // gap-fill can put a missing muscle on a day that belongs to it).
  final routineMuscles = <String, List<String>>{};

  // Weekly-once muscles (Traps, Forearms): pick the ONE day each is
  // trained — the first day of the split that names it, and a different
  // day for each when the split allows. Not for beginners (they skip
  // Traps and Forearms), and not for custom: those days are the player's
  // own and keep every muscle they chose.
  final beginner = level == 'beginner';
  final weeklyHost = <String, int>{};
  // Exercises each muscle has had so far this week (preset splits), so the
  // smaller muscles take turns across the days.
  final weekCounts = <String, int>{};
  if (!isCustom && !beginner) {
    final taken = <int>{};
    for (final mg in _weeklyOnceMuscles) {
      final candidates = <int>[
        for (int d = 0; d < mapping.length; d++)
          if (_musclesForCategories(mapping[d]).contains(mg)) d,
      ];
      if (candidates.isEmpty) continue; // the gap-fill places it
      final free = candidates.where((d) => !taken.contains(d));
      final host = free.isNotEmpty ? free.first : candidates.first;
      weeklyHost[mg] = host;
      taken.add(host);
    }
  }

  // Beginners (preset splits): repeat the lifts so progress is visible.
  //  * anchors — a big muscle's main lift, reused every time that muscle
  //    is trained this week;
  //  * abPicks — what an A day (or a B day) of a recurring day chose for
  //    each muscle, reused on the next A (or B) day.
  final repeatLifts = beginner && !isCustom;
  // Exercise name → compound movement? (for the day's training order).
  final compound = <String, bool>{};
  final anchors = <String, ExerciseModel>{};
  final abPicks = <String, List<ExerciseModel>>{};
  final daySeen = <String, int>{};

  int dayCount = 0;
  for (int i = 0; i < 7; i++) {
    final date = startDate.add(Duration(days: i));
    final dayName = _weekdayName(date.weekday);

    if (trainingDays.contains(dayName) && dayCount < mapping.length) {
      // Resolve this day's ordered muscle list (no duplicates) + display
      // categories. Custom days come straight from the player's choices.
      final List<String> cats;
      final muscles = <String>[];
      if (isCustom) {
        final chosen = customDayMuscles[dayName];
        final dayMuscles = (chosen == null || chosen.isEmpty)
            ? _customFallbackMuscles
            : chosen;
        for (final mg in dayMuscles) {
          if (!muscles.contains(mg)) muscles.add(mg);
        }
        cats = List<String>.from(muscles);
      } else {
        cats = mapping[dayCount];
        muscles.addAll(_musclesForCategories(cats));
      }
      final title = isCustom
          ? _titleForCustom(muscles)
          : _titleForCategories(cats);

      // The weekly-once muscles trained on THIS day; one hosted on
      // another day sits this one out.
      final weeklyToday = <String>{
        for (final e in weeklyHost.entries)
          if (e.value == dayCount) e.key,
      };
      final active = isCustom
          ? muscles.length
          : muscles
              .where((mg) =>
                  !_weeklyOnceMuscles.contains(mg) ||
                  weeklyToday.contains(mg))
              .length;
      final nMuscles = active == 0 ? 1 : active;
      // Focused days (1-2 muscles) may exceed the broad-day per-muscle cap,
      // but stay inside the evidence-based per-session ceiling for one
      // muscle (4-5 exercises) — more than that is junk volume.
      final effCap = nMuscles == 1
          ? _singleMuscleCap(level)
          : (nMuscles == 2 ? max(cap, 4) : cap);

      final counts = isCustom
          ? _allocateCustomDay(muscles, target: target, effCap: effCap)
          : _allocateDay(muscles,
              target: target,
              effCap: effCap,
              weeklyToday: weeklyToday,
              beginner: beginner,
              weekCounts: weekCounts,
              focus: focusMuscles);

      // Which turn of this kind of day it is: 1st, 3rd… = A, 2nd, 4th… = B.
      final daySig = muscles.join('+');
      final turn = daySeen[daySig] ?? 0;
      daySeen[daySig] = turn + 1;
      final abVariant = turn.isEven ? 'A' : 'B';

      final exercises = <RoutineExercise>[];
      // Movement patterns already placed today: never program two
      // near-identical movements in one session (e.g. two flat presses) —
      // variety of stimulus, not repetition.
      final dayPatterns = <String>{};
      for (int m = 0; m < muscles.length; m++) {
        final mg = muscles[m];
        final count = counts[m];
        if (count <= 0) continue; // no slot today (see _allocateDay)
        // A weekly-once muscle is an add-on at the end of the day, not the
        // day's anchor: normal sets, like the gap-fill's.
        final weeklyOnly = !isCustom && _weeklyOnceMuscles.contains(mg);
        final pool = _pool(exerciseCatalog, mg, level,
            goal: goal,
            seed: seed,
            highAdiposity: profile.isHighAdiposity,
            age: profile.age, avoid: profile);
        if (pool.isEmpty) continue;

        final chosen = <ExerciseModel>[];
        // Beginners: start from what this day chose last time (A or B),
        // or at least the muscle's main lift of the week.
        final abKey = '$daySig|$abVariant|$mg';
        if (repeatLifts) {
          for (final e in abPicks[abKey] ?? const <ExerciseModel>[]) {
            if (chosen.length >= count) break;
            chosen.add(e);
            dayPatterns.add(WorkoutPlanEngine.movementPatternOf(e.name));
          }
          final anchor = anchors[mg];
          if (chosen.isEmpty && anchor != null) {
            chosen.add(anchor);
            dayPatterns.add(WorkoutPlanEngine.movementPatternOf(anchor.name));
          }
        }

        void fillFrom(List<ExerciseModel> source, int upTo) {
          // Pass 1: unused this week AND a movement pattern new to today.
          for (final e in source) {
            if (chosen.length >= upTo) break;
            if (used.contains(e.name) || chosen.contains(e)) continue;
            final p = WorkoutPlanEngine.movementPatternOf(e.name);
            if (dayPatterns.contains(p)) continue;
            chosen.add(e);
            dayPatterns.add(p);
          }
          // Pass 2: relax the pattern rule (muscle pool too thin).
          for (final e in source) {
            if (chosen.length >= upTo) break;
            if (used.contains(e.name) || chosen.contains(e)) continue;
            chosen.add(e);
            dayPatterns.add(WorkoutPlanEngine.movementPatternOf(e.name));
          }
          // Pass 3: relax the weekly-dedupe rule as a last resort.
          for (final e in source) {
            if (chosen.length >= upTo) break;
            if (!chosen.contains(e)) chosen.add(e);
          }
        }

        // The muscle's main lift comes from its steady pool, so it stays
        // the same across training blocks; the rest come from a pool
        // reshuffled each block (every 5 weeks), so the accessory work
        // changes while the main lifts keep progressing.
        //
        // For Chest / Back / Shoulders / Legs the main lift must BE one (see
        // _mainLiftPatterns): a standard press, pull, overhead press or
        // squat — never a fly, a calf raise or an odd variant. The plain
        // fill after it is the fallback for when none is left (all
        // excluded, or missing from the gym's catalog).
        if (chosen.isEmpty &&
            !weeklyOnly &&
            _mainLiftPatterns.containsKey(mg)) {
          final mains = [for (final e in pool) if (_isMainLift(mg, e)) e];
          final int turn = mains.isEmpty
              ? 0
              : (mainTurn % (mains.length < 3 ? mains.length : 3)).toInt();
          fillFrom([...mains.skip(turn), ...mains.take(turn)],
              min(1, count));
        }
        fillFrom(pool, min(1, count));
        final accessories = block <= 0
            ? pool
            : _pool(exerciseCatalog, mg, level,
                goal: goal,
                seed: (seed == 0 ? 1 : seed) ^ (block * 0x2545F491),
                highAdiposity: profile.isHighAdiposity,
                age: profile.age,
                avoid: profile);

        // Adds ONE exercise of [patterns] unless the muscle has one
        // today — a standard variant when there is one.
        void ensurePattern(Set<String> patterns) {
          if (chosen.length >= count) return;
          if (chosen.any((e) => patterns.contains(WorkoutPlanEngine.movementPatternOf(e.name)))) {
            return;
          }
          final fits = [
            for (final e in accessories)
              if (patterns.contains(WorkoutPlanEngine.movementPatternOf(e.name))) e,
          ];
          if (fits.isEmpty) return;
          final standard = [
            for (final e in fits)
              if (!_isOddVariant(e)) e,
          ];
          fillFrom(standard.isNotEmpty ? standard : fits, chosen.length + 1);
        }

        // A balanced muscle, not three of the same thing: with three or
        // more chest exercises one is a fly (it is trained last — see
        // _orderDay); with two or more back exercises there is a pull
        // from above AND a row. Before this, a chest day was three
        // presses and a back day three rows with no pull down.
        if (mg == 'Chest' && count >= 3) ensurePattern(const {'fly'});
        if (mg == 'Back' && count >= 2) {
          ensurePattern(const {'vertical_pull'});
          ensurePattern(const {'row'});
        }
        fillFrom(accessories, count);
        for (int k = 0; k < chosen.length; k++) {
          used.add(chosen[k].name);
          compound[chosen[k].name] =
              chosen[k].mechanics.trim().toLowerCase() == 'compound';
          exercises.add(
            _toRoutineExercise(chosen[k], level, goal,
                focal: k == 0 && !weeklyOnly,
                muscle: mg,
                history: history,
                focus: focusMuscles.contains(mg),
                profile: profile,
                heavy: heavyBlock),
          );
        }
        if (chosen.isNotEmpty) coveredMuscles.add(mg);
        weekCounts[mg] = (weekCounts[mg] ?? 0) + chosen.length;
        if (repeatLifts && chosen.isNotEmpty) {
          abPicks.putIfAbsent(abKey, () => List.of(chosen));
          if (_bigMuscles.contains(mg)) {
            anchors.putIfAbsent(mg, () => chosen.first);
          }
        }
      }

      final routineId =
          'gen_${level}_$layoutTag${dayCount}_${dayName.toLowerCase()}';
      routineExercises[routineId] = exercises;
      routineMuscles[routineId] = muscles;
      trainingRoutineIds.add(routineId);

      plan.add(WorkoutDay(
        dayName: dayName,
        date: date.day.toString(),
        fullDate: date.toIso8601String().split('T')[0],
        title: title,
        categories: cats,
        assignedRoutineId: routineId,
        assignedRoutineName: title,
      ));
      dayCount++;
    } else {
      plan.add(WorkoutDay(
        dayName: dayName,
        date: date.day.toString(),
        fullDate: date.toIso8601String().split('T')[0],
        title: 'Rest Day',
        categories: const [],
        isRest: true,
      ));
    }
  }

  // ── Gap-fill: guarantee every muscle group is trained at least once. ──
  // Skipped for custom: there we respect exactly the muscles the player chose.
  if (!isCustom && trainingRoutineIds.isNotEmpty) {
    List<String> daysWhere(bool Function(List<String> muscles) test) => [
          for (final id in trainingRoutineIds)
            if (test(routineMuscles[id] ?? const <String>[])) id,
        ];
    for (final mg in WorkoutPlanEngine.allMuscles) {
      if (coveredMuscles.contains(mg)) continue;
      final weeklyOnce = _weeklyOnceMuscles.contains(mg);
      if (weeklyOnce && beginner) continue; // beginners skip them
      final pool = _pool(exerciseCatalog, mg, level,
          goal: goal,
          seed: seed,
          highAdiposity: profile.isHighAdiposity,
          age: profile.age, avoid: profile);
      if (pool.isEmpty) continue;
      final pick = pool.firstWhere(
        (e) => !used.contains(e.name),
        orElse: () => pool.first,
      );
      // The day it lands on: one whose split already trains this muscle,
      // else (Traps / Forearms) one that trains a neighbour of it, else
      // any — and of those, the day with the fewest exercises so far.
      var hosts = daysWhere((ms) => ms.contains(mg));
      final related = _relatedMuscles[mg];
      if (hosts.isEmpty && related != null) {
        hosts = daysWhere((ms) => ms.any(related.contains));
      }
      if (hosts.isEmpty) hosts = trainingRoutineIds;
      // Room: a main muscle may take a day ONE past its count; Traps and
      // Forearms only go where the day still has a free slot. No room
      // anywhere → skipped (it is still worked by the bigger lifts).
      final ceiling = weeklyOnce ? target - 1 : target;
      hosts = [
        for (final h in hosts)
          if (routineExercises[h]!.length <= ceiling) h,
      ];
      if (hosts.isEmpty) continue;
      var id = hosts.first;
      for (final h in hosts) {
        if (routineExercises[h]!.length < routineExercises[id]!.length) {
          id = h;
        }
      }
      used.add(pick.name);
      compound[pick.name] = pick.mechanics.trim().toLowerCase() == 'compound';
      routineExercises[id]!.add(_toRoutineExercise(pick, level, goal,
          focal: false, muscle: mg, history: history, profile: profile));
      coveredMuscles.add(mg);
    }
  }

  // Power goal: each day opens with one explosive exercise for a muscle
  // it trains — only ones a coach has reviewed as a strong power choice,
  // that pass every safety gate, and never for a beginner. None reviewed
  // yet → no extra exercise; the main lifts still go fast and short.
  final powerPool = goal == 'power' && level != 'beginner'
      ? _powerPool(exerciseCatalog, level, profile)
      : const <(ExerciseModel, String)>[];
  final powerUsed = <String>{};
  final materialized = <String>{};

  // Materialize routines now that exercise lists are final.
  for (int d = 0; d < plan.length; d++) {
    final wd = plan[d];
    final id = wd.assignedRoutineId;
    if (id == null) continue;
    // A routine shared by two days is built once.
    if (!materialized.add(id)) continue;
    var exercises = _orderDay(routineExercises[id] ?? const [], compound);
    if (powerPool.isNotEmpty && exercises.isNotEmpty) {
      final dayMuscles = <String>{
        for (final c in wd.categories)
          ..._categoryMuscleKeys(c, exerciseCatalog),
      };
      (ExerciseModel, String)? pick;
      for (final p in powerPool) {
        if (!dayMuscles.contains(p.$2)) continue;
        if (exercises.any((x) => x.name == p.$1.name)) continue;
        if (pick == null || !powerUsed.contains(p.$1.name)) {
          pick = p;
          if (!powerUsed.contains(p.$1.name)) break;
        }
      }
      if (pick != null) {
        powerUsed.add(pick.$1.name);
        exercises = [
          _toRoutineExercise(pick.$1, level, 'power',
                  focal: true,
                  muscle: pick.$2,
                  history: history,
                  profile: profile)
              .copyWith(sets: 3, reps: '3-5'),
          ...exercises,
        ];
      }
    }
    routines[id] = RoutineModel(
      id: id,
      category: wd.categories.isNotEmpty ? wd.categories.first : 'Full Body',
      routineName: wd.title,
      description:
          'Auto-generated for ${_levelLabel(level)} • ${wd.categories.join(' · ')}',
      exercises: exercises,
    );
  }

  return WorkoutPlanResult(
    days: plan,
    routines: routines,
  );
}
