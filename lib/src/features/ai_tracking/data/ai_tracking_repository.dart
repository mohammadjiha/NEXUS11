import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../auth/data/auth_repository.dart';
import '../../nutrition/domain/models/daily_meal_tracking.dart';
import '../../profile/providers/body_metrics_provider.dart';
import '../../smart_workout/models/routine_model.dart';
import '../../smart_workout/providers/coach_plan_provider.dart';
import '../../smart_workout/providers/workout_history_provider.dart';
import '../models/ai_tracking_models.dart';

/// ─── Read-only snapshot of everything the AI analyzes ────────────────────────
class AiDataSnapshot {
  final List<CompletedSession> workouts; // newest first
  final Map<String, double> personalRecords; // exercise -> best kg
  final List<DailyMealTracking> nutritionDays; // newest first (coach plan ticks)
  final Map<String, dynamic>? healthMetrics; // HR samples, sleep
  final BodyMetrics body;
  final CoachPlan coachPlan;
  final AiPlan aiPlan; // the AI plan copy (if any)
  final AiMealPlan aiMealPlan; // the in-page AI meal schedule (if any)

  /// Recent AI meal-plan compliance (+ player's day review), newest first:
  /// [{'date': '2026-07-11', 'completed': 3, 'total': 5, 'rating': 4,
  ///   'review': '...'}, ...]
  final List<Map<String, dynamic>> aiMealTicks;

  /// Recent sessions played from the AI plan inside the page, incl. the
  /// player's post-workout rating/review.
  final List<Map<String, dynamic>> aiSessions;

  const AiDataSnapshot({
    required this.workouts,
    required this.personalRecords,
    required this.nutritionDays,
    required this.healthMetrics,
    required this.body,
    required this.coachPlan,
    this.aiPlan = const AiPlan(),
    this.aiMealPlan = const AiMealPlan(),
    this.aiMealTicks = const [],
    this.aiSessions = const [],
  });

  bool get hasAnyData =>
      workouts.isNotEmpty ||
      nutritionDays.any((d) => d.totalCount > 0) ||
      aiMealTicks.isNotEmpty ||
      aiSessions.isNotEmpty ||
      healthMetrics != null ||
      body.weight > 0;
}

/// Aggregates the player's existing data (READ ONLY) and owns everything under
/// `users/{uid}/aiTracking/*` — the ONLY path this feature ever writes to.
class AiTrackingRepository {
  final _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _col(String uid) =>
      _db.collection('users').doc(uid).collection('aiTracking');

  static String dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  // ══ READ-ONLY aggregation from the rest of the app ══════════════════════════

  Future<AiDataSnapshot> fetchSnapshot(String uid, {int days = 30}) async {
    final results = await Future.wait<dynamic>([
      _fetchWorkouts(uid, days),
      _fetchPersonalRecords(uid),
      _fetchNutrition(uid, 14),
      _db
          .collection('users')
          .doc(uid)
          .collection('healthMetrics')
          .doc('current')
          .get(),
      _db
          .collection('users')
          .doc(uid)
          .collection('metrics')
          .doc('body_composition')
          .get(),
      _db
          .collection('users')
          .doc(uid)
          .collection('appData')
          .doc('coach_plan')
          .get(),
      _col(uid).doc('ai_plan').get(),
      _col(uid).doc('ai_meal_plan').get(),
      _fetchAiMealTicks(uid, 14),
      _fetchAiSessions(uid),
    ]);

    final healthDoc = results[3] as DocumentSnapshot<Map<String, dynamic>>;
    final bodyDoc = results[4] as DocumentSnapshot<Map<String, dynamic>>;
    final planDoc = results[5] as DocumentSnapshot<Map<String, dynamic>>;
    final aiPlanDoc = results[6] as DocumentSnapshot<Map<String, dynamic>>;
    final aiMealDoc = results[7] as DocumentSnapshot<Map<String, dynamic>>;

    return AiDataSnapshot(
      workouts: results[0] as List<CompletedSession>,
      personalRecords: results[1] as Map<String, double>,
      nutritionDays: results[2] as List<DailyMealTracking>,
      healthMetrics: healthDoc.data(),
      body: bodyDoc.data() != null
          ? BodyMetrics.fromJson(bodyDoc.data()!)
          : const BodyMetrics(),
      coachPlan: CoachPlan.fromDoc(planDoc.data()),
      aiPlan: AiPlan.fromDoc(aiPlanDoc.data()),
      aiMealPlan: AiMealPlan.fromDoc(aiMealDoc.data()),
      aiMealTicks: results[8] as List<Map<String, dynamic>>,
      aiSessions: results[9] as List<Map<String, dynamic>>,
    );
  }

  Future<List<Map<String, dynamic>>> _fetchAiSessions(String uid) async {
    try {
      final snap = await _col(uid)
          .where('type', isEqualTo: 'session')
          .orderBy('createdAt', descending: true)
          .limit(10)
          .get();
      return snap.docs.map((d) => d.data()).toList();
    } catch (caught) {
      logIgnoredError(caught, 'ai_tracking.ai_tracking_repository');
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> _fetchAiMealTicks(
      String uid, int days) async {
    final now = DateTime.now();
    final futures = List.generate(days, (i) {
      final dateStr = dateKey(now.subtract(Duration(days: i)));
      return _col(uid).doc('mealtrack_$dateStr').get().then((snap) {
        final data = snap.data();
        if (data == null) return <String, dynamic>{};
        return <String, dynamic>{
          'date': dateStr,
          'completed': (data['completed'] as List?)?.length ?? 0,
          'total': (data['total'] as num?)?.toInt() ?? 0,
          if (data['rating'] is num) 'rating': (data['rating'] as num).toInt(),
          if (data['review'] is String && (data['review'] as String).isNotEmpty)
            'review': data['review'],
        };
      });
    });
    final all = await Future.wait(futures);
    return all.where((m) => m.isNotEmpty && (m['total'] as int) > 0).toList();
  }

  Future<List<CompletedSession>> _fetchWorkouts(String uid, int days) async {
    final cutoff =
        DateTime.now().subtract(Duration(days: days)).toIso8601String();
    final snap = await _db
        .collection('users')
        .doc(uid)
        .collection('workoutHistory')
        .orderBy('timestampIso', descending: true)
        .limit(40)
        .get();
    final sessions = <CompletedSession>[];
    for (final doc in snap.docs) {
      try {
        final s = CompletedSession.fromJson(doc.data());
        if (s.timestampIso == null || s.timestampIso!.compareTo(cutoff) >= 0) {
          sessions.add(s);
        }
      } catch (caught) {
        logIgnoredError(caught, 'ai_tracking.ai_tracking_repository');
        // skip corrupt/legacy doc
      }
    }
    return sessions;
  }

  Future<Map<String, double>> _fetchPersonalRecords(String uid) async {
    final doc = await _db
        .collection('users')
        .doc(uid)
        .collection('exerciseHistory')
        .doc('personal_records')
        .get();
    final records = doc.data()?['records'] as Map<String, dynamic>?;
    if (records == null) return {};
    final out = <String, double>{};
    records.forEach((name, value) {
      final w = (value is Map ? value['weight'] : null);
      if (w is num) out[name] = w.toDouble();
    });
    return out;
  }

  Future<List<DailyMealTracking>> _fetchNutrition(String uid, int days) async {
    final now = DateTime.now();
    final futures = List.generate(days, (i) {
      final dateStr = dateKey(now.subtract(Duration(days: i)));
      return _db
          .collection('users')
          .doc(uid)
          .collection('daily_nutrition')
          .doc(dateStr)
          .get()
          .then((snap) {
        final data = snap.data();
        if (data == null || !data.containsKey('coachMealTracking')) {
          return DailyMealTracking.empty(dateStr);
        }
        return DailyMealTracking.fromMap(dateStr, data);
      });
    });
    return Future.wait(futures);
  }

  // ══ aiTracking subcollection (the feature's OWN storage) ════════════════════

  /// Latest analysis (today's or the most recent one).
  Stream<AiTrackingAnalysis?> latestAnalysisStream(String uid) {
    return _col(uid)
        .where('type', isEqualTo: 'analysis')
        .orderBy('dateStr', descending: true)
        .limit(1)
        .snapshots()
        .map((snap) {
      if (snap.docs.isEmpty) return null;
      final doc = snap.docs.first;
      try {
        return AiTrackingAnalysis.fromDoc(doc.id, doc.data());
      } catch (caught) {
        logIgnoredError(caught, 'ai_tracking.ai_tracking_repository');
        return null;
      }
    });
  }

  /// Recent analyses — feeds the alerts log section.
  Stream<List<AiTrackingAnalysis>> recentAnalysesStream(String uid,
      {int limit = 7}) {
    return _col(uid)
        .where('type', isEqualTo: 'analysis')
        .orderBy('dateStr', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) {
      final out = <AiTrackingAnalysis>[];
      for (final doc in snap.docs) {
        try {
          out.add(AiTrackingAnalysis.fromDoc(doc.id, doc.data()));
        } catch (caught) {
          logIgnoredError(caught, 'ai_tracking.ai_tracking_repository');
          // skip malformed
        }
      }
      return out;
    });
  }

  Future<AiTrackingAnalysis?> getAnalysis(String uid, String dateStr) async {
    final doc = await _col(uid).doc('analysis_$dateStr').get();
    final data = doc.data();
    if (data == null) return null;
    try {
      return AiTrackingAnalysis.fromDoc(doc.id, data);
    } catch (caught) {
      logIgnoredError(caught, 'ai_tracking.ai_tracking_repository');
      return null;
    }
  }

  Future<void> saveAnalysis(String uid, AiTrackingAnalysis analysis) {
    return _col(uid)
        .doc('analysis_${analysis.dateStr}')
        .set(analysis.toFirestore());
  }

  /// Flip one suggestion to accepted/rejected inside its analysis doc.
  Future<void> updateSuggestionStatus({
    required String uid,
    required AiTrackingAnalysis analysis,
    required String suggestionId,
    required String status,
  }) async {
    final next = analysis.suggestions
        .map((s) => s.id == suggestionId
            ? s.copyWith(status: status, respondedAt: DateTime.now())
            : s)
        .toList();
    await _col(uid).doc('analysis_${analysis.dateStr}').set(
      {'suggestions': next.map((s) => s.toJson()).toList()},
      SetOptions(merge: true),
    );
  }

  // ── AI plan ────────────────────────────────────────────────────────────────

  Stream<AiPlan> aiPlanStream(String uid) {
    return _col(uid)
        .doc('ai_plan')
        .snapshots()
        .map((d) => AiPlan.fromDoc(d.data()));
  }

  Future<AiPlan> getAiPlan(String uid) async {
    final doc = await _col(uid).doc('ai_plan').get();
    return AiPlan.fromDoc(doc.data());
  }

  /// Replaces the week (every plan field) and keeps the player's saved
  /// [AiPlan.inputs].
  Future<void> saveAiPlan(String uid, AiPlan plan) {
    return _col(uid).doc('ai_plan').set(
          plan.toFirestore(),
          SetOptions(mergeFields: const ['type', 'days', 'updatedAt', 'source']),
        );
  }

  /// Stores what the player answered for NEXUS's model (merged into what was
  /// there).
  Future<void> saveAiPlanInputs(String uid, Map<String, dynamic> inputs) {
    return _col(uid).doc('ai_plan').set(
      {'inputs': inputs},
      SetOptions(merge: true),
    );
  }

  /// Applies an ACCEPTED exercise swap to the AI plan only.
  /// Seeds the AI plan from [seedPlan] (the plan the player actually follows —
  /// coach OR self) the first time; falls back to the coach plan doc.
  Future<bool> applyExerciseSwap({
    required String uid,
    required AiSuggestion suggestion,
    Map<String, RoutineModel> seedPlan = const {},
  }) async {
    if (suggestion.type != 'exercise_swap' ||
        suggestion.newExercise == null ||
        suggestion.oldExerciseName == null) {
      return false;
    }

    var plan = await getAiPlan(uid);
    if (plan.isEmpty && seedPlan.isNotEmpty) {
      // Copy of whatever plan the player follows (coach or self) — READ only.
      plan = AiPlan(days: Map<String, RoutineModel>.from(seedPlan));
    }
    if (plan.isEmpty) {
      // Fallback: seed from the coach plan doc directly.
      final planDoc = await _db
          .collection('users')
          .doc(uid)
          .collection('appData')
          .doc('coach_plan')
          .get();
      final coachPlan = CoachPlan.fromDoc(planDoc.data());
      if (coachPlan.isNotEmpty) {
        plan = AiPlan(days: Map<String, RoutineModel>.from(coachPlan.days));
      }
    }

    final days = Map<String, RoutineModel>.from(plan.days);
    bool applied = false;

    void swapIn(String dayKey) {
      final routine = days[dayKey];
      if (routine == null) return;
      final exercises = routine.exercises
          .map((e) => e.name == suggestion.oldExerciseName
              ? suggestion.newExercise!
              : e)
          .toList();
      if (exercises.any((e) => identical(e, suggestion.newExercise))) {
        days[dayKey] = routine.copyWith(exercises: exercises);
        applied = true;
      }
    }

    if (suggestion.day != null && days.containsKey(suggestion.day)) {
      swapIn(suggestion.day!);
    } else {
      for (final key in days.keys.toList()) {
        swapIn(key);
      }
    }

    if (!applied && suggestion.day != null) {
      // No plan day to modify — create a minimal AI routine for that day so
      // the player can still train the accepted change inside this page.
      days[suggestion.day!] = RoutineModel(
        id: 'ai_${suggestion.day}',
        category: suggestion.newExercise!.muscleGroup ?? 'AI',
        routineName: 'AI ${suggestion.day}',
        description: suggestion.reason,
        exercises: [suggestion.newExercise!],
      );
      applied = true;
    }

    if (applied) {
      await saveAiPlan(uid, AiPlan(days: days));
    }
    return applied;
  }

  // ── AI meal plan + in-page meal ticking ────────────────────────────────────

  Stream<AiMealPlan> aiMealPlanStream(String uid) {
    return _col(uid)
        .doc('ai_meal_plan')
        .snapshots()
        .map((d) => AiMealPlan.fromDoc(d.data()));
  }

  Future<void> saveAiMealPlan(String uid, AiMealPlan plan) {
    return _col(uid).doc('ai_meal_plan').set(plan.toFirestore());
  }

  /// Today's AI-meal ticks: list of completed meal indices.
  Stream<List<int>> todayMealTicksStream(String uid) {
    final dateStr = dateKey(DateTime.now());
    return _col(uid).doc('mealtrack_$dateStr').snapshots().map((d) {
      final raw = d.data()?['completed'];
      if (raw is! List) return const <int>[];
      return raw.whereType<num>().map((e) => e.toInt()).toList();
    });
  }

  Future<void> toggleAiMeal({
    required String uid,
    required int mealIndex,
    required int totalMeals,
  }) async {
    final dateStr = dateKey(DateTime.now());
    final ref = _col(uid).doc('mealtrack_$dateStr');
    final snap = await ref.get();
    final raw = snap.data()?['completed'];
    final current = raw is List
        ? raw.whereType<num>().map((e) => e.toInt()).toSet()
        : <int>{};
    if (!current.remove(mealIndex)) current.add(mealIndex);
    await ref.set({
      'type': 'mealtrack',
      'dateStr': dateStr,
      'completed': current.toList()..sort(),
      'total': totalMeals,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Saves the player's end-of-day meals review onto today's mealtrack doc.
  Future<void> setMealDayReview({
    required String uid,
    int? rating,
    String? review,
  }) {
    final dateStr = dateKey(DateTime.now());
    return _col(uid).doc('mealtrack_$dateStr').set({
      'type': 'mealtrack',
      'dateStr': dateStr,
      if (rating != null && rating > 0) 'rating': rating,
      if (review != null && review.isNotEmpty) 'review': review,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // ── AI workout sessions (logged from the in-page player ONLY) ─────────────

  /// Saves a session played from the AI plan; returns its doc id.
  Future<String> addAiSession(String uid, Map<String, dynamic> session) async {
    final id = 'session_${DateTime.now().millisecondsSinceEpoch}';
    await _col(uid).doc(id).set({
      ...session,
      'type': 'session',
      'createdAt': FieldValue.serverTimestamp(),
    });
    return id;
  }

  /// Adds the player's after-workout answers to a saved AI session.
  Future<void> updateAiSession(
      String uid, String id, Map<String, dynamic> fields) {
    return _col(uid).doc(id).update(fields);
  }

  Stream<List<Map<String, dynamic>>> recentAiSessionsStream(String uid,
      {int limit = 10}) {
    return _col(uid)
        .where('type', isEqualTo: 'session')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) => d.data()).toList());
  }
}

final aiTrackingRepositoryProvider =
    Provider<AiTrackingRepository>((_) => AiTrackingRepository());

// ─── Riverpod streams ────────────────────────────────────────────────────────

final latestAiAnalysisProvider =
    StreamProvider.autoDispose<AiTrackingAnalysis?>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(null);
  return ref.read(aiTrackingRepositoryProvider).latestAnalysisStream(user.uid);
});

final recentAiAnalysesProvider =
    StreamProvider.autoDispose<List<AiTrackingAnalysis>>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(const []);
  return ref.read(aiTrackingRepositoryProvider).recentAnalysesStream(user.uid);
});

final aiPlanProvider = StreamProvider.autoDispose<AiPlan>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(const AiPlan());
  return ref.read(aiTrackingRepositoryProvider).aiPlanStream(user.uid);
});

final aiMealPlanProvider = StreamProvider.autoDispose<AiMealPlan>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(const AiMealPlan());
  return ref.read(aiTrackingRepositoryProvider).aiMealPlanStream(user.uid);
});

final todayAiMealTicksProvider = StreamProvider.autoDispose<List<int>>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(const []);
  return ref.read(aiTrackingRepositoryProvider).todayMealTicksStream(user.uid);
});

final recentAiSessionsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(const []);
  return ref
      .read(aiTrackingRepositoryProvider)
      .recentAiSessionsStream(user.uid);
});
