import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/coach_nutrition_plan.dart';
import '../domain/models/daily_meal_tracking.dart';

class DailyMealTrackingRepository {
  final FirebaseFirestore _db;
  DailyMealTrackingRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  DocumentReference _doc(String playerUid, String date) => _db
      .collection('users')
      .doc(playerUid)
      .collection('daily_nutrition')
      .doc(date);

  String _todayStr() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  // ── Player: stream today's tracking ────────────────────────────────────────
  Stream<DailyMealTracking?> todayStream(String playerUid) {
    final date = _todayStr();
    return _doc(playerUid, date).snapshots().map((snap) {
      if (!snap.exists) return null;
      final data = snap.data() as Map<String, dynamic>?;
      if (data == null || !data.containsKey('coachMealTracking')) return null;
      return DailyMealTracking.fromMap(date, data);
    });
  }

  // ── Player: toggle a meal completed/not ────────────────────────────────────
  Future<void> toggleMeal({
    required String playerUid,
    required int mealIdx,
    required List<String> mealNames, // from the coach plan
  }) async {
    final date = _todayStr();
    final dayRef = _doc(playerUid, date);
    final planRef = _db.collection('users').doc(playerUid)
        .collection('coachNutritionPlan').doc('current');
    await _db.runTransaction((tx) async {
      final day = await tx.get(dayRef);
      final planSnap = await tx.get(planRef);
      if (!planSnap.exists) throw StateError('Nutrition plan is unavailable');
      final planData = planSnap.data()!;
      final plan = CoachNutritionPlan.fromMap(planData);
      if (mealIdx < 0 || mealIdx >= plan.meals.length ||
          mealNames.length != plan.meals.length ||
          List.generate(plan.meals.length, (i) => plan.meals[i].name)
              .asMap().entries.any((e) => mealNames[e.key] != e.value)) {
        throw StateError('Nutrition plan changed; reopen the plan');
      }
      final data = (day.data() as Map<String, dynamic>?) ?? {};
      final raw = data['coachMealTracking'];
      final samePlan = data['coachPlanUpdatedAt'] == planData['updatedAt'] ||
          (!data.containsKey('coachPlanUpdatedAt') && raw is List &&
           raw.length == plan.meals.length &&
           raw.asMap().entries.every((e) => e.value is Map &&
               (e.value as Map)['mealName'] == plan.meals[e.key].name));
      final meals = List.generate(plan.meals.length, (i) {
        final old = samePlan && raw is List && i < raw.length && raw[i] is Map
            ? Map<String, dynamic>.from(raw[i] as Map) : <String, dynamic>{};
        return <String, dynamic>{
          'mealName': plan.meals[i].name,
          'completed': old['completed'] == true,
          'completedAt': old['completedAt'],
        };
      });
      final completed = meals[mealIdx]['completed'] != true;
      meals[mealIdx]['completed'] = completed;
      meals[mealIdx]['completedAt'] = completed ? Timestamp.now() : null;
      final progress = <String, dynamic>{
        'coachMealTracking': meals,
        'coachPlanUpdatedAt': planData['updatedAt'],
        'trackingUpdatedAt': FieldValue.serverTimestamp(),
        ...coachMealProgress(plan, meals),
      };
      if (day.exists) {
        tx.update(dayRef, progress);
      } else {
        tx.set(dayRef, progress);
      }
      tx.update(_db.collection('users').doc(playerUid), {
        'lastActivityLogAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // ── Coach: last 7 days for a player ────────────────────────────────────────
  Future<List<DailyMealTracking>> getLast7Days(String playerUid) async {
    final now = DateTime.now();
    final futures = <Future<DailyMealTracking>>[];

    for (int i = 0; i < 7; i++) {
      final d = now.subtract(Duration(days: i));
      final dateStr =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

      futures.add(_doc(playerUid, dateStr).get().then((snap) {
        if (!snap.exists) return DailyMealTracking.empty(dateStr);
        final data = snap.data() as Map<String, dynamic>?;
        if (data == null || !data.containsKey('coachMealTracking')) {
          return DailyMealTracking.empty(dateStr);
        }
        return DailyMealTracking.fromMap(dateStr, data);
      }));
    }

    return Future.wait(futures);
  }

  // ── Coach: LIVE last-7-days stream ─────────────────────────────────────────
  // A single realtime query so the coach sees the player's meal-plan progress
  // update the instant the player ticks a meal — the old one-time FutureProvider
  // cached an early (often empty) result and never refreshed, so the coach
  // "couldn't see" anything the player logged after opening the screen.
  Stream<List<DailyMealTracking>> last7DaysStream(String playerUid) {
    final now = DateTime.now();
    final dates = List.generate(7, (i) {
      final d = now.subtract(Duration(days: i));
      return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    });
    return _db
        .collection('users')
        .doc(playerUid)
        .collection('daily_nutrition')
        .where(FieldPath.documentId, whereIn: dates)
        .snapshots()
        .map((snap) {
      final byDate = {for (final doc in snap.docs) doc.id: doc.data()};
      return dates.map((dateStr) {
        final data = byDate[dateStr];
        if (data == null || !data.containsKey('coachMealTracking')) {
          return DailyMealTracking.empty(dateStr);
        }
        return DailyMealTracking.fromMap(dateStr, data);
      }).toList();
    });
  }

  /// Merges [fields] into [playerUid]'s nutrition day [date] (yyyy-MM-dd).
  Future<void> mergeDay(
          String playerUid, String date, Map<String, dynamic> fields) =>
      _doc(playerUid, date).set(fields, SetOptions(merge: true));
}

final dailyMealTrackingRepositoryProvider =
    Provider<DailyMealTrackingRepository>((_) => DailyMealTrackingRepository());

// ── Riverpod providers ────────────────────────────────────────────────────────

final todayMealTrackingProvider =
    StreamProvider.family<DailyMealTracking?, String>((ref, playerUid) {
  return ref
      .read(dailyMealTrackingRepositoryProvider)
      .todayStream(playerUid);
});

// LIVE (was a one-time FutureProvider that cached a stale/empty result, which
// is why the coach couldn't see the player's meal-plan progress). autoDispose
// so it re-subscribes fresh each time the coach opens the nutrition screen.
final last7DaysTrackingProvider =
    StreamProvider.autoDispose.family<List<DailyMealTracking>, String>(
        (ref, playerUid) {
  return ref
      .read(dailyMealTrackingRepositoryProvider)
      .last7DaysStream(playerUid);
});
