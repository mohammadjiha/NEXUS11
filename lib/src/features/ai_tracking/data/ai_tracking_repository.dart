import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  final List<DailyMealTracking> nutritionDays; // newest first
  final Map<String, dynamic>? healthMetrics; // HR samples, sleep
  final BodyMetrics body;
  final CoachPlan coachPlan;

  const AiDataSnapshot({
    required this.workouts,
    required this.personalRecords,
    required this.nutritionDays,
    required this.healthMetrics,
    required this.body,
    required this.coachPlan,
  });

  bool get hasAnyData =>
      workouts.isNotEmpty ||
      nutritionDays.any((d) => d.totalCount > 0) ||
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
    ]);

    final healthDoc = results[3] as DocumentSnapshot<Map<String, dynamic>>;
    final bodyDoc = results[4] as DocumentSnapshot<Map<String, dynamic>>;
    final planDoc = results[5] as DocumentSnapshot<Map<String, dynamic>>;

    return AiDataSnapshot(
      workouts: results[0] as List<CompletedSession>,
      personalRecords: results[1] as Map<String, double>,
      nutritionDays: results[2] as List<DailyMealTracking>,
      healthMetrics: healthDoc.data(),
      body: bodyDoc.data() != null
          ? BodyMetrics.fromJson(bodyDoc.data()!)
          : BodyMetrics(),
      coachPlan: CoachPlan.fromDoc(planDoc.data()),
    );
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
      } catch (_) {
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
      } catch (_) {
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
        } catch (_) {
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
    } catch (_) {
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

  Future<void> saveAiPlan(String uid, AiPlan plan) {
    return _col(uid).doc('ai_plan').set(plan.toFirestore());
  }

  /// Applies an ACCEPTED exercise swap to the AI plan only.
  /// Seeds the AI plan from the coach plan the first time.
  Future<bool> applyExerciseSwap({
    required String uid,
    required AiSuggestion suggestion,
  }) async {
    if (suggestion.type != 'exercise_swap' ||
        suggestion.newExercise == null ||
        suggestion.oldExerciseName == null) {
      return false;
    }

    var plan = await getAiPlan(uid);
    if (plan.isEmpty) {
      // Seed from the player's current coach plan (READ only — we copy it).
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

  // ── AI workout sessions (logged from the in-page player ONLY) ─────────────

  Future<void> addAiSession(String uid, Map<String, dynamic> session) {
    final id = 'session_${DateTime.now().millisecondsSinceEpoch}';
    return _col(uid).doc(id).set({
      ...session,
      'type': 'session',
      'createdAt': FieldValue.serverTimestamp(),
    });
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

final recentAiSessionsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(const []);
  return ref
      .read(aiTrackingRepositoryProvider)
      .recentAiSessionsStream(user.uid);
});
