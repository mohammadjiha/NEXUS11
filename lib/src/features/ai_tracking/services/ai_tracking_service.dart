import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/gemini_proxy_service.dart';
import '../../../core/services/notification_service.dart';
import '../../coaching/services/jordan_meal_plan.dart';
import '../../smart_workout/models/routine_model.dart';
import '../data/ai_tracking_repository.dart';
import '../models/ai_tracking_models.dart';

final aiTrackingServiceProvider = Provider<AiTrackingService>((ref) {
  return AiTrackingService(ref.read(aiTrackingRepositoryProvider));
});

/// Why an analysis run produced no result — lets the UI tell "you have no
/// logged data yet" apart from "the request itself failed".
enum AiAnalyzeStatus { ok, noData, failed }

class AiAnalyzeOutcome {
  final AiTrackingAnalysis? analysis;
  final AiAnalyzeStatus status;

  const AiAnalyzeOutcome(this.analysis, this.status);
}

/// Builds a compact snapshot of the player's data, sends it to Gemini through
/// the existing secure proxy, and stores the structured result under
/// `users/{uid}/aiTracking/*` — never anywhere else.
class AiTrackingService {
  final AiTrackingRepository _repo;

  AiTrackingService(this._repo);

  /// Runs today's analysis once per day. Call fire-and-forget on app open.
  /// Shows a local notification if the analysis produced alerts.
  /// [followedPlan] is the weekly plan the player actually follows (coach or
  /// self) from `followedWeeklyPlanProvider` — used so exercise-swap
  /// suggestions reference real exercise names.
  Future<AiTrackingAnalysis?> runDailyIfNeeded(
    String uid, {
    String languageCode = 'en',
    Map<String, RoutineModel> followedPlan = const {},
  }) async {
    try {
      final today = AiTrackingRepository.dateKey(DateTime.now());
      final existing = await _repo.getAnalysis(uid, today);
      if (existing != null && !needsRerun(existing, languageCode)) {
        return existing;
      }

      // A re-run for a language switch doesn't notify again: the player has
      // already seen today's alerts.
      final outcome = await analyzeNow(uid,
          languageCode: languageCode,
          notify: existing == null,
          followedPlan: followedPlan);
      return outcome.analysis;
    } catch (e) {
      // Swallow quietly (incl. permission-denied when the user was signed out
      // mid-flight, e.g. a device-locked login). Never surface to Crashlytics
      // or block the dashboard — the daily analysis is best-effort.
      debugPrint('runDailyIfNeeded skipped: $e');
      return null;
    }
  }

  /// True when today's [existing] analysis is in another language than the
  /// app is in now (the player switched language after it ran). Not when the
  /// player has already answered one of its suggestions.
  static bool needsRerun(AiTrackingAnalysis existing, String languageCode) {
    final want = languageCode == 'ar' ? 'ar' : 'en';
    return existing.language != want && !existing.hasResponses;
  }

  /// Whether [runDailyIfNeeded] would call the model right now — so a screen
  /// can show "analysing…" only when something is actually being analysed.
  Future<bool> dailyRunPending(String uid, String languageCode) async {
    final today = AiTrackingRepository.dateKey(DateTime.now());
    final existing = await _repo.getAnalysis(uid, today);
    return existing == null || needsRerun(existing, languageCode);
  }

  /// Full analysis run. [notify] shows a local banner when alerts exist.
  Future<AiAnalyzeOutcome> analyzeNow(
    String uid, {
    String languageCode = 'en',
    bool notify = false,
    Map<String, RoutineModel> followedPlan = const {},
  }) async {
    try {
      final snapshot = await _repo.fetchSnapshot(uid);
      if (!snapshot.hasAnyData) {
        // nothing logged yet — not a failure
        return const AiAnalyzeOutcome(null, AiAnalyzeStatus.noData);
      }

      final prompt = buildPrompt(snapshot,
          languageCode: languageCode, followedPlan: followedPlan);
      final text = await GeminiProxy.generate(prompt: prompt, jsonOnly: true);
      if (text.isEmpty) {
        return const AiAnalyzeOutcome(null, AiAnalyzeStatus.failed);
      }

      final analysis = _parse(text, languageCode);
      if (analysis == null) {
        return const AiAnalyzeOutcome(null, AiAnalyzeStatus.failed);
      }

      await _repo.saveAnalysis(uid, analysis);

      if (notify && analysis.alerts.isNotEmpty) {
        final first = analysis.alerts.first;
        await NotificationService.showLocal(
          title: first.title,
          body: first.body,
          route: '/ai_tracking',
        );
      }
      return AiAnalyzeOutcome(analysis, AiAnalyzeStatus.ok);
    } catch (e) {
      debugPrint('AI tracking analysis failed: $e');
      return const AiAnalyzeOutcome(null, AiAnalyzeStatus.failed);
    }
  }

  // ── Prompt ─────────────────────────────────────────────────────────────────

  @visibleForTesting
  String buildPrompt(
    AiDataSnapshot s, {
    String languageCode = 'en',
    Map<String, RoutineModel> followedPlan = const {},
  }) {
    final b = StringBuffer();

    // Body
    final body = s.body;
    b.writeln('BODY:');
    if (body.weight > 0) {
      b.writeln(
          '- weight ${body.weight}kg (previous ${body.previousWeight}kg, start ${body.initialWeight}kg)');
    }
    if (body.bodyFat > 0) {
      b.writeln(
          '- bodyFat ${body.bodyFat}% (previous ${body.previousBodyFat}%)');
    }
    if (body.muscleMass > 0) {
      b.writeln(
          '- muscleMass ${body.muscleMass}kg (previous ${body.previousMuscleMass}kg)');
    }
    if (body.goal.isNotEmpty) b.writeln('- goal: ${body.goal}');
    if (body.experienceLevel.isNotEmpty) {
      b.writeln('- level: ${body.experienceLevel}');
    }
    if (body.age > 0) b.writeln('- age: ${body.age}');

    // Heart rate + sleep
    final hm = s.healthMetrics;
    if (hm != null) {
      b.writeln('HEART & SLEEP:');
      if (hm['heartRateBpm'] != null) {
        b.writeln('- latest HR: ${hm['heartRateBpm']} bpm');
      }
      final samples = hm['heartRateSamples'];
      if (samples is List && samples.isNotEmpty) {
        final values = samples
            .map((e) => (e is Map ? e['v'] : null))
            .whereType<num>()
            .toList();
        if (values.isNotEmpty) {
          final avg =
              (values.reduce((a, c) => a + c) / values.length).round();
          values.sort();
          b.writeln(
              '- HR samples (recent): avg $avg, min ${values.first}, max ${values.last}, n=${values.length}');
        }
      }
      if (hm['sleepMinutes'] is num) {
        b.writeln(
            '- last sleep: ${((hm['sleepMinutes'] as num) / 60).toStringAsFixed(1)}h, quality: ${hm['sleepQuality'] ?? '?'}');
      }
    }

    // Workouts (last 30 days, newest first)
    b.writeln('WORKOUTS (newest first):');
    if (s.workouts.isEmpty) b.writeln('- none logged');
    for (final w in s.workouts.take(20)) {
      final date = w.timestampIso?.split('T').first ?? w.date;
      b.write(
          '- $date | ${w.routineName} (${w.category}) ${w.completedSets}/${w.totalSets} sets, ${w.durationMinutes}min');
      // Per-exercise top set so the AI can see load/rep trends per exercise.
      final log = w.exercisesLog;
      if (log is List && log.isNotEmpty) {
        final parts = <String>[];
        for (final ex in log) {
          if (ex is! Map) continue;
          final name = ex['name'];
          final sets = ex['sets'];
          if (sets is! List) continue;
          double bestKg = 0;
          String bestReps = '';
          int skipped = 0;
          for (final st in sets) {
            if (st is! Map) continue;
            if (st['skipped'] == true) {
              skipped++;
              continue;
            }
            final kg = double.tryParse('${st['kg']}') ?? 0;
            if (kg >= bestKg) {
              bestKg = kg;
              bestReps = '${st['reps']}';
            }
          }
          parts.add(
              '$name ${bestKg}kg x$bestReps${skipped > 0 ? ' (skipped $skipped)' : ''}');
        }
        if (parts.isNotEmpty) b.write(' | ${parts.join('; ')}');
      }
      b.writeln();
    }

    // PRs
    if (s.personalRecords.isNotEmpty) {
      final prs = s.personalRecords.entries
          .take(15)
          .map((e) => '${e.key}: ${e.value}kg')
          .join(', ');
      b.writeln('PERSONAL RECORDS: $prs');
    }

    // Nutrition compliance (last 14 days, newest first) — whichever plan the
    // player follows: the coach meal plan ticks AND/OR the in-page AI meal
    // schedule ticks.
    b.writeln('NUTRITION (meal-plan compliance, newest first):');
    bool anyNutrition = false;
    for (final d in s.nutritionDays) {
      if (d.totalCount == 0) continue;
      anyNutrition = true;
      b.writeln(
          '- ${d.date}: ${d.completedCount}/${d.totalCount} meals (${(d.complianceRate * 100).round()}%) [coach plan]');
    }
    for (final t in s.aiMealTicks) {
      anyNutrition = true;
      b.write(
          '- ${t['date']}: ${t['completed']}/${t['total']} meals [AI meal schedule]');
      if (t['rating'] != null) b.write(' | player rating ${t['rating']}/5');
      if (t['review'] != null) b.write(' | player said: "${t['review']}"');
      b.writeln();
    }
    if (!anyNutrition) b.writeln('- no meal tracking logged');

    // Sessions played from the AI plan + the player's own post-workout
    // reviews — the most direct signal of how the plan actually feels.
    if (s.aiSessions.isNotEmpty) {
      b.writeln('AI PLAN SESSIONS + PLAYER FEEDBACK (newest first):');
      for (final ses in s.aiSessions.take(10)) {
        final date =
            (ses['timestampIso'] as String?)?.split('T').first ?? '?';
        b.write(
            '- $date | ${ses['routineName'] ?? ''} ${ses['completedSets'] ?? 0}/${ses['totalSets'] ?? 0} sets, ${ses['durationMinutes'] ?? 0}min');
        if (ses['rating'] != null) b.write(' | rating ${ses['rating']}/5');
        if (ses['review'] is String && '${ses['review']}'.isNotEmpty) {
          b.write(' | player said: "${ses['review']}"');
        }
        b.writeln();
      }
    }

    // Current plan — needed so exercise_swap suggestions reference real names.
    // Priority: the AI plan (what the player actually trains inside this
    // page), else the plan they follow (coach OR self), else the coach doc.
    final planForPrompt = s.aiPlan.isEmpty
        ? (followedPlan.isNotEmpty ? followedPlan : s.coachPlan.days)
        : s.aiPlan.days;
    if (planForPrompt.isNotEmpty) {
      b.writeln('CURRENT WEEKLY PLAN:');
      planForPrompt.forEach((day, routine) {
        final names = routine.exercises
            .map((e) => '${e.name} (${e.sets}x${e.reps})')
            .join(', ');
        b.writeln('- $day: ${routine.routineName} [$names]');
      });
    }

    final langDirective = languageCode == 'ar'
        ? '\nLANGUAGE: Write ALL human-readable string VALUES (title, body, '
            'summary, reason, advice) in natural conversational Arabic '
            '(العربية) a Jordanian gym-goer would use. Keep JSON keys, day '
            'codes (MON..SUN), exercise "name" fields, numbers and units in '
            'English/as-is.'
        : '';

    return '''
You are an elite AI performance analyst for a gym app. Below is one player's real logged data. Your job is to find the SMART LINKS between nutrition, workout performance, heart rate, sleep and body composition — e.g. "your meal compliance was low the day before, and your squat volume dropped 15% the next session", or "your heart rate spikes abnormally in exercise X right after exercise Y".

DATA:
${b.toString()}

Analyze ONLY what the data actually shows. Do NOT invent numbers that are not derivable from the data. If there is too little data for a category, say so briefly in the summary instead of fabricating insights.

Return STRICT JSON in EXACTLY this structure (no markdown, no extra keys):
{
  "summary": "2-4 sentence overall picture of the player's current state and trend.",
  "score": 78,
  "insights": [
    {"id": "i1", "title": "short title", "body": "specific, data-grounded explanation of a link between two or more of: nutrition, performance, heart rate, sleep, body.", "category": "link", "severity": "info"}
  ],
  "alerts": [
    {"id": "a1", "title": "short alert title", "body": "what went wrong and what it caused, e.g. poor eating yesterday -> weak session today.", "category": "nutrition", "severity": "warning"}
  ],
  "suggestions": [
    {"id": "s1", "type": "exercise_swap", "title": "Replace X with Y next week", "reason": "why, grounded in the data", "day": "MON", "oldExerciseName": "EXACT name from CURRENT WEEKLY PLAN", "newExercise": {"name": "New Exercise", "sets": 4, "reps": "8-10", "weight": 40.0, "restTime": 90, "muscleGroup": "Chest"}},
    {"id": "s2", "type": "nutrition", "title": "short title", "reason": "why", "advice": "concrete food/meal advice"},
    {"id": "s3", "type": "training_adjust", "title": "short title", "reason": "why", "advice": "concrete training advice (volume, rest, intensity)"}
  ]
}

RULES:
- "score" is 0-100 overall readiness/consistency based on the data.
- "category" must be one of: nutrition, performance, heart, body, recovery, link.
- "severity" must be one of: info, warning, critical.
- 2-5 insights, 0-3 alerts (ONLY real problems — empty array if none), 1-4 suggestions.
- "exercise_swap" suggestions are ONLY allowed if CURRENT WEEKLY PLAN is present, and "oldExerciseName" MUST match an exercise name from it EXACTLY.
- Every suggestion must be a CONCRETE, appliable change (specific exercises, sets, reps, weights, rest, meals or foods) — never vague advice like "focus more" or "track your meals". If it cannot be applied to the plan or meal schedule, put it in insights instead.
- Every insight/alert/suggestion must cite the actual pattern in the data (dates, drops, spikes) inside its body/reason text.
- PLAYER FEEDBACK (ratings and "player said" quotes) is the strongest signal — if the player reported pain, fatigue, hunger or that something felt wrong, your suggestions MUST address it directly and reference their words.
$langDirective''';
  }

  // ── Full weekly plan generation ────────────────────────────────────────────

  /// Asks the AI to build a complete, structured training week from the
  /// player's data and saves it as the AI plan (aiTracking/ai_plan ONLY).
  Future<bool> generateWeeklyPlan(
    String uid, {
    String languageCode = 'en',
    Map<String, RoutineModel> followedPlan = const {},
    String? directive,
  }) async {
    try {
      final s = await _repo.fetchSnapshot(uid);
      var prompt =
          _weeklyPlanPrompt(s, followedPlan, languageCode: languageCode);
      if (directive != null && directive.trim().isNotEmpty) {
        prompt += '\nEXTRA REQUIREMENT (must be applied): $directive';
      }
      final text = await GeminiProxy.generate(prompt: prompt, jsonOnly: true);
      if (text.isEmpty) return false;

      final map = jsonDecode(_stripFences(text)) as Map<String, dynamic>;
      final days = _parseWeeklyDays(map);
      if (days.isEmpty) return false;
      await _repo.saveAiPlan(uid, AiPlan(days: days));
      return true;
    } catch (e) {
      debugPrint('AI weekly plan generation failed: $e');
      return false;
    }
  }

  /// Parses `{days: {MON: {...}}}` into weekday → routine, defensively.
  Map<String, RoutineModel> _parseWeeklyDays(Map<String, dynamic> map) {
    final rawDays = map['days'];
    if (rawDays is! Map) return {};

    const codes = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    final days = <String, RoutineModel>{};
    rawDays.forEach((key, value) {
      if (!codes.contains(key) || value is! Map) return;
      final v = Map<String, dynamic>.from(value);
      final exercises = <RoutineExercise>[];
      final rawEx = v['exercises'];
      if (rawEx is List) {
        for (final e in rawEx) {
          if (e is! Map) continue;
          final name = '${e['name'] ?? ''}'.trim();
          if (name.isEmpty) continue;
          exercises.add(RoutineExercise(
            name: name,
            sets: ((e['sets'] as num?)?.toInt() ?? 3).clamp(1, 8),
            reps: '${e['reps'] ?? '8-12'}',
            weight: (e['weight'] as num?)?.toDouble() ?? 0.0,
            restTime: ((e['restTime'] as num?)?.toInt() ?? 90).clamp(15, 300),
            muscleGroup: e['muscleGroup'] as String?,
          ));
        }
      }
      if (exercises.isEmpty) return;
      days['$key'] = RoutineModel(
        id: 'ai_$key',
        category: v['category'] as String? ?? 'AI',
        routineName: v['routineName'] as String? ?? 'AI $key',
        description: v['description'] as String? ?? '',
        exercises: exercises,
      );
    });
    return days;
  }

  /// Applies an accepted 'training_adjust' suggestion CONCRETELY: sends the
  /// current plan + the accepted change to the AI and saves the updated week
  /// (aiTracking/ai_plan only). Falls back to full generation if no plan yet.
  Future<bool> applyTrainingAdjust(
    String uid,
    AiSuggestion suggestion, {
    String languageCode = 'en',
    Map<String, RoutineModel> followedPlan = const {},
  }) async {
    try {
      final s = await _repo.fetchSnapshot(uid);
      final base = s.aiPlan.isEmpty
          ? (followedPlan.isNotEmpty ? followedPlan : s.coachPlan.days)
          : s.aiPlan.days;
      final directive =
          '${suggestion.title}. ${suggestion.reason}. ${suggestion.advice ?? ''}';

      if (base.isEmpty) {
        return await generateWeeklyPlan(uid,
            languageCode: languageCode,
            followedPlan: followedPlan,
            directive: directive);
      }

      final b = StringBuffer();
      base.forEach((day, r) {
        b.writeln(
            '- $day: ${r.routineName} (${r.category}) [${r.exercises.map((e) => '${e.name} ${e.sets}x${e.reps} @${e.weight}kg rest ${e.restTime}s').join('; ')}]');
      });

      final langDirective = languageCode == 'ar'
          ? '\nLANGUAGE: "routineName", "category", "description" in Arabic; exercise "name" values in standard English gym terms; day keys MON..SUN as-is.'
          : '';

      final prompt = '''
You are an elite strength coach. Here is a player's current weekly plan:

${b.toString()}

The player ACCEPTED this change — you MUST apply it concretely to the plan:
"$directive"

Return the FULL UPDATED week as STRICT JSON, EXACTLY this structure (same as before but with the change applied — modify sets/reps/weights/rest/exercises/order/days as the change requires, keep everything unrelated unchanged):
{
  "days": {
    "MON": {"routineName": "Push", "category": "Chest/Shoulders/Triceps", "description": "one line", "exercises": [
      {"name": "Barbell Bench Press", "sets": 4, "reps": "6-8", "weight": 60.0, "restTime": 120, "muscleGroup": "Chest"}
    ]}
  }
}
Only training days as keys. No markdown, no extra keys.$langDirective''';

      final text = await GeminiProxy.generate(prompt: prompt, jsonOnly: true);
      if (text.isEmpty) return false;
      final days =
          _parseWeeklyDays(jsonDecode(_stripFences(text)) as Map<String, dynamic>);
      if (days.isEmpty) return false;
      await _repo.saveAiPlan(uid, AiPlan(days: days));
      return true;
    } catch (e) {
      debugPrint('AI training adjust failed: $e');
      return false;
    }
  }

  String _weeklyPlanPrompt(
    AiDataSnapshot s,
    Map<String, RoutineModel> followedPlan, {
    String languageCode = 'en',
  }) {
    final b = StringBuffer();
    final body = s.body;
    b.writeln('PLAYER:');
    if (body.age > 0) b.writeln('- age ${body.age}');
    if (body.weight > 0) b.writeln('- weight ${body.weight}kg');
    if (body.goal.isNotEmpty) b.writeln('- goal: ${body.goal}');
    b.writeln('- level: ${body.experienceLevel}');
    if (s.personalRecords.isNotEmpty) {
      b.writeln('- PRs: ${s.personalRecords.entries.take(12).map((e) => '${e.key} ${e.value}kg').join(', ')}');
    }
    if (s.workouts.isNotEmpty) {
      b.writeln('- recent sessions: ${s.workouts.take(8).map((w) => '${w.routineName}(${w.completedSets}/${w.totalSets})').join(', ')}');
    }
    final basePlan = followedPlan.isNotEmpty ? followedPlan : s.coachPlan.days;
    if (basePlan.isNotEmpty) {
      b.writeln('CURRENT PLAN (for reference):');
      basePlan.forEach((day, r) => b.writeln(
          '- $day: ${r.exercises.map((e) => e.name).join(', ')}'));
    }

    final langDirective = languageCode == 'ar'
        ? '\nLANGUAGE: "routineName", "category" and "description" values in Arabic. Exercise "name" values stay in standard English gym terms (e.g. "Incline Dumbbell Press"). Day keys MON..SUN stay as-is.'
        : '';

    return '''
You are an elite strength coach. Build a COMPLETE structured weekly gym plan for this player.

${b.toString()}

REQUIREMENTS:
- 3 to 6 training days depending on the player's level and recent consistency (beginner/inconsistent = fewer days). Omit rest days entirely.
- Each training day: 4 to 6 exercises, a clear split with NO random mixing (e.g. Push / Pull / Legs, or Upper / Lower). Cover every major muscle group across the week.
- Order exercises correctly: heavy compounds first, isolation last.
- Use SHORT standard exercise names ("Barbell Bench Press", not long video-guide titles).
- Start weights from the player's PRs when available (about 70-80% of PR), otherwise 0.
- Return STRICT JSON only, EXACTLY:
{
  "days": {
    "MON": {"routineName": "Push", "category": "Chest/Shoulders/Triceps", "description": "one line why", "exercises": [
      {"name": "Barbell Bench Press", "sets": 4, "reps": "6-8", "weight": 60.0, "restTime": 120, "muscleGroup": "Chest"}
    ]}
  }
}
Only include training days as keys (MON..SUN). No markdown, no extra keys.
$langDirective''';
  }

  // ── AI meal schedule generation ────────────────────────────────────────────

  /// Builds a daily meal schedule and saves it as aiTracking/ai_meal_plan.
  /// The player ticks these meals inside the AI Tracking page only.
  Future<bool> generateMealPlan(
    String uid, {
    String languageCode = 'en',
    String? directive,
  }) async {
    try {
      final s = await _repo.fetchSnapshot(uid);
      final body = s.body;
      var prompt = '''
You are an elite nutritionist. Build ONE daily meal schedule for this gym player.

PLAYER:
- age ${body.age}, weight ${body.weight}kg, height ${body.height}cm
- goal: ${body.goal.isNotEmpty ? body.goal : 'general fitness'}, level: ${body.experienceLevel}
- BMR: ${body.bmr > 0 ? '${body.bmr} kcal' : 'unknown'}

RULES:
- 4 to 6 meals with times spaced through the day.
${basketRuleLine()}
- Calories must fit the player's goal and BMR.
- Return STRICT JSON only, EXACTLY:
{
  "totalCalories": 2400,
  "totalProtein": 150,
  "note": "one short line on the strategy",
  "meals": [
    {"name": "Breakfast", "time": "08:00", "items": "Oats with milk and banana — 80g oats, 1 cup milk", "calories": 420, "protein": 22}
  ]
}
${languageCode == 'ar' ? 'LANGUAGE: write "name", "items" and "note" values in natural Arabic. Keep JSON keys, times and numbers as-is.' : ''}''';
      if (directive != null && directive.trim().isNotEmpty) {
        prompt += '\nEXTRA REQUIREMENT (must be applied): $directive';
      }

      final text = await GeminiProxy.generate(prompt: prompt, jsonOnly: true);
      if (text.isEmpty) return false;

      final plan =
          _parseMealPlan(jsonDecode(_stripFences(text)) as Map<String, dynamic>);
      if (plan == null) return false;
      await _repo.saveAiMealPlan(uid, plan);
      return true;
    } catch (e) {
      debugPrint('AI meal plan generation failed: $e');
      return false;
    }
  }

  AiMealPlan? _parseMealPlan(Map<String, dynamic> map) {
    final rawMeals = map['meals'];
    if (rawMeals is! List || rawMeals.isEmpty) return null;
    final meals = <AiMeal>[];
    for (final m in rawMeals) {
      if (m is Map) {
        final meal = AiMeal.fromJson(Map<String, dynamic>.from(m));
        if (meal.name.isNotEmpty) meals.add(meal);
      }
    }
    if (meals.isEmpty) return null;
    return AiMealPlan(
      meals: meals,
      totalCalories: (map['totalCalories'] as num?)?.toInt() ?? 0,
      totalProtein: (map['totalProtein'] as num?)?.toInt() ?? 0,
      note: map['note'] as String? ?? '',
    );
  }

  /// Applies an accepted 'nutrition' suggestion CONCRETELY: updates the AI
  /// meal schedule with the change (aiTracking/ai_meal_plan only). Falls back
  /// to full generation if no schedule exists yet.
  Future<bool> applyNutritionAdjust(
    String uid,
    AiSuggestion suggestion, {
    String languageCode = 'en',
  }) async {
    try {
      final s = await _repo.fetchSnapshot(uid);
      final directive =
          '${suggestion.title}. ${suggestion.reason}. ${suggestion.advice ?? ''}';

      if (s.aiMealPlan.isEmpty) {
        return await generateMealPlan(uid,
            languageCode: languageCode, directive: directive);
      }

      final current = s.aiMealPlan.meals
          .map((m) =>
              '- ${m.name} (${m.time}): ${m.items} — ${m.calories} kcal, ${m.protein}g protein')
          .join('\n');

      final prompt = '''
You are an elite nutritionist. Here is a gym player's current daily meal schedule (total ${s.aiMealPlan.totalCalories} kcal, ${s.aiMealPlan.totalProtein}g protein):

$current

The player ACCEPTED this change — you MUST apply it concretely:
"$directive"

RULES:
${basketRuleLine()}
- Keep unrelated meals unchanged; recalculate totals.
- Return the FULL UPDATED schedule as STRICT JSON, EXACTLY:
{
  "totalCalories": 2400,
  "totalProtein": 150,
  "note": "one short line on what changed",
  "meals": [
    {"name": "Breakfast", "time": "08:00", "items": "Oats with milk and banana — 80g oats, 1 cup milk", "calories": 420, "protein": 22}
  ]
}
${languageCode == 'ar' ? 'LANGUAGE: write "name", "items" and "note" values in natural Arabic. Keep JSON keys, times and numbers as-is.' : ''}''';

      final text = await GeminiProxy.generate(prompt: prompt, jsonOnly: true);
      if (text.isEmpty) return false;
      final plan =
          _parseMealPlan(jsonDecode(_stripFences(text)) as Map<String, dynamic>);
      if (plan == null) return false;
      await _repo.saveAiMealPlan(uid, plan);
      return true;
    } catch (e) {
      debugPrint('AI nutrition adjust failed: $e');
      return false;
    }
  }

  // ── Parsing ────────────────────────────────────────────────────────────────

  String _stripFences(String raw) {
    String jsonStr = raw.trim();
    if (jsonStr.contains('```json')) {
      jsonStr = jsonStr.split('```json')[1].split('```')[0].trim();
    } else if (jsonStr.contains('```')) {
      jsonStr = jsonStr.split('```')[1].split('```')[0].trim();
    }
    return jsonStr;
  }

  AiTrackingAnalysis? _parse(String raw, String languageCode) {
    try {
      final map = jsonDecode(_stripFences(raw)) as Map<String, dynamic>;

      List<AiInsight> insights(dynamic raw) {
        if (raw is! List) return [];
        final out = <AiInsight>[];
        for (var i = 0; i < raw.length; i++) {
          if (raw[i] is Map) {
            out.add(AiInsight.fromJson(
                Map<String, dynamic>.from(raw[i] as Map),
                index: i));
          }
        }
        return out;
      }

      final suggestions = <AiSuggestion>[];
      final rawSugs = map['suggestions'];
      if (rawSugs is List) {
        for (var i = 0; i < rawSugs.length; i++) {
          if (rawSugs[i] is Map) {
            suggestions.add(AiSuggestion.fromJson(
                Map<String, dynamic>.from(rawSugs[i] as Map),
                index: i));
          }
        }
      }

      return AiTrackingAnalysis(
        dateStr: AiTrackingRepository.dateKey(DateTime.now()),
        summary: map['summary'] as String? ?? '',
        score: ((map['score'] as num?)?.toInt() ?? 0).clamp(0, 100),
        insights: insights(map['insights']),
        alerts: insights(map['alerts']),
        suggestions: suggestions,
        generatedAt: DateTime.now(),
        lang: languageCode == 'ar' ? 'ar' : 'en',
      );
    } catch (e) {
      debugPrint('AI tracking parse error: $e');
      return null;
    }
  }

  // ── Suggestion responses ───────────────────────────────────────────────────

  /// Player accepted: APPLY the change for real, then mark accepted.
  /// - exercise_swap    → swaps the exercise in the AI plan
  /// - training_adjust  → AI rewrites the week with the change applied
  /// - nutrition        → AI rewrites the meal schedule with the change applied
  /// All writes land under aiTracking/* only. If applying fails, the
  /// suggestion STAYS pending and this returns false — no fake "accepted".
  /// [seedPlan] is the plan the player follows (coach or self).
  Future<bool> acceptSuggestion({
    required String uid,
    required AiTrackingAnalysis analysis,
    required AiSuggestion suggestion,
    Map<String, RoutineModel> seedPlan = const {},
    String languageCode = 'en',
  }) async {
    bool applied = false;
    switch (suggestion.type) {
      case 'exercise_swap':
        applied = await _repo.applyExerciseSwap(
            uid: uid, suggestion: suggestion, seedPlan: seedPlan);
        break;
      case 'nutrition':
        applied = await applyNutritionAdjust(uid, suggestion,
            languageCode: languageCode);
        break;
      default: // 'training_adjust' and anything else training-related
        applied = await applyTrainingAdjust(uid, suggestion,
            languageCode: languageCode, followedPlan: seedPlan);
    }

    if (!applied) return false;

    await _repo.updateSuggestionStatus(
      uid: uid,
      analysis: analysis,
      suggestionId: suggestion.id,
      status: 'accepted',
    );
    return true;
  }

  Future<void> rejectSuggestion({
    required String uid,
    required AiTrackingAnalysis analysis,
    required AiSuggestion suggestion,
  }) {
    return _repo.updateSuggestionStatus(
      uid: uid,
      analysis: analysis,
      suggestionId: suggestion.id,
      status: 'rejected',
    );
  }
}
