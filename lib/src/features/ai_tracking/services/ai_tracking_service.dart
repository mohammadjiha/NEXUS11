import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/gemini_proxy_service.dart';
import '../../../core/services/notification_service.dart';
import '../data/ai_tracking_repository.dart';
import '../models/ai_tracking_models.dart';

final aiTrackingServiceProvider = Provider<AiTrackingService>((ref) {
  return AiTrackingService(ref.read(aiTrackingRepositoryProvider));
});

/// Builds a compact snapshot of the player's data, sends it to Gemini through
/// the existing secure proxy, and stores the structured result under
/// `users/{uid}/aiTracking/*` — never anywhere else.
class AiTrackingService {
  final AiTrackingRepository _repo;

  AiTrackingService(this._repo);

  /// Runs today's analysis once per day. Call fire-and-forget on app open.
  /// Shows a local notification if the analysis produced alerts.
  Future<AiTrackingAnalysis?> runDailyIfNeeded(
    String uid, {
    String languageCode = 'en',
  }) async {
    final today = AiTrackingRepository.dateKey(DateTime.now());
    final existing = await _repo.getAnalysis(uid, today);
    if (existing != null) return existing;

    final analysis =
        await analyzeNow(uid, languageCode: languageCode, notify: true);
    return analysis;
  }

  /// Full analysis run. [notify] shows a local banner when alerts exist.
  Future<AiTrackingAnalysis?> analyzeNow(
    String uid, {
    String languageCode = 'en',
    bool notify = false,
  }) async {
    try {
      final snapshot = await _repo.fetchSnapshot(uid);
      if (!snapshot.hasAnyData) return null; // nothing to analyze yet

      final prompt = buildPrompt(snapshot, languageCode: languageCode);
      final text = await GeminiProxy.generate(prompt: prompt, jsonOnly: true);
      if (text.isEmpty) return null;

      final analysis = _parse(text);
      if (analysis == null) return null;

      await _repo.saveAnalysis(uid, analysis);

      if (notify && analysis.alerts.isNotEmpty) {
        final first = analysis.alerts.first;
        await NotificationService.showLocal(
          title: first.title,
          body: first.body,
          route: '/ai_tracking',
        );
      }
      return analysis;
    } catch (e) {
      debugPrint('AI tracking analysis failed: $e');
      return null;
    }
  }

  // ── Prompt ─────────────────────────────────────────────────────────────────

  @visibleForTesting
  String buildPrompt(AiDataSnapshot s, {String languageCode = 'en'}) {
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

    // Nutrition compliance (last 14 days, newest first)
    b.writeln('NUTRITION (meal-plan compliance, newest first):');
    bool anyNutrition = false;
    for (final d in s.nutritionDays) {
      if (d.totalCount == 0) continue;
      anyNutrition = true;
      b.writeln(
          '- ${d.date}: ${d.completedCount}/${d.totalCount} meals (${(d.complianceRate * 100).round()}%)');
    }
    if (!anyNutrition) b.writeln('- no meal tracking logged');

    // Current plan — needed so exercise_swap suggestions reference real names.
    if (s.coachPlan.isNotEmpty) {
      b.writeln('CURRENT WEEKLY PLAN:');
      s.coachPlan.days.forEach((day, routine) {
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
- Every insight/alert/suggestion must cite the actual pattern in the data (dates, drops, spikes) inside its body/reason text.
$langDirective''';
  }

  // ── Parsing ────────────────────────────────────────────────────────────────

  AiTrackingAnalysis? _parse(String raw) {
    try {
      String jsonStr = raw.trim();
      if (jsonStr.contains('```json')) {
        jsonStr = jsonStr.split('```json')[1].split('```')[0].trim();
      } else if (jsonStr.contains('```')) {
        jsonStr = jsonStr.split('```')[1].split('```')[0].trim();
      }
      final map = jsonDecode(jsonStr) as Map<String, dynamic>;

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
      );
    } catch (e) {
      debugPrint('AI tracking parse error: $e');
      return null;
    }
  }

  // ── Suggestion responses ───────────────────────────────────────────────────

  /// Player accepted: mark it + apply (exercise swaps modify ONLY the AI plan).
  Future<void> acceptSuggestion({
    required String uid,
    required AiTrackingAnalysis analysis,
    required AiSuggestion suggestion,
  }) async {
    if (suggestion.type == 'exercise_swap') {
      await _repo.applyExerciseSwap(uid: uid, suggestion: suggestion);
    }
    await _repo.updateSuggestionStatus(
      uid: uid,
      analysis: analysis,
      suggestionId: suggestion.id,
      status: 'accepted',
    );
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
