import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../core/services/gemini_proxy_service.dart';
import '../../gym/models/exercise_model.dart';
import '../models/routine_model.dart';
import '../providers/split_setup_provider.dart' show WorkoutDay;
import 'workout_plan_engine.dart';

/// One exercise of an AI day: its number in the candidate list, sets, reps.
typedef AiPick = ({int n, int sets, String reps});

/// AI (Gemini) workout-plan generator.
///
/// Gemini analyses the athlete's body composition + level + chosen split, and
/// selects the best exercises for each training day — but ONLY from the real
/// exercise catalog (it picks by number from a candidate list, so it can never
/// invent an exercise). No exercise repeats across the week.
///
/// It is a thin, safe layer on top of [WorkoutPlanEngine]:
///  * "custom" (Build My Own) never goes through AI — the player owns it.
///  * Any failure / empty / invalid AI response falls back to the rule engine,
///    so plan generation can never break because of the network or the model.
class GeminiWorkoutService {
  /// The plan, whether the AI actually built it ([ai] false = it fell back
  /// to the rule engine: AI unavailable, too slow, or a bad answer), and the
  /// split it is built on: for «الذكاء يختار لك» ('ai_decide') the one the AI
  /// picked from everything the player told the setup ([pickSplit]), or still
  /// 'ai_decide' — the app's pick by the number of days — when it didn't.
  static Future<({WorkoutPlanResult plan, bool ai, String split})> generate({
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
    int yearsTraining = -1,
    int sleepBucket = -1,
    List<String> injuries = const [],
  }) async {
    var split = splitType;
    ({WorkoutPlanResult plan, bool ai, String split}) ruleEngine() => (
          plan: WorkoutPlanEngine.generate(
            experienceLevel: experienceLevel,
            daysPerWeek: daysPerWeek,
            splitType: split,
            trainingDays: trainingDays,
            exerciseCatalog: exerciseCatalog,
            startDate: startDate,
            customDayMuscles: customDayMuscles,
            profile: profile,
            sessionMinutes: sessionMinutes,
            focusMuscles: focusMuscles,
          ),
          ai: false,
          split: split,
        );

    // Build-My-Own is fully manual; and guard against empty inputs.
    if (splitType == 'custom' ||
        exerciseCatalog.isEmpty ||
        trainingDays.isEmpty) {
      return ruleEngine();
    }

    try {
      final level = WorkoutPlanEngine.normalizeLevel(experienceLevel);
      if (split == 'ai_decide') {
        split = await pickSplit(
              level: level,
              days: trainingDays.length,
              profile: profile,
              focusMuscles: focusMuscles,
              sessionMinutes: sessionMinutes,
              yearsTraining: yearsTraining,
              sleepBucket: sleepBucket,
              injuries: injuries,
            ) ??
            split;
      }

      // 1. The candidates, numbered: the rule engine's own safe pools (level,
      //    beginner blocks, body / age gate, never-for-anyone list), so the
      //    AI can only pick what the rule engine itself would allow.
      final safe = shortlist(
        WorkoutPlanEngine.safeCandidates(
          exerciseCatalog,
          level,
          profile: profile,
          perMuscle: 1000,
        ),
        profile: profile,
        focusMuscles: focusMuscles,
      );
      final candidates = [for (final c in safe) c.exercise];
      final muscleOf = {for (final c in safe) c.exercise.name: c.muscle};
      if (candidates.length < 4) return ruleEngine();

      // 2. Ask Gemini for a structured plan (picking exercises by number).
      final maxPerDay = sessionMinutes > 0
          ? WorkoutPlanEngine.exercisesForMinutes(
              sessionMinutes, level, profile.normalizedGoal)
          : 0;
      final prompt = buildPrompt(
        level: level,
        days: trainingDays.length,
        splitType: split,
        candidates: candidates,
        profile: profile,
        maxPerDay: maxPerDay,
        focusMuscles: focusMuscles,
        sessionMinutes: sessionMinutes,
        yearsTraining: yearsTraining,
        sleepBucket: sleepBucket,
        injuries: injuries,
      );
      // Bounded wait, then the instant rule engine. 70 s covers NEXUS's own
      // CPU-served model (31-52 s for a plan, the function gives it 55 s)
      // plus a Gemini retry if it fails. (GeminiProxy's own timeout is 120s,
      // far too long for this in-flow generation.)
      final raw = await GeminiProxy.generate(prompt: prompt, jsonOnly: true)
          .timeout(const Duration(seconds: 70));

      final result = _buildFromResponse(
        raw: raw,
        candidates: candidates,
        muscleOf: muscleOf,
        trainingDays: trainingDays,
        startDate: startDate,
        level: level,
        profile: profile,
        maxPerDay: maxPerDay,
        focusMuscles: focusMuscles,
      );

      // Sanity: at least one real training day with exercises, else fall back.
      final ok = result != null &&
          result.days.any((d) => !d.isRest) &&
          result.routines.values.any((r) => r.exercises.isNotEmpty);
      return ok ? (plan: result, ai: true, split: split) : ruleEngine();
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.gemini_workout_service');
      return ruleEngine();
    }
  }

  static String _splitLabel(String splitType) {
    switch (splitType) {
      case 'ul':
        return 'an Upper/Lower split';
      case 'ppl':
        return 'a Push / Pull / Legs split';
      case 'ppl_ul':
        return 'Push, Pull and Legs days, then one Upper-body and one '
            'Lower-body day (every muscle twice a week)';
      case 'ul_ppl':
        return 'Upper and Lower days, then Push, Pull and Legs (every muscle '
            'twice a week)';
      case 'advanced':
        return 'Push / Pull / Legs twice, plus one Arms day';
      case 'bro_split':
        return 'a Bro split (one muscle group per day)';
      case 'full_body':
      case 'fb':
        return 'Full-Body sessions';
      case 'ai_decide':
        return 'the day order given below';
      default:
        return 'the split that best fits this athlete';
    }
  }

  /// How many of each target muscle the model is offered, best-ranked first.
  /// Every gate has already run, so the whole safe pool (140-180 exercises)
  /// would be fair game — but it does not fit NEXUS's own model's 4k context
  /// next to the answer, and a 2B picks better from a short, varied list:
  /// each target muscle gets its own few (quads and hamstrings apart, not 20
  /// quad moves under "Legs"), about 70 in all.
  static const Map<String, int> _perTarget = {
    'Chest': 8, 'Lats': 5, 'Upper Back': 5, 'Lower Back': 2, 'Shoulders': 8,
    'Quads': 7, 'Hamstrings': 5, 'Glutes': 4, 'Calves': 3, 'Traps': 3,
    'Triceps': 6, 'Biceps': 6, 'Abs': 4, 'Obliques': 2, 'Forearms': 3,
  };

  /// The candidates the model sees: per target muscle the best-ranked
  /// [_perTarget] (two more for a focus muscle), at least two compound and
  /// two isolation moves where the pool has them, and every exercise the
  /// player likes.
  @visibleForTesting
  static List<({ExerciseModel exercise, String muscle})> shortlist(
    List<({ExerciseModel exercise, String muscle})> safe, {
    TrainingProfile profile = TrainingProfile.none,
    List<String> focusMuscles = const [],
  }) {
    final byTarget = <String, List<({ExerciseModel exercise, String muscle})>>{};
    for (final c in safe) {
      final t = c.exercise.targetMuscleGroup.trim();
      byTarget.putIfAbsent(t.isEmpty ? c.muscle : t, () => []).add(c);
    }
    final focus = {for (final f in focusMuscles) f.toLowerCase()};
    final keep = <String>{};
    for (final e in byTarget.entries) {
      final pool = e.value;
      final grows = focus.contains(e.key.toLowerCase()) ||
          focus.contains(pool.first.muscle.toLowerCase());
      final n = (_perTarget[e.key] ?? 3) + (grows ? 2 : 0);
      final picked = pool.take(n).toList();
      // A day needs a big move and a finisher: at least two of each kind
      // where the pool has them, in place of the lowest-ranked of the other.
      bool compound(({ExerciseModel exercise, String muscle}) c) =>
          c.exercise.mechanics.trim().toLowerCase() == 'compound';
      for (final want in [true, false]) {
        if (n < 4) break;
        final missing = 2 - picked.where((c) => compound(c) == want).length;
        if (missing <= 0) continue;
        final extra = pool
            .skip(n)
            .where((c) => compound(c) == want)
            .take(missing)
            .toList();
        for (final x in extra) {
          // Never below two of the other kind either.
          if (picked.where((c) => compound(c) != want).length <= 2) break;
          picked[picked.lastIndexWhere((c) => compound(c) != want)] = x;
        }
      }
      keep.addAll(picked.map((c) => c.exercise.name));
    }
    return [
      for (final c in safe)
        if (keep.contains(c.exercise.name) ||
            profile.preferred.contains(c.exercise.name.toLowerCase()))
          c,
    ];
  }

  static const _years = [
    'under 6 months', '6-12 months', '1-3 years', 'over 3 years',
  ];
  static const _sleep = ['under 6 h', '6-7 h', '7-8 h', 'over 8 h'];

  /// The ATHLETE block: everything the player told «جهّز خطتك», shared by the
  /// plan prompt (NEXUS's own model was trained on it, keep it word for word)
  /// and the split prompt.
  static void _writeAthlete(
    StringBuffer b, {
    required String level,
    required TrainingProfile profile,
    required List<String> focusMuscles,
    required int sessionMinutes,
    required int yearsTraining,
    required int sleepBucket,
    required List<String> injuries,
  }) {
    b.writeln('ATHLETE:');
    final sex = profile.gender.toLowerCase();
    if (sex.startsWith('m') || sex.startsWith('f')) {
      b.writeln('- Sex: ${sex.startsWith('f') ? 'female' : 'male'}');
    }
    if (profile.age > 0) b.writeln('- Age: ${profile.age}');
    b.writeln('- Experience level: $level');
    if (yearsTraining >= 0 && yearsTraining < _years.length) {
      b.writeln('- Training regularly for: ${_years[yearsTraining]}');
    }
    if (profile.weight > 0) b.writeln('- Weight: ${profile.weight} kg');
    if (profile.bmi > 0) b.writeln('- BMI: ${profile.bmi}');
    if (profile.bodyFat > 0) {
      b.writeln('- Body fat: ${profile.bodyFat}%');
    }
    if (profile.muscleMass > 0) {
      b.writeln('- Muscle mass: ${profile.muscleMass} kg');
    }
    if (profile.normalizedGoal.isNotEmpty) {
      b.writeln('- Goal: ${profile.normalizedGoal}');
    }
    if (sleepBucket >= 0 && sleepBucket < _sleep.length) {
      b.writeln('- Usual sleep: ${_sleep[sleepBucket]}');
    }
    if (profile.lowRecovery) {
      b.writeln('- Recovery is limited right now (short sleep, a hard week '
          'or fasting).');
    }
    if (profile.place == 'home') {
      final kit = profile.homeEquipment.toList()..sort();
      b.writeln('- Trains at home with: '
          '${[...kit, 'bodyweight'].join(', ')}');
    } else {
      b.writeln('- Trains at the gym');
    }
    if (sessionMinutes > 0) {
      b.writeln('- Session length: $sessionMinutes min');
    }
    if (injuries.isNotEmpty) {
      b.writeln('- Injury: ${injuries.join(', ')}');
    }
    if (profile.cautionMuscles.isNotEmpty) {
      b.writeln('- Go easy on (near the injury): '
          '${(profile.cautionMuscles.toList()..sort()).join(', ')}');
    }
    if (focusMuscles.isNotEmpty) {
      b.writeln('- Wants to bring up: ${focusMuscles.join(', ')}');
    }
  }

  /// The prompt for «الذكاء يختار لك»: which of the splits the setup offers
  /// for [days] days suits this athlete. Starts unlike the plan prompt, so the
  /// function sends it to Gemini, not to NEXUS's own model (never trained on
  /// it).
  @visibleForTesting
  static String buildSplitPrompt({
    required String level,
    required int days,
    required List<String> options,
    required TrainingProfile profile,
    List<String> focusMuscles = const [],
    int sessionMinutes = 0,
    int yearsTraining = -1,
    int sleepBucket = -1,
    List<String> injuries = const [],
  }) {
    final b = StringBuffer()
      ..writeln('You are choosing the weekly training split for a gym '
          'athlete. Pick the ONE option below that suits this athlete best, '
          'using everything about them: level, years of training, goal, body '
          'composition, sleep and recovery, session length, where they train, '
          'injuries and the muscles they want to bring up.')
      ..writeln();
    _writeAthlete(
      b,
      level: level,
      profile: profile,
      focusMuscles: focusMuscles,
      sessionMinutes: sessionMinutes,
      yearsTraining: yearsTraining,
      sleepBucket: sleepBucket,
      injuries: injuries,
    );
    b
      ..writeln()
      ..writeln('OPTIONS for $days training days a week:');
    for (final id in options) {
      final hits = WorkoutPlanEngine.weeklyHitsForSplit(days, id).values;
      final week = WorkoutPlanEngine.weekForSplit(days, id);
      b.writeln('- $id: ${_splitLabel(id)}. Days: '
          '${week.map((d) => d.join(' + ')).join(', ')}. Each main muscle '
          '${hits.reduce(min)}-${hits.reduce(max)}x a week.');
    }
    b
      ..writeln()
      ..writeln('Return ONLY valid JSON: {"split":"<one option id>"}');
    return b.toString();
  }

  /// The split the AI picks for «الذكاء يختار لك», or null (no answer in
  /// time, or not one of [options]): the caller then keeps the app's own
  /// pick for the number of days. One option needs no question.
  static Future<String?> pickSplit({
    required String level,
    required int days,
    required TrainingProfile profile,
    List<String> focusMuscles = const [],
    int sessionMinutes = 0,
    int yearsTraining = -1,
    int sleepBucket = -1,
    List<String> injuries = const [],
  }) async {
    final options = [
      for (final id in WorkoutPlanEngine.splitOptions(days))
        if (WorkoutPlanEngine.splitLock(id, level: level, place: profile.place) ==
            null)
          id,
    ];
    if (options.length < 2) return options.isEmpty ? null : options.first;
    try {
      final raw = await GeminiProxy.generate(
        prompt: buildSplitPrompt(
          level: level,
          days: days,
          options: options,
          profile: profile,
          focusMuscles: focusMuscles,
          sessionMinutes: sessionMinutes,
          yearsTraining: yearsTraining,
          sleepBucket: sleepBucket,
          injuries: injuries,
        ),
        jsonOnly: true,
      ).timeout(const Duration(seconds: 20));
      return parseSplit(raw, options);
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.gemini_workout_service');
      return null;
    }
  }

  /// The option id in the model's answer, or null.
  @visibleForTesting
  static String? parseSplit(String raw, List<String> options) {
    try {
      final text = raw.substring(raw.indexOf('{'), raw.lastIndexOf('}') + 1);
      final split = (jsonDecode(text) as Map)['split'];
      return options.contains(split) ? split as String : null;
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.gemini_workout_service');
      return null;
    }
  }

  @visibleForTesting
  static String buildPrompt({
    required String level,
    required int days,
    required String splitType,
    required List<ExerciseModel> candidates,
    required TrainingProfile profile,
    int maxPerDay = 0,
    List<String> focusMuscles = const [],
    int sessionMinutes = 0,
    int yearsTraining = -1,
    int sleepBucket = -1,
    List<String> injuries = const [],
  }) {
    final b = StringBuffer();
    b.writeln(
        'You are an elite strength & conditioning coach. Design a weekly gym '
        'workout plan.');
    b.writeln();
    _writeAthlete(
      b,
      level: level,
      profile: profile,
      focusMuscles: focusMuscles,
      sessionMinutes: sessionMinutes,
      yearsTraining: yearsTraining,
      sleepBucket: sleepBucket,
      injuries: injuries,
    );
    b.writeln();
    b.writeln('PLAN:');
    b.writeln('- Training days per week: $days');
    b.writeln('- Use ${_splitLabel(splitType)}.');
    // The same days the app shows the player before they pick the split
    // (WorkoutPlanEngine.weekForSplit) — so "the app picks" and a named
    // split mean the same week whether the rules or the AI fill it in.
    final week = WorkoutPlanEngine.weekForSplit(days, splitType);
    if (week.isNotEmpty) {
      b.writeln('- The training days, in this order: '
          '${week.map((d) => d.join(' + ')).join(', ')}.');
    }
    b.writeln('- Analyse the body composition above to bias exercise selection '
        '(e.g. more compound/conditioning for higher body fat, more hypertrophy '
        'volume for muscle-building goals).');
    b.writeln();
    b.writeln('CANDIDATE EXERCISES (choose ONLY from these, by their number; '
        '★ = the athlete likes it):');
    var liked = 0;
    for (var i = 0; i < candidates.length; i++) {
      final e = candidates[i];
      final mech = e.mechanics.trim();
      final eq = e.equipmentRequired.trim();
      final likes = profile.preferred.contains(e.name.toLowerCase());
      if (likes) liked++;
      b.writeln('$i. ${cleanExerciseName(e.name)} — ${e.targetMuscleGroup}'
          '${mech.isNotEmpty ? ', $mech' : ''}'
          '${eq.isNotEmpty ? ', $eq' : ''}'
          '${likes ? ' ★' : ''}');
    }
    b.writeln();
    b.writeln('RULES:');
    b.writeln('- Exactly $days training days.');
    if (maxPerDay > 0) {
      b.writeln('- Each session must fit the athlete\'s time: at most '
          '$maxPerDay exercises per day.');
    } else {
      b.writeln('- 4 to 7 exercises per day.');
    }
    b.writeln('- Every muscle a day is named for gets at least one exercise '
        'that day.');
    if (focusMuscles.isNotEmpty) {
      b.writeln('- The athlete wants to bring up: ${focusMuscles.join(', ')}. '
          'Give those muscles one extra exercise on the days that train them.');
    }
    if (liked > 0) {
      b.writeln('- Use the ★ exercises on a day that trains their muscle.');
    }
    if (profile.cautionMuscles.isNotEmpty) {
      b.writeln('- For the muscles near the injury pick machine or cable '
          'exercises, at most 3 sets.');
    }
    if (profile.lowRecovery) {
      b.writeln('- Limited recovery: at most 3 sets per exercise.');
    }
    b.writeln('- Order each day compound-first, then isolation.');
    b.writeln('- NEVER repeat the same exercise number anywhere in the week.');
    b.writeln('- Only use exercise numbers from the list above.');
    b.writeln();
    b.writeln('Return ONLY valid JSON in exactly this shape:');
    b.writeln('{"days":[{"title":"Push","exercises":[{"n":0,"sets":4,'
        '"reps":"8-10"}]}]}');
    return b.toString();
  }

  // ── Parse Gemini JSON → WorkoutPlanResult ─────────────────────────────────
  static WorkoutPlanResult? _buildFromResponse({
    required String raw,
    required List<ExerciseModel> candidates,
    required Map<String, String> muscleOf,
    required List<String> trainingDays,
    required DateTime startDate,
    required String level,
    TrainingProfile profile = TrainingProfile.none,
    int maxPerDay = 0,
    List<String> focusMuscles = const [],
  }) {
    final jsonStr = _extractJson(raw);
    if (jsonStr == null) return null;
    dynamic decoded;
    try {
      decoded = jsonDecode(jsonStr);
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.gemini_workout_service');
      return null;
    }
    final daysJson = (decoded is Map ? decoded['days'] : null);
    if (daysJson is! List || daysJson.isEmpty) return null;

    // The AI days, capped to trainingDays: each pick a number from the list,
    // once in the week (enforced defensively).
    final titles = <String>[];
    final days = <List<AiPick>>[];
    final usedNames = <String>{};
    for (final d in daysJson) {
      if (days.length >= trainingDays.length) break;
      if (d is! Map) continue;
      final exs = d['exercises'];
      if (exs is! List) continue;
      final day = <AiPick>[];
      for (final ex in exs) {
        if (ex is! Map) continue;
        final n = (ex['n'] as num?)?.toInt();
        if (n == null || n < 0 || n >= candidates.length) continue;
        if (!usedNames.add(candidates[n].name.toLowerCase())) continue;
        day.add((
          n: n,
          sets: _clampSets((ex['sets'] as num?)?.toInt()),
          reps: _cleanReps(ex['reps']?.toString(), level),
        ));
      }
      if (day.isEmpty) continue;
      final title = (d['title'] as String?)?.trim();
      titles.add((title == null || title.isEmpty) ? 'Workout' : title);
      days.add(day);
    }
    repairDays(
      days,
      titles: titles,
      candidates: candidates,
      muscleOf: muscleOf,
      profile: profile,
      maxPerDay: maxPerDay,
      focusMuscles: focusMuscles,
    );

    final routines = <String, RoutineModel>{};
    // Exercise name → compound? The prompt ASKS for compound-first, but the
    // model does not always do it (a fly opened a chest day), so every AI
    // day is put in the rule engine's training order below.
    final compound = <String, bool>{
      for (final c in candidates)
        c.name: c.mechanics.trim().toLowerCase() == 'compound',
    };
    final parsedDays = <({String title, List<RoutineExercise> exercises})>[
      for (var i = 0; i < days.length; i++)
        if (days[i].isNotEmpty)
          (
            title: titles[i],
            exercises: WorkoutPlanEngine.orderDay([
              for (final p in days[i])
                RoutineExercise(
                  name: candidates[p.n].name,
                  sets: p.sets,
                  reps: p.reps,
                  restTime: _restForLevel(level),
                  // No made-up load: the model's default (60 kg) is not a
                  // suggestion.
                  weight: 0,
                  // The catalog muscle it was offered under (what swapping
                  // and the coach's views look exercises up by), not the
                  // free-text target.
                  muscleGroup: muscleOf[candidates[p.n].name] ??
                      candidates[p.n].targetMuscleGroup,
                ),
            ], compound),
          ),
    ];

    if (parsedDays.isEmpty) return null;

    // Map the AI days onto the player's chosen weekday slots, over the week.
    final plan = <WorkoutDay>[];
    int dayIdx = 0;
    for (int i = 0; i < 7; i++) {
      final date = startDate.add(Duration(days: i));
      final dayName = _weekdayName(date.weekday);
      final isTraining =
          trainingDays.contains(dayName) && dayIdx < parsedDays.length;
      if (isTraining) {
        final pd = parsedDays[dayIdx];
        final routineId = 'ai_${level}_${dayIdx}_${dayName.toLowerCase()}';
        routines[routineId] = RoutineModel(
          id: routineId,
          category: pd.title,
          routineName: pd.title,
          description: 'AI-generated based on your body data.',
          exercises: pd.exercises,
        );
        plan.add(WorkoutDay(
          dayName: dayName,
          date: date.day.toString(),
          fullDate: date.toIso8601String().split('T')[0],
          title: pd.title,
          categories: [pd.title],
          assignedRoutineId: routineId,
          assignedRoutineName: pd.title,
        ));
        dayIdx++;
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

    return WorkoutPlanResult(days: plan, routines: routines);
  }

  static const _smallMuscles = {'Traps', 'Forearms', 'Abs', 'Biceps', 'Triceps'};

  /// Mends, in place, what a model most often gets wrong, so a near miss
  /// still keeps the rules the prompt gave it:
  ///  - near the injury a free-weight move becomes an unused machine or
  ///    cable one for the same muscle (or goes, when none is left), where
  ///    the list has such moves at all;
  ///  - a focus muscle gets its extra exercise on a day that trains it;
  ///  - no more than [maxPerDay] exercises (a repeated muscle goes first);
  ///  - at most 3 sets near the injury or with limited recovery.
  /// On 402 ChatGPT plans it turned 36 of the failures into passes and broke
  /// none.
  @visibleForTesting
  static void repairDays(
    List<List<AiPick>> days, {
    required List<String> titles,
    required List<ExerciseModel> candidates,
    required Map<String, String> muscleOf,
    TrainingProfile profile = TrainingProfile.none,
    int maxPerDay = 0,
    List<String> focusMuscles = const [],
  }) {
    String muscle(int n) =>
        muscleOf[candidates[n].name] ?? candidates[n].targetMuscleGroup;
    bool steady(int n) {
      final eq = candidates[n].equipmentRequired.trim().toLowerCase();
      return eq == 'machine' ||
          eq == 'cable' ||
          candidates[n].name.toLowerCase().contains('smith');
    }

    final caution = profile.cautionMuscles;
    final steadyMuscles = {
      for (var n = 0; n < candidates.length; n++)
        if (caution.contains(muscle(n)) && steady(n)) muscle(n),
    };
    bool usable(int n) => !steadyMuscles.contains(muscle(n)) || steady(n);
    final used = {for (final d in days) for (final p in d) p.n};
    // The best-ranked unused move for [m] (the list is ranked), the same
    // target first: a hamstring curl stands in for a stiff-leg deadlift.
    int? spare(String m, {String target = ''}) {
      int? any;
      for (var n = 0; n < candidates.length; n++) {
        if (used.contains(n) || muscle(n) != m || !usable(n)) continue;
        if (candidates[n].targetMuscleGroup.trim() == target) return n;
        any ??= n;
      }
      return any;
    }

    // The last exercise whose muscle the day already trains twice.
    int lastRepeat(List<AiPick> day, {Set<String> keep = const {}}) {
      final count = <String, int>{};
      for (final p in day) {
        count.update(muscle(p.n), (c) => c + 1, ifAbsent: () => 1);
      }
      return day.lastIndexWhere(
          (p) => count[muscle(p.n)]! > 1 && !keep.contains(muscle(p.n)));
    }

    final cap = maxPerDay > 0 ? maxPerDay : 7;
    // The focus muscles as the list names them.
    final focus = {
      for (final f in focusMuscles)
        muscleOf.values.firstWhere((m) => m.toLowerCase() == f.toLowerCase(),
            orElse: () => f),
    };
    for (var i = 0; i < days.length; i++) {
      final day = days[i];
      final kept = <AiPick>[];
      for (final p in day) {
        // Core work is bodyweight by nature; it stays.
        if (usable(p.n) || muscle(p.n) == 'Abs') {
          kept.add(p);
          continue;
        }
        final alt = spare(muscle(p.n),
            target: candidates[p.n].targetMuscleGroup.trim());
        if (alt == null) continue;
        used.add(alt);
        kept.add((n: alt, sets: p.sets, reps: p.reps));
      }
      day
        ..clear()
        ..addAll(kept);
      while (day.length > cap) {
        final k = lastRepeat(day);
        day.removeAt(k >= 0 ? k : day.length - 1);
      }
      for (final f in focus) {
        final have = day.where((p) => muscle(p.n) == f).length;
        final trains = have > 0 || titles[i].toLowerCase().contains('full');
        // A short day has no slot to spare.
        if (!trains ||
            day.length < 5 ||
            have >= (_smallMuscles.contains(f) ? 1 : 2)) {
          continue;
        }
        final alt = spare(f);
        if (alt == null) continue;
        final add = (n: alt, sets: day.last.sets, reps: day.last.reps);
        if (day.length < cap) {
          day.add(add);
        } else {
          final k = lastRepeat(day, keep: focus);
          if (k < 0) continue;
          day[k] = add;
        }
        used.add(alt);
      }
      for (var j = 0; j < day.length; j++) {
        final p = day[j];
        if (p.sets > 3 &&
            (profile.lowRecovery || caution.contains(muscle(p.n)))) {
          day[j] = (n: p.n, sets: 3, reps: p.reps);
        }
      }
    }
  }

  // ── Small helpers ─────────────────────────────────────────────────────────
  static String? _extractJson(String raw) {
    var s = raw.trim();
    // Strip ```json fences if present.
    if (s.startsWith('```')) {
      s = s.replaceFirst(RegExp(r'^```[a-zA-Z]*'), '').trim();
      if (s.endsWith('```')) s = s.substring(0, s.length - 3).trim();
    }
    final start = s.indexOf('{');
    final end = s.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    return s.substring(start, end + 1);
  }

  static int _clampSets(int? s) => (s == null || s < 2 || s > 6) ? 4 : s;

  static String _cleanReps(String? reps, String level) {
    final r = (reps ?? '').trim();
    if (RegExp(r'^\d+(\s*-\s*\d+)?$').hasMatch(r)) return r;
    switch (level) {
      case 'advanced':
        return '6-10';
      case 'intermediate':
        return '8-12';
      default:
        return '10-12';
    }
  }

  static int _restForLevel(String level) {
    switch (level) {
      case 'advanced':
        return 90;
      case 'intermediate':
        return 75;
      default:
        return 60;
    }
  }

  static String _weekdayName(int weekday) {
    const names = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    return names[(weekday - 1).clamp(0, 6)];
  }
}
