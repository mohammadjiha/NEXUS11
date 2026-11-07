import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/coach_nutrition_plan.dart';

// Firestore path: users/{playerUid}/coachNutritionPlan/current
final _db = FirebaseFirestore.instance;

DocumentReference _planDoc(String playerUid) =>
    _db.collection('users').doc(playerUid).collection('coachNutritionPlan').doc('current');

class CoachNutritionRepository {
  Future<void> setPlan(String playerUid, CoachNutritionPlan plan) =>
      _planDoc(playerUid).set(plan.toMap());

  Stream<CoachNutritionPlan?> planStream(String playerUid) =>
      _planDoc(playerUid).snapshots().map((snap) {
        if (!snap.exists || snap.data() == null) return null;
        return CoachNutritionPlan.fromMap(snap.data()! as Map<String, dynamic>);
      });

  Future<CoachNutritionPlan?> getPlan(String playerUid) async {
    final snap = await _planDoc(playerUid).get();
    if (!snap.exists || snap.data() == null) return null;
    return CoachNutritionPlan.fromMap(snap.data()! as Map<String, dynamic>);
  }

  /// Tells coach [coachUid] that [playerUid] asks for a new nutrition plan.
  Future<void> requestNewPlan({
    required String coachUid,
    required String playerUid,
    String? playerName,
  }) =>
      _db.collection('users').doc(coachUid).collection('notifications').add({
        'type': 'nutrition_plan_request',
        'title': '🍽️ New Nutrition Plan Request',
        'body': '${playerName ?? 'A player'} is requesting a new nutrition plan.',
        'senderId': playerUid,
        'senderName': playerName ?? '',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });

  /// The daily calories of [playerUid]'s coach plan, live: 0 with no plan.
  Stream<int> watchPlanCalories(String playerUid) => _planDoc(playerUid)
      .snapshots()
      .map((d) =>
          ((d.data() as Map<String, dynamic>?)?['totalCalories'] as num?)
              ?.toInt() ??
          0);
}

final coachNutritionRepositoryProvider = Provider<CoachNutritionRepository>(
  (_) => CoachNutritionRepository(),
);

/// StreamProvider that watches a specific player's nutrition plan.
/// Usage: ref.watch(coachNutritionPlanProvider('uid'))
final coachNutritionPlanProvider =
    StreamProvider.family<CoachNutritionPlan?, String>((ref, playerUid) {
  return ref.watch(coachNutritionRepositoryProvider).planStream(playerUid);
});
