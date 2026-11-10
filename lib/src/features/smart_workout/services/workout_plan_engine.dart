import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../gym/data/exercises_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../../profile/providers/body_metrics_provider.dart';
import '../models/exercise_meta.dart';
import '../models/routine_model.dart';
import '../providers/gym_training_provider.dart' show gymHasMachineFor;
import '../providers/split_setup_provider.dart';
import 'progression_engine.dart';
import 'training_conditions.dart';

part 'workout_plan_engine/day_volume.dart';
part 'workout_plan_engine/exercise_selection.dart';
part 'workout_plan_engine/generate_plan.dart';
part 'workout_plan_engine/option_builders.dart';
part 'workout_plan_engine/safety_and_levels.dart';
part 'workout_plan_engine/split_mapping.dart';
part 'workout_plan_engine/training_profile.dart';
part 'workout_plan_engine/weights.dart';
part 'workout_plan_engine/workout_plan_result.dart';

/// Builds level-aware, full-coverage workout plans directly from the real
/// exercise database (Firebase `exercises`, grouped by MuscleGroup).
///
/// Guarantees:
///  * Exercises only come from the catalog (never random / invented).
///  * Exercises respect the player's level using a *cumulative ceiling*:
///      beginner     -> Beginner
///      intermediate -> Beginner + Intermediate
///      advanced     -> Beginner + Intermediate + Advanced
///  * Every muscle group is trained at least once across the training week
///    (a gap-fill pass adds any muscle the split would otherwise miss) —
///    except Traps and Forearms for beginners, whose rows, pulldowns and
///    presses already work them.
///  * Beginners repeat their lifts: a big muscle's main lift is the same
///    every time it comes round in the week, and a day that recurs runs as
///    A / B / A — so what they log is on the same movements and progress
///    shows.
///  * A day never goes past its level's exercise count; only the gap-fill
///    may add ONE more, and only for a main muscle.
///  * Sets / reps / rest scale with the player's level.
///  * The big movers (Chest, Back, Legs) get their volume first; Traps and
///    Forearms are trained once a week, at the end of a day.
class WorkoutPlanEngine {
  /// Canonical Firebase MuscleGroup names.
  static const List<String> allMuscles = [
    'Chest',
    'Back',
    'Shoulders',
    'Legs',
    'Traps',
    'Triceps',
    'Biceps',
    'Abs',
    'Forearms',
  ];

  /// Normalizes any stored value to one of beginner/intermediate/advanced.
  static String normalizeLevel(String level) {
    final l = level.trim().toLowerCase();
    if (l.startsWith('adv')) return 'advanced';
    if (l.startsWith('int')) return 'intermediate';
    return 'beginner';
  }

  /// Training runs in blocks of [blockWeeks] weeks counted from the plan's
  /// start: four building weeks, then a lighter (deload) week; each new
  /// block changes the accessory exercises while the main lifts stay.
  static const int blockWeeks = 5;

  /// How many blocks a main lift stays before it moves to its next variant
  /// (intermediate and advanced — see generate).
  static const int mainLiftBlocks = 3;

  /// What block [block] is about, for an intermediate or advanced player
  /// with [goal]: 'heavy' (the main lifts go heavy) or 'muscle'; '' for a
  /// beginner or a goal that doesn't alternate.
  static String blockEmphasis(int block, String level, String goal) {
    if (normalizeLevel(level) == 'beginner') return '';
    if (goal != 'muscle_gain' && goal != 'recomp') return '';
    return block.isOdd ? 'heavy' : 'muscle';
  }

  /// The main lifts change at the start of block [block].
  static bool mainLiftsChange(int block, String level) =>
      normalizeLevel(level) != 'beginner' &&
      block > 0 &&
      block % mainLiftBlocks == 0;

  /// Where [now] falls: block number (0 = first), week inside it (0-based),
  /// and whether it is the lighter week.
  static ({int block, int week, bool deload}) blockOf(
    DateTime? start,
    DateTime now,
  ) {
    if (start == null) return (block: 0, week: 0, deload: false);
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(start.year, start.month, start.day))
        .inDays;
    if (days < 0) return (block: 0, week: 0, deload: false);
    final weeks = days ~/ 7;
    final week = weeks % blockWeeks;
    return (
      block: weeks ~/ blockWeeks,
      week: week,
      deload: week == blockWeeks - 1,
    );
  }

  /// The lighter week: ~40% fewer sets on every exercise (never below 2),
  /// same exercises and weights — enough to keep the habit and the skill
  /// while the body catches up.
  static RoutineModel deloadRoutine(RoutineModel r) => r.copyWith(
        exercises: [
          for (final x in r.exercises)
            x.copyWith(
              sets: max(2, (x.sets * 0.6).round()),
              // The lighter week is lighter in effort too: two more reps
              // kept in reserve on every set.
              targetRir: min(4, (x.targetRir ?? 2) + 2),
            ),
        ],
      );

  /// The lighter week when nothing calls for one (a beginner with no sign
  /// of fatigue, pain or a plateau in the block — see lighterWeekReason):
  /// the same sets, one more rep in reserve on each.
  static RoutineModel easierWeekRoutine(RoutineModel r) => r.copyWith(
        exercises: [
          for (final x in r.exercises)
            x.copyWith(targetRir: min(4, (x.targetRir ?? 2) + 1)),
        ],
      );

  /// Rest between sets the plan prescribes, in seconds — see [_rest].
  /// [goal] is a normalized goal (TrainingProfile.normalizedGoal); [main]
  /// is the day's main lift; [isolation] a single-joint exercise.
  static int restSecondsFor(String level, String goal,
          {bool main = false, bool isolation = false}) =>
      _rest(level, goal, main, isolation: isolation);

  /// How many exercises fit a session of [minutes] at this level and goal:
  /// ~5 min of warm-up, then per exercise its sets × (~40 s of work + the
  /// rest this plan prescribes — the mean of a multi-joint lift's and an
  /// isolation exercise's) plus a minute to set up. Never fewer than 3.
  static int exercisesForMinutes(int minutes, String level, String goal) {
    final sets = (_focalSets(level) + _normalSets(level)) / 2;
    final perSet = 40 +
        (_rest(level, goal, false) +
                _rest(level, goal, false, isolation: true)) /
            2;
    final perExercise = sets * perSet / 60 + 1;
    final n = ((minutes - 5) / perExercise).round();
    return max(3, n);
  }

  /// The order a day is trained in: multi-joint lifts first while the
  /// player is fresh, big muscles before small ones, then isolation work,
  /// then abs, and Traps/Forearms last. Ties keep the order they were
  /// picked in. [compound] maps an exercise name to whether it is a
  /// compound movement.
  /// [_orderDay], for plans built outside this engine (the Gemini plan),
  /// so every plan the player gets is trained in the same order.
  static List<RoutineExercise> orderDay(
    List<RoutineExercise> list,
    Map<String, bool> compound,
  ) =>
      _orderDay(list, compound);

  /// The week a split builds, day by day, for [days] training days — the
  /// same list [generate] uses (the split's days looped or cut to the
  /// count). For screens that show a split before it is chosen, and for the
  /// coach's view of a player's week, so neither can say something
  /// different from what is built. 'custom' has no fixed days: empty.
  static List<List<String>> weekForSplit(int days, String splitType) {
    if (days <= 0 || splitType == 'custom' || splitType.isEmpty) {
      return const [];
    }
    var mapping = _categoryMapping(days, splitType);
    while (mapping.length < days) {
      mapping = [...mapping, ..._categoryMapping(days, splitType)];
    }
    return mapping.take(days).toList();
  }

  /// The split that suits a player best for [days] training days — the one
  /// the setup marks «الأنسب إلك» (the player can still pick any other).
  ///
  /// Frequency first: every muscle at least twice a week grows more than
  /// once a week at the same weekly sets, so at each count the pick is the
  /// offered split that trains everything twice or more — never the
  /// one-muscle-a-day split, which trains each muscle once:
  ///   2–3 days  Full Body — 2–3× a week. A beginner repeats the main lifts
  ///             every session (learns them faster), a strength goal trains
  ///             them most often, and at home a whole-body day still has
  ///             enough exercises for the kit.
  ///   4 days    Upper / Lower — 2×, shorter sessions than Full Body.
  ///   5 days    Push / Pull / Legs + Upper / Lower — 2×.
  ///   6 days    Push / Pull / Legs twice — 2×.
  ///   7 days    the 7-day split for an advanced player (2×+); anyone else
  ///             «التطبيق يختار لك» (and the setup says 7 days is a lot).
  /// Returns the split id, one of those the setup offers for [days].
  static String recommendedSplit(int days, {required String level}) {
    if (days <= 3) return 'fb';
    if (days == 4) return 'ul';
    if (days == 5) return 'ppl_ul';
    if (days == 6) return 'ppl';
    return normalizeLevel(level) == 'advanced' ? 'advanced' : 'ai_decide';
  }

  /// The named splits the setup offers for [days] training days (besides
  /// «الذكاء يختار لك» and «ابنِ بنفسك»): what the AI chooses from for
  /// «الذكاء يختار لك». [splitLock] still applies.
  static List<String> splitOptions(int days) => switch (days) {
        <= 2 => const ['fb', 'ul'],
        3 => const ['ppl', 'fb'],
        4 => const ['ul', 'bro_split'],
        5 => const ['bro_split', 'ppl_ul'],
        6 => const ['ppl'],
        _ => const ['advanced'],
      };

  /// Why [split] is not offered to this player, or null when it is:
  ///   'level_intermediate'  one muscle a day (bro split) — not for a
  ///                         beginner: each lift comes round once a week, and
  ///                         a beginner learns and grows from repeating it;
  ///   'home'                one muscle a day at home — a whole session for
  ///                         one muscle needs machines and cables a home kit
  ///                         doesn't have (the plan would run short);
  ///   'level_advanced'      the 7-day split — no rest day at all, advanced
  ///                         only.
  /// The setup shows these locked with the reason. A plan already built on
  /// one keeps working; the lock is only for picking it.
  static String? splitLock(
    String split, {
    required String level,
    required String place,
  }) {
    final l = normalizeLevel(level);
    if (split == 'advanced' && l != 'advanced') return 'level_advanced';
    if (split == 'bro_split') {
      if (l == 'beginner') return 'level_intermediate';
      if (place == 'home') return 'home';
    }
    return null;
  }

  /// How many days of [weekForSplit] train each main muscle — Chest, Back,
  /// Shoulders, Legs, Biceps, Triceps. (Abs, Traps and Forearms ride along
  /// and are left out.)
  static Map<String, int> weeklyHitsForSplit(int days, String splitType) {
    const main = ['Chest', 'Back', 'Shoulders', 'Legs', 'Biceps', 'Triceps'];
    final hits = {for (final m in main) m: 0};
    for (final day in weekForSplit(days, splitType)) {
      for (final mg in _musclesForCategories(day)) {
        if (hits.containsKey(mg)) hits[mg] = hits[mg]! + 1;
      }
    }
    return hits;
  }

  /// The distinct day-categories a given split actually trains — e.g.
  /// ['Upper Body', 'Lower Body'] for an upper/lower split, or
  /// ['Chest', 'Back', 'Shoulders', 'Lower Body', 'Arms'] for a bro split.
  ///
  /// Exposed so UI that offers a "train something else instead" swap can list
  /// the categories that belong to the player's own split, rather than a fixed
  /// muscle list that could suggest "Chest" to someone running upper/lower.
  static List<String> categoriesForSplit(int days, String splitType) {
    final mapping = _categoryMapping(days, splitType);
    final out = <String>[];
    for (final group in mapping) {
      for (final c in group) {
        if (!out.contains(c)) out.add(c);
      }
    }
    return out;
  }

  /// Pattern key for [name]. Unclassified exercises get a unique key so they
  /// never block each other.
  static String movementPatternOf(String name) {
    final padded = ' ${name.toLowerCase()} ';
    // A close-grip press is one triceps lift whatever its angle (flat,
    // incline, decline, Smith): one of them per day. Under the press
    // patterns, "Close Grip Bench Press" and "Decline Close Grip Bench
    // Press" counted as different movements, and a push day got both on
    // top of the chest presses.
    if ((padded.contains('close grip') || padded.contains('close-grip')) &&
        padded.contains(' press')) {
      return 'close_grip_press';
    }
    for (final entry in _movementPatternTokens.entries) {
      final t = entry.key;
      final needle = t.contains(' ') ? t : ' $t';
      if (padded.contains(needle)) return entry.value;
    }
    return 'x_${name.hashCode}';
  }

  /// Fitness score of [e] for a player at [level] with [goal] — higher is
  /// better. Deterministic (no seed here; jitter is added at pool build).
  static double scoreExercise(
    ExerciseModel e, {
    required String level,
    required String goal,
  }) {
    double s = _equipmentScore(e.equipmentRequired, level);
    final name = e.name.toLowerCase();
    final isCompound = e.mechanics.trim().toLowerCase() == 'compound';
    // Evidence tier (S/A/B/C): the dominant quality signal.
    s += _tierScore(e.name);
    // Big compound movers anchor the session.
    if (isCompound) s += 1.2;
    // Goal fit: muscle gain wants loadable implements (trackable overload);
    // fat loss wants big multi-joint calorie movers.
    if (goal == 'muscle_gain' &&
        _loadableEquipment.contains(e.equipmentRequired.trim().toLowerCase())) {
      s += 0.5;
    }
    if (goal == 'fat_loss' && isCompound) s += 0.5;
    // Strength wants heavy, loadable multi-joint lifts — a barbell most of
    // all — and gives little to isolation.
    if (goal == 'strength') {
      final eq = e.equipmentRequired.trim().toLowerCase();
      if (isCompound && _loadableEquipment.contains(eq)) s += 0.8;
      if (isCompound && (eq == 'barbell' || eq == 'trap bar')) s += 0.4;
      if (!isCompound) s -= 0.4;
    }
    // Power: multi-joint lifts that can be moved fast.
    if (goal == 'power' && isCompound) s += 0.5;
    // Complexity friction.
    final complexHits = _complexityTokens.where(name.contains).length;
    s -= complexHits * (normalizeLevel(level) == 'beginner' ? 1.2 : 0.5);
    return s;
  }

  /// The exercises an AI planner (Gemini) may choose from for this player:
  /// each muscle's pool after EVERY gate the rule engine applies — level
  /// ceiling, advanced-only types, beginner blocks, the body / age gate and
  /// the never-for-anyone list — best-ranked first, at most [perMuscle] per
  /// muscle, no name twice. Beginners get no Traps / Forearms, as in the
  /// rule engine. Each entry carries the catalog muscle it came from.
  static List<({ExerciseModel exercise, String muscle})> safeCandidates(
    Map<String, List<ExerciseModel>> catalog,
    String experienceLevel, {
    TrainingProfile profile = TrainingProfile.none,
    int perMuscle = 20,
  }) {
    final level = normalizeLevel(experienceLevel);
    final out = <({ExerciseModel exercise, String muscle})>[];
    final seen = <String>{};
    for (final muscle in catalog.keys) {
      if (level == 'beginner' && _weeklyOnceMuscles.contains(muscle)) {
        continue;
      }
      final pool = _pool(catalog, muscle, level,
          goal: profile.normalizedGoal,
          seed: profile.seed,
          highAdiposity: profile.isHighAdiposity,
          age: profile.age, avoid: profile);
      var taken = 0;
      for (final e in pool) {
        if (taken >= perMuscle) break;
        if (!seen.add(e.name.toLowerCase())) continue;
        out.add((exercise: e, muscle: muscle));
        taken++;
      }
    }
    return out;
  }

  /// The weight (kg) the plan would suggest for [ex] next time: one step up
  /// after a session that hit every target, the same weight otherwise, or a
  /// cautious first weight when it has never been logged. For screens that
  /// add a single exercise by hand (Quick Log).
  static double suggestedWeight(
    ExerciseModel ex, {
    required String level,
    TrainingProfile profile = TrainingProfile.none,
  }) =>
      _weightFor(ex, profile.history, true, level: level, profile: profile);

  /// The weight a session of the app's own plan pre-fills for an exercise
  /// last lifted at [lastWeight] × [lastReps] — when a condition applies
  /// ([_condition]: an injury, a break, a new rep range); null otherwise,
  /// and the session keeps its usual "one step up after a full session".
  static double? conditionWeight({
    required String name,
    required String muscle,
    required String equipment,
    required double lastWeight,
    required int lastReps,
    required String reps,
    required TrainingProfile profile,
  }) {
    if (lastWeight <= 0) return null;
    final c = _condition(name, muscle, profile, lastReps: lastReps, reps: reps);
    if (c == null) return null;
    return c.factor == 1.0
        ? lastWeight
        : _roundForEquipment(equipment, lastWeight * c.factor);
  }

  /// Reps to keep in reserve on a working set ("leave 2 in the tank").
  ///
  /// Multi-joint lifts keep more — they tire the whole body and form goes
  /// first — and a beginner keeps more than an advanced lifter, whose sense
  /// of how many reps are left is also more reliable. Nothing is programmed
  /// to failure: going to failure on every set is not better for growth than
  /// stopping close to it, and the fatigue costs the rest of the session.
  ///
  /// The goal ([TrainingProfile.normalizedGoal]) moves it:
  ///   muscle_gain, recomp  the table above — close enough to grow;
  ///   fat_loss             one more on multi-joint lifts: in a calorie
  ///                        deficit recovery is short, and the big lifts are
  ///                        there to keep the muscle, which they do without
  ///                        grinding (isolation stays as it is);
  ///   maintain             one more on everything: holding what you have
  ///                        doesn't need sets that close to the limit;
  ///   strength             the table above;
  ///   power                two more on multi-joint lifts, one on isolation —
  ///                        speed, never a grind.
  /// Short recovery (see [TrainingProfile.lowRecovery]) keeps one more.
  static int targetRirFor(
    String level, {
    required bool isolation,
    String goal = 'recomp',
    bool lowRecovery = false,
  }) {
    final base = switch (normalizeLevel(level)) {
      'advanced' || 'intermediate' => isolation ? 1 : 2,
      _ => isolation ? 2 : 3,
    };
    final forGoal = switch (goal) {
      'fat_loss' => isolation ? 0 : 1,
      'maintain' => 1,
      // Speed work is never ground out: well short of the limit.
      'power' => isolation ? 1 : 2,
      // Strength: the heavy lifts at the table's distance from failure —
      // a missed heavy rep teaches nothing and risks the most.
      _ => 0,
    };
    return (base + forGoal + (lowRecovery ? 1 : 0)).clamp(1, 4);
  }

  /// [RoutineExercise.note] of the rehab exercise [withRehab] puts first.
  static const rehabNote = 'rehab';

  /// The rehab / mobility exercise for this player's injury: the first of
  /// TrainingProfile.rehabNames in the library that they can do where they
  /// train and haven't taken out of their plan. Null when there is none.
  static (ExerciseModel, String)? rehabPick(
    Map<String, List<ExerciseModel>> catalog,
    TrainingProfile profile,
  ) {
    for (final wanted in profile.rehabNames) {
      for (final g in catalog.entries) {
        for (final e in g.value) {
          if (_plainName(e.name) != wanted) continue;
          if (!profile.allows(e)) continue;
          return (e, g.key);
        }
      }
    }
    return null;
  }

  /// Every routine that trains a muscle around a current injury opens with
  /// a gentle rehab exercise (2 × 12-15, light, short rest) — once, and only
  /// when the library has one this player can do. Applied where the plan is
  /// read (overlayPlanRoutines), so it reaches the rule engine's plan, a
  /// cached AI plan and the player's own edits alike; nothing is saved.
  static Map<String, RoutineModel> withRehab(
    Map<String, RoutineModel> routines, {
    required Map<String, List<ExerciseModel>> catalog,
    required TrainingProfile profile,
  }) {
    if (profile.cautionMuscles.isEmpty || profile.rehabNames.isEmpty) {
      return routines;
    }
    final pick = rehabPick(catalog, profile);
    if (pick == null) return routines;
    final (ex, muscle) = pick;
    final eq = ex.equipmentRequired.trim().toLowerCase();
    final loaded = eq == 'machine' || eq == 'cable';
    final rehab = RoutineExercise(
      name: ex.name,
      sets: 2,
      reps: '12-15',
      restTime: 45,
      muscleGroup: muscle,
      // Bodyweight or a band: no number. A stack or a cable: the lightest
      // sensible start.
      weight: loaded ? _startingWeight(ex, 'beginner', profile) : 0,
      targetRir: 4,
      note: rehabNote,
    );
    return {
      for (final e in routines.entries)
        e.key: _needsRehab(e.value, profile, ex.name)
            ? e.value.copyWith(exercises: [rehab, ...e.value.exercises])
            : e.value,
    };
  }

  /// Builds a few level-aware routine options for a SINGLE muscle group, drawn
  /// from the Firebase catalog. Used by Quick Log so manual logging respects the
  /// player's level instead of showing the static (level-less) catalog.
  static List<RoutineModel> buildMuscleOptions(
    String muscle,
    String experienceLevel,
    Map<String, List<ExerciseModel>> catalog, {
    int variants = 3,
    int perRoutine = 5,
    TrainingProfile profile = TrainingProfile.none,
  }) {
    final level = normalizeLevel(experienceLevel);
    final goal = profile.normalizedGoal;
    final pool = _pool(catalog, muscle, level,
        goal: goal,
        seed: profile.seed,
        highAdiposity: profile.isHighAdiposity,
        age: profile.age, avoid: profile);
    if (pool.isEmpty) return const [];

    final maxVariants = (pool.length / perRoutine).floor().clamp(1, variants);
    final out = <RoutineModel>[];
    for (int v = 0; v < maxVariants; v++) {
      final start = (v * perRoutine) % pool.length;
      final picks = <ExerciseModel>[];
      for (int k = 0; k < perRoutine && k < pool.length; k++) {
        picks.add(pool[(start + k) % pool.length]);
      }
      final exercises = <RoutineExercise>[];
      for (int k = 0; k < picks.length; k++) {
        exercises.add(_toRoutineExercise(picks[k], level, goal,
            focal: k == 0,
            muscle: muscle,
            history: profile.history,
            profile: profile));
      }
      out.add(RoutineModel(
        id: 'ql_${level}_${muscle.toLowerCase()}_$v',
        category: muscle,
        routineName: '${_levelLabel(level)} $muscle ${v + 1}',
        description: 'Level-matched $muscle routine.',
        exercises: exercises,
      ));
    }
    return out;
  }

  /// Level + goal + seed aware options for ANY Quick-Log category, including the
  /// pseudo-categories that aren't their own Firebase MuscleGroup:
  /// Glutes (drawn from Legs), Cardio (conditioning/plyo), Full Body Fat Loss.
  /// Returns [] only when nothing suitable exists (caller may fall back).
  static List<RoutineModel> buildCategoryOptions(
    String category,
    String experienceLevel,
    Map<String, List<ExerciseModel>> catalog, {
    int variants = 3,
    int perRoutine = 5,
    TrainingProfile profile = TrainingProfile.none,
  }) {
    final level = normalizeLevel(experienceLevel);
    final goal = profile.normalizedGoal;
    final seed = profile.seed;

    switch (category) {
      case 'Glutes':
        final legs = catalog['Legs'] ?? const <ExerciseModel>[];
        final glutes = legs
            .where((e) => e.targetMuscleGroup.toLowerCase().contains('glute'))
            .toList();
        return _optionsFromPool(
          _filterByLevel(glutes, level,
              goal: goal,
              seed: seed,
              highAdiposity: profile.isHighAdiposity,
              age: profile.age, avoid: profile),
          label: 'Glutes',
          level: level,
          goal: goal,
          idPrefix: 'ql_${level}_glutes',
          variants: variants,
          perRoutine: perRoutine,
          history: profile.history,
          profile: profile,
        );
      case 'Cardio':
        final all = <ExerciseModel>[];
        for (final list in catalog.values) {
          all.addAll(list);
        }
        final cardio = all
            .where((e) => _cardioTypes.contains(e.exerciseType.toLowerCase()))
            .toList();
        return _optionsFromPool(
          _filterByLevel(cardio, level,
              seed: seed,
              compoundFirst: false,
              highAdiposity: profile.isHighAdiposity,
              age: profile.age, avoid: profile),
          label: 'Cardio',
          level: level,
          goal: goal,
          idPrefix: 'ql_${level}_cardio',
          variants: variants,
          perRoutine: perRoutine,
          repsOverride: '30-45 sec',
          restOverride: 30,
          setsOverride: 3,
        );
      case 'Full Body Fat Loss':
        return _fullBodyOptions(catalog, level, seed,
            variants: variants,
            history: profile.history,
            highAdiposity: profile.isHighAdiposity,
            age: profile.age, avoid: profile);
      default:
        if (catalog.containsKey(category)) {
          return buildMuscleOptions(
            category,
            experienceLevel,
            catalog,
            variants: variants,
            perRoutine: perRoutine,
            profile: profile,
          );
        }
        return const [];
    }
  }

  /// Generates the full plan.
  ///
  /// For the "custom" split, [customDayMuscles] maps a weekday code (MON..SUN)
  /// to the muscle groups the player chose for that day; those drive each day
  /// directly (level-filtered) instead of the preset split mapping.
  static WorkoutPlanResult generate({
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
  }) =>
      _generatePlan(
        experienceLevel: experienceLevel,
        daysPerWeek: daysPerWeek,
        splitType: splitType,
        trainingDays: trainingDays,
        exerciseCatalog: exerciseCatalog,
        startDate: startDate,
        customDayMuscles: customDayMuscles,
        profile: profile,
        sessionMinutes: sessionMinutes,
        focusMuscles: focusMuscles,
        block: block,
      );

  /// Replaces ONE exercise the player doesn't like inside a routine with the
  /// next-best catalog alternative for the SAME muscle group — level-safe,
  /// score-ranked, and never a duplicate of anything in the routine or in
  /// [usedNames] (pass the rest of the week's exercises to keep the whole
  /// plan duplicate-free). Returns null when no suitable alternative exists.
  ///
  /// [prefer] is the exercise the player asked for (the AI chat): taken when
  /// it would be eligible anyway, otherwise the usual pick stands.
  static RoutineModel? replaceExercise({
    required RoutineModel routine,
    required String exerciseName,
    required Map<String, List<ExerciseModel>> catalog,
    required String experienceLevel,
    TrainingProfile profile = TrainingProfile.none,
    Set<String> usedNames = const {},
    String? prefer,
  }) {
    final idx = routine.exercises.indexWhere((e) => e.name == exerciseName);
    if (idx == -1) return null;
    final old = routine.exercises[idx];
    final oldMuscle = old.muscleGroup ?? '';
    // Resolve the muscle-group catalog key robustly so we almost never fail
    // with "no alternative": try the stored muscle, then the routine category,
    // then a case-insensitive match, and finally discover the muscle by
    // finding this exercise's real group anywhere in the catalog.
    String muscle = '';
    if (catalog.containsKey(oldMuscle)) {
      muscle = oldMuscle;
    } else if (catalog.containsKey(routine.category)) {
      muscle = routine.category;
    } else {
      for (final k in catalog.keys) {
        if (k.toLowerCase() == oldMuscle.toLowerCase() && oldMuscle.isNotEmpty) {
          muscle = k;
          break;
        }
      }
      if (muscle.isEmpty) {
        for (final entry in catalog.entries) {
          if (entry.value.any(
              (e) => e.name.toLowerCase() == exerciseName.toLowerCase())) {
            muscle = entry.key;
            break;
          }
        }
      }
    }
    final level = normalizeLevel(experienceLevel);
    // Muscles to search for a substitute: the resolved single muscle, or — for
    // a COMPOUND day (Push / Pull / Upper …) whose exercises carry no
    // muscleGroup and whose category isn't itself a catalog key — every muscle
    // that makes up that category. This is what makes "replace" work on
    // Push/Pull/Full-Body days instead of failing with "no alternative".
    final muscleKeys = muscle.isNotEmpty
        ? <String>[muscle]
        : _categoryMuscleKeys(routine.category, catalog);
    if (muscleKeys.isEmpty) return null;
    // Twist the seed per exercise so replacing the same exercise repeatedly
    // cycles through different (still high-scoring) alternatives.
    final seed =
        (profile.seed == 0 ? 1 : profile.seed) ^ exerciseName.hashCode;
    final pool = <ExerciseModel>[];
    final poolMuscle = <String, String>{};
    for (final mk in muscleKeys) {
      for (final e in _pool(catalog, mk, level,
          goal: profile.normalizedGoal,
          seed: seed,
          highAdiposity: profile.isHighAdiposity,
          age: profile.age, avoid: profile)) {
        if (poolMuscle.containsKey(e.name)) continue;
        poolMuscle[e.name] = mk;
        pool.add(e);
      }
    }
    final routineNames = routine.exercises.map((e) => e.name).toSet();
    bool eligible(ExerciseModel e) =>
        e.name != exerciseName &&
        !routineNames.contains(e.name) &&
        !usedNames.contains(e.name);
    // Prefer an alternative with the SAME movement pattern (a true
    // substitute: another flat press for a flat press); otherwise take the
    // best-scored eligible exercise of the muscle.
    final targetPattern = movementPatternOf(exerciseName);
    ExerciseModel? pick;
    for (final e in pool) {
      if (e.name == prefer && eligible(e)) {
        pick = e;
        break;
      }
    }
    // Then a coach's own list of substitutes.
    for (final alt in profile.meta[exerciseName]?.alternatives ??
        const <String>[]) {
      if (pick != null) break;
      for (final e in pool) {
        if (e.name == alt && eligible(e)) {
          pick = e;
          break;
        }
      }
      if (pick != null) break;
    }
    for (final e in pool) {
      if (pick != null) break;
      if (eligible(e) && movementPatternOf(e.name) == targetPattern) {
        pick = e;
        break;
      }
    }
    for (final e in pool) {
      if (pick != null) break;
      if (eligible(e)) pick = e;
    }
    // Last resort: rather than telling the player "no alternative", allow an
    // exercise that's used elsewhere in the week (still not one already in THIS
    // routine). Only truly fails when the muscle has ≤1 exercise in the DB.
    if (pick == null) {
      for (final e in pool) {
        if (e.name != exerciseName && !routineNames.contains(e.name)) {
          pick = e;
          break;
        }
      }
    }
    if (pick == null) return null;
    final replacement = _toRoutineExercise(pick, level, profile.normalizedGoal,
        focal: idx == 0,
        muscle: poolMuscle[pick.name] ?? muscleKeys.first,
        history: profile.history,
        profile: profile);
    final newExercises = [...routine.exercises];
    newExercises[idx] = replacement;
    return routine.copyWith(exercises: newExercises);
  }
}
