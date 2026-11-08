import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../smart_workout/models/routine_model.dart';

/// ─── AI Tracking models ───────────────────────────────────────────────────────
///
/// Everything in this file lives ONLY under `users/{uid}/aiTracking/*`.
/// The AI Tracking feature reads the rest of the app (workouts, nutrition,
/// heart rate, body metrics) but writes exclusively to its own subcollection —
/// the coach plan, meal tracking, and every other page stay untouched.

// ─── Insight / alert ─────────────────────────────────────────────────────────

/// One smart link the AI found between nutrition ↔ performance ↔ heart ↔ body.
/// Also used for alerts (severity 'warning' / 'critical').
class AiInsight {
  final String id;
  final String title;
  final String body;

  /// 'nutrition' | 'performance' | 'heart' | 'body' | 'recovery' | 'link'
  final String category;

  /// 'info' | 'warning' | 'critical'
  final String severity;

  const AiInsight({
    required this.id,
    required this.title,
    required this.body,
    this.category = 'link',
    this.severity = 'info',
  });

  factory AiInsight.fromJson(Map<String, dynamic> json, {int index = 0}) =>
      AiInsight(
        id: json['id'] as String? ?? 'insight_$index',
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        category: json['category'] as String? ?? 'link',
        severity: json['severity'] as String? ?? 'info',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'category': category,
        'severity': severity,
      };
}

// ─── Suggestion ──────────────────────────────────────────────────────────────

/// A change the AI proposes. NOTHING is applied until the player explicitly
/// accepts it — and even then the change only touches the AI plan stored
/// under `aiTracking/ai_plan`, never the coach plan.
class AiSuggestion {
  final String id;

  /// 'exercise_swap' | 'nutrition' | 'training_adjust'
  final String type;
  final String title;

  /// Why the AI is proposing this (shown to the player).
  final String reason;

  /// For 'exercise_swap': which weekday of the plan ('MON'..'SUN').
  final String? day;

  /// For 'exercise_swap': the exact exercise name being replaced.
  final String? oldExerciseName;

  /// For 'exercise_swap': the replacement exercise.
  final RoutineExercise? newExercise;

  /// For 'nutrition' / 'training_adjust': the concrete advice text.
  final String? advice;

  /// 'pending' | 'accepted' | 'rejected'
  final String status;
  final DateTime? respondedAt;

  const AiSuggestion({
    required this.id,
    required this.type,
    required this.title,
    required this.reason,
    this.day,
    this.oldExerciseName,
    this.newExercise,
    this.advice,
    this.status = 'pending',
    this.respondedAt,
  });

  bool get isPending => status == 'pending';
  bool get isAccepted => status == 'accepted';

  AiSuggestion copyWith({String? status, DateTime? respondedAt}) =>
      AiSuggestion(
        id: id,
        type: type,
        title: title,
        reason: reason,
        day: day,
        oldExerciseName: oldExerciseName,
        newExercise: newExercise,
        advice: advice,
        status: status ?? this.status,
        respondedAt: respondedAt ?? this.respondedAt,
      );

  factory AiSuggestion.fromJson(Map<String, dynamic> json, {int index = 0}) {
    RoutineExercise? newEx;
    final rawEx = json['newExercise'];
    if (rawEx is Map) {
      try {
        newEx = RoutineExercise.fromJson(Map<String, dynamic>.from(rawEx));
      } catch (caught) {
        logIgnoredError(caught, 'ai_tracking.ai_tracking_models');
        newEx = null; // malformed AI output — drop the exercise, keep the text
      }
    }
    return AiSuggestion(
      id: json['id'] as String? ?? 'suggestion_$index',
      type: json['type'] as String? ?? 'training_adjust',
      title: json['title'] as String? ?? '',
      reason: json['reason'] as String? ?? '',
      day: json['day'] as String?,
      oldExerciseName: json['oldExerciseName'] as String?,
      newExercise: newEx,
      advice: json['advice'] as String?,
      status: json['status'] as String? ?? 'pending',
      respondedAt: (json['respondedAt'] as Timestamp?)?.toDate(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'title': title,
        'reason': reason,
        if (day != null) 'day': day,
        if (oldExerciseName != null) 'oldExerciseName': oldExerciseName,
        if (newExercise != null) 'newExercise': newExercise!.toJson(),
        if (advice != null) 'advice': advice,
        'status': status,
        if (respondedAt != null)
          'respondedAt': Timestamp.fromDate(respondedAt!),
      };
}

// ─── Daily analysis ──────────────────────────────────────────────────────────

/// One full AI analysis run, stored as `aiTracking/analysis_<yyyy-MM-dd>`.
class AiTrackingAnalysis {
  final String dateStr; // '2026-07-11'
  final String summary;

  /// 0–100 overall readiness/consistency score for the overview header.
  final int score;
  final List<AiInsight> insights;
  final List<AiInsight> alerts;
  final List<AiSuggestion> suggestions;
  final DateTime? generatedAt;

  /// The app language the analysis was written in ('ar' / 'en'). Older
  /// documents don't store it; [language] then reads it off the summary.
  final String? lang;

  const AiTrackingAnalysis({
    required this.dateStr,
    required this.summary,
    required this.score,
    required this.insights,
    required this.alerts,
    required this.suggestions,
    this.generatedAt,
    this.lang,
  });

  static final _arabicScript = RegExp(r'[\u0600-\u06FF]');

  /// 'ar' or 'en' — what this analysis is written in.
  String get language =>
      lang ?? (_arabicScript.hasMatch(summary) ? 'ar' : 'en');

  /// True once the player accepted or rejected any suggestion. Such an
  /// analysis is not regenerated for a language switch, or the answer
  /// would be lost.
  bool get hasResponses => suggestions.any((s) => !s.isPending);

  factory AiTrackingAnalysis.fromDoc(String docId, Map<String, dynamic> data) {
    List<T> parseList<T>(
        dynamic raw, T Function(Map<String, dynamic>, int) fromJson) {
      if (raw is! List) return [];
      final out = <T>[];
      for (var i = 0; i < raw.length; i++) {
        final e = raw[i];
        if (e is Map) {
          try {
            out.add(fromJson(Map<String, dynamic>.from(e), i));
          } catch (caught) {
            logIgnoredError(caught, 'ai_tracking.ai_tracking_models');
            // skip malformed entry instead of killing the whole analysis
          }
        }
      }
      return out;
    }

    return AiTrackingAnalysis(
      dateStr: data['dateStr'] as String? ??
          docId.replaceFirst('analysis_', ''),
      summary: data['summary'] as String? ?? '',
      score: (data['score'] as num?)?.toInt() ?? 0,
      insights: parseList(
          data['insights'], (m, i) => AiInsight.fromJson(m, index: i)),
      alerts:
          parseList(data['alerts'], (m, i) => AiInsight.fromJson(m, index: i)),
      suggestions: parseList(
          data['suggestions'], (m, i) => AiSuggestion.fromJson(m, index: i)),
      generatedAt: (data['generatedAt'] as Timestamp?)?.toDate(),
      lang: data['lang'] as String?,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'type': 'analysis',
        'dateStr': dateStr,
        'summary': summary,
        'score': score,
        'insights': insights.map((e) => e.toJson()).toList(),
        'alerts': alerts.map((e) => e.toJson()).toList(),
        'suggestions': suggestions.map((e) => e.toJson()).toList(),
        'generatedAt': FieldValue.serverTimestamp(),
        'lang': ?lang,
      };

  AiTrackingAnalysis copyWithSuggestions(List<AiSuggestion> next) =>
      AiTrackingAnalysis(
        dateStr: dateStr,
        summary: summary,
        score: score,
        insights: insights,
        alerts: alerts,
        suggestions: next,
        generatedAt: generatedAt,
        lang: lang,
      );
}

// ─── AI meal plan ────────────────────────────────────────────────────────────

/// One meal in the AI-generated daily meal schedule.
class AiMeal {
  final String name;
  final String time; // '08:00'
  final String items; // 'شوفان مع حليب وموز — 80غ'
  final int calories;
  final int protein;

  const AiMeal({
    required this.name,
    required this.time,
    required this.items,
    this.calories = 0,
    this.protein = 0,
  });

  factory AiMeal.fromJson(Map<String, dynamic> json) => AiMeal(
        name: json['name'] as String? ?? '',
        time: json['time'] as String? ?? '',
        items: json['items'] as String? ?? '',
        calories: (json['calories'] as num?)?.toInt() ?? 0,
        protein: (json['protein'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'time': time,
        'items': items,
        'calories': calories,
        'protein': protein,
      };
}

/// The AI-generated daily meal schedule, stored as `aiTracking/ai_meal_plan`.
/// Completely separate from the coach's nutrition plan — the player ticks
/// these meals INSIDE the AI Tracking page and nowhere else.
class AiMealPlan {
  final List<AiMeal> meals;
  final int totalCalories;
  final int totalProtein;
  final String note;
  final DateTime? updatedAt;

  const AiMealPlan({
    this.meals = const [],
    this.totalCalories = 0,
    this.totalProtein = 0,
    this.note = '',
    this.updatedAt,
  });

  bool get isEmpty => meals.isEmpty;

  static AiMealPlan fromDoc(Map<String, dynamic>? data) {
    if (data == null) return const AiMealPlan();
    final rawMeals = data['meals'];
    final meals = <AiMeal>[];
    if (rawMeals is List) {
      for (final m in rawMeals) {
        if (m is Map) {
          try {
            meals.add(AiMeal.fromJson(Map<String, dynamic>.from(m)));
          } catch (caught) {
            logIgnoredError(caught, 'ai_tracking.ai_tracking_models');
            // skip malformed meal
          }
        }
      }
    }
    return AiMealPlan(
      meals: meals,
      totalCalories: (data['totalCalories'] as num?)?.toInt() ?? 0,
      totalProtein: (data['totalProtein'] as num?)?.toInt() ?? 0,
      note: data['note'] as String? ?? '',
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'type': 'mealplan',
        'meals': meals.map((m) => m.toJson()).toList(),
        'totalCalories': totalCalories,
        'totalProtein': totalProtein,
        'note': note,
        'updatedAt': FieldValue.serverTimestamp(),
      };
}

// ─── AI plan ─────────────────────────────────────────────────────────────────

/// The AI-modified weekly plan, stored as `aiTracking/ai_plan`. It starts as a
/// copy of whatever plan the player currently follows and only diverges when
/// the player ACCEPTS a suggestion. The original coach plan is never written.
class AiPlan {
  final Map<String, RoutineModel> days; // 'MON'.. -> routine
  final DateTime? updatedAt;

  /// What the player told this page when NEXUS's model needed something the
  /// app didn't have (level, days, goal, body). Kept here, not in their
  /// setup: nothing on this page changes the rest of the app. Written by
  /// [AiTrackingRepository.saveAiPlanInputs] and kept across plan saves.
  final Map<String, dynamic> inputs;

  /// 'model' when NEXUS's model built the week from the player's training
  /// profile; absent for weeks from the analysis prompt or a swap.
  final String source;

  const AiPlan({
    this.days = const {},
    this.updatedAt,
    this.inputs = const {},
    this.source = '',
  });

  bool get isEmpty => days.isEmpty;

  RoutineModel? routineFor(String dayName) => days[dayName];

  static AiPlan fromDoc(Map<String, dynamic>? data) {
    if (data == null) return const AiPlan();
    final out = <String, RoutineModel>{};
    final rawDays = data['days'];
    if (rawDays is Map<String, dynamic>) {
      rawDays.forEach((day, value) {
        if (value is Map<String, dynamic>) {
          try {
            out[day] = RoutineModel.fromJson(value);
          } catch (caught) {
            logIgnoredError(caught, 'ai_tracking.ai_tracking_models');
            // skip malformed day
          }
        }
      });
    }
    final inputs = data['inputs'];
    return AiPlan(
      days: out,
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
      inputs: inputs is Map ? Map<String, dynamic>.from(inputs) : const {},
      source: data['source'] as String? ?? '',
    );
  }

  /// The plan fields only — never [inputs], which a save must leave alone.
  Map<String, dynamic> toFirestore() => {
        'type': 'plan',
        'days': days.map((k, v) => MapEntry(k, v.toJson())),
        'updatedAt': FieldValue.serverTimestamp(),
        'source': source,
      };
}
