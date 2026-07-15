import 'dart:convert';

import '../../../core/services/gemini_proxy_service.dart';
import '../../gym/models/exercise_model.dart';
import '../models/routine_model.dart';
import '../providers/split_setup_provider.dart' show WorkoutDay;
import 'workout_plan_engine.dart';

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
  static Future<WorkoutPlanResult> generate({
    required String experienceLevel,
    required int daysPerWeek,
    required String splitType,
    required List<String> trainingDays,
    required Map<String, List<ExerciseModel>> exerciseCatalog,
    required DateTime startDate,
    Map<String, List<String>> customDayMuscles = const {},
    TrainingProfile profile = TrainingProfile.none,
  }) async {
    WorkoutPlanResult ruleEngine() => WorkoutPlanEngine.generate(
          experienceLevel: experienceLevel,
          daysPerWeek: daysPerWeek,
          splitType: splitType,
          trainingDays: trainingDays,
          exerciseCatalog: exerciseCatalog,
          startDate: startDate,
          customDayMuscles: customDayMuscles,
          profile: profile,
        );

    // Build-My-Own is fully manual; and guard against empty inputs.
    if (splitType == 'custom' ||
        exerciseCatalog.isEmpty ||
        trainingDays.isEmpty) {
      return ruleEngine();
    }

    try {
      final level = WorkoutPlanEngine.normalizeLevel(experienceLevel);

      // 1. Flatten the catalog into level-appropriate candidates, numbered.
      final candidates = _candidates(exerciseCatalog, level);
      if (candidates.length < 4) return ruleEngine();

      // 2. Ask Gemini for a structured plan (picking exercises by number).
      final prompt = _buildPrompt(
        level: level,
        days: trainingDays.length,
        splitType: splitType,
        candidates: candidates,
        profile: profile,
      );
      // Short timeout: if Gemini is slow, fall back to the instant rule engine
      // rather than making the player wait. (GeminiProxy's own timeout is 120s,
      // far too long for this in-flow generation.)
      final raw = await GeminiProxy.generate(prompt: prompt, jsonOnly: true)
          .timeout(const Duration(seconds: 22));

      final result = _buildFromResponse(
        raw: raw,
        candidates: candidates,
        trainingDays: trainingDays,
        startDate: startDate,
        level: level,
      );

      // Sanity: at least one real training day with exercises, else fall back.
      final ok = result != null &&
          result.days.any((d) => !d.isRest) &&
          result.routines.values.any((r) => r.exercises.isNotEmpty);
      return ok ? result : ruleEngine();
    } catch (_) {
      return ruleEngine();
    }
  }

  // ── Candidate list (level-filtered, flattened, numbered) ──────────────────
  static List<ExerciseModel> _candidates(
    Map<String, List<ExerciseModel>> catalog,
    String level,
  ) {
    // Cumulative level ceiling: beginner→B, intermediate→B+I, advanced→all.
    final allowed = <String>{'beginner'};
    if (level == 'intermediate' || level == 'advanced') {
      allowed.add('intermediate');
    }
    if (level == 'advanced') allowed.add('advanced');

    final out = <ExerciseModel>[];
    final seen = <String>{};
    for (final list in catalog.values) {
      for (final e in list) {
        final lvl = e.experienceLevel.trim().toLowerCase();
        if (lvl.isNotEmpty && !allowed.contains(lvl)) continue;
        if (seen.add(e.name.toLowerCase())) out.add(e);
      }
    }
    return out;
  }

  static String _splitLabel(String splitType) {
    switch (splitType) {
      case 'ul':
        return 'an Upper/Lower split';
      case 'ppl':
      case 'ppl_ul':
        return 'a Push / Pull / Legs split';
      case 'bro_split':
        return 'a Bro split (one muscle group per day)';
      case 'full_body':
        return 'Full-Body sessions';
      case 'ai_decide':
      default:
        return 'the split that best fits this athlete';
    }
  }

  static String _buildPrompt({
    required String level,
    required int days,
    required String splitType,
    required List<ExerciseModel> candidates,
    required TrainingProfile profile,
  }) {
    final b = StringBuffer();
    b.writeln(
        'You are an elite strength & conditioning coach. Design a weekly gym '
        'workout plan.');
    b.writeln('');
    b.writeln('ATHLETE:');
    b.writeln('- Experience level: $level');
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
    b.writeln('');
    b.writeln('PLAN:');
    b.writeln('- Training days per week: $days');
    b.writeln('- Use ${_splitLabel(splitType)}.');
    b.writeln('- Analyse the body composition above to bias exercise selection '
        '(e.g. more compound/conditioning for higher body fat, more hypertrophy '
        'volume for muscle-building goals).');
    b.writeln('');
    b.writeln('CANDIDATE EXERCISES (choose ONLY from these, by their number):');
    for (var i = 0; i < candidates.length; i++) {
      final e = candidates[i];
      final mech = e.mechanics.trim();
      final eq = e.equipmentRequired.trim();
      b.writeln('$i. ${e.name} — ${e.targetMuscleGroup}'
          '${mech.isNotEmpty ? ', $mech' : ''}'
          '${eq.isNotEmpty ? ', $eq' : ''}');
    }
    b.writeln('');
    b.writeln('RULES:');
    b.writeln('- Exactly $days training days.');
    b.writeln('- 4 to 7 exercises per day.');
    b.writeln('- Order each day compound-first, then isolation.');
    b.writeln('- NEVER repeat the same exercise number anywhere in the week.');
    b.writeln('- Only use exercise numbers from the list above.');
    b.writeln('');
    b.writeln('Return ONLY valid JSON in exactly this shape:');
    b.writeln('{"days":[{"title":"Push","exercises":[{"n":0,"sets":4,'
        '"reps":"8-10"}]}]}');
    return b.toString();
  }

  // ── Parse Gemini JSON → WorkoutPlanResult ─────────────────────────────────
  static WorkoutPlanResult? _buildFromResponse({
    required String raw,
    required List<ExerciseModel> candidates,
    required List<String> trainingDays,
    required DateTime startDate,
    required String level,
  }) {
    final jsonStr = _extractJson(raw);
    if (jsonStr == null) return null;
    dynamic decoded;
    try {
      decoded = jsonDecode(jsonStr);
    } catch (_) {
      return null;
    }
    final daysJson = (decoded is Map ? decoded['days'] : null);
    if (daysJson is! List || daysJson.isEmpty) return null;

    final routines = <String, RoutineModel>{};
    final usedNames = <String>{}; // enforce weekly no-repeat defensively
    // Ordered list of (title, exercises) parsed from AI, capped to trainingDays.
    final parsedDays = <({String title, List<RoutineExercise> exercises})>[];

    for (final d in daysJson) {
      if (parsedDays.length >= trainingDays.length) break;
      if (d is! Map) continue;
      final title = (d['title'] as String?)?.trim();
      final exs = d['exercises'];
      if (exs is! List) continue;
      final exercises = <RoutineExercise>[];
      for (final ex in exs) {
        if (ex is! Map) continue;
        final n = (ex['n'] as num?)?.toInt();
        if (n == null || n < 0 || n >= candidates.length) continue;
        final model = candidates[n];
        if (usedNames.contains(model.name.toLowerCase())) continue; // no repeat
        usedNames.add(model.name.toLowerCase());
        exercises.add(RoutineExercise(
          name: model.name,
          sets: _clampSets((ex['sets'] as num?)?.toInt()),
          reps: _cleanReps(ex['reps'] as String?, level),
          restTime: _restForLevel(level),
          muscleGroup: model.targetMuscleGroup,
        ));
      }
      if (exercises.isEmpty) continue;
      parsedDays.add((
        title: (title == null || title.isEmpty) ? 'Workout' : title,
        exercises: exercises,
      ));
    }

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
