import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../user/data/user_repository.dart' show firestoreProvider;
import '../models/plan_suggestion.dart';

final smartWorkoutRepositoryProvider = Provider<SmartWorkoutRepository>(
  (ref) => SmartWorkoutRepository(ref.watch(firestoreProvider)),
);

/// A player's saved workouts and the plan suggestions the server writes for
/// them (onWorkoutFeedback).
class SmartWorkoutRepository {
  SmartWorkoutRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _suggestions(String playerId) =>
      _db.collection('users').doc(playerId).collection('planSuggestions');

  /// Saves a workout the player built in quick log as one of their
  /// templates.
  Future<void> saveQuickLogTemplate(String uid, Map<String, dynamic> data) =>
      _db.collection('users').doc(uid).collection('templates').add({
        ...data,
        'createdAt': FieldValue.serverTimestamp(),
      });

  /// [playerId]'s suggestions still waiting for a decision.
  Stream<List<PlanSuggestion>> watchPendingSuggestions(String playerId) =>
      _suggestions(playerId)
          .where('status', isEqualTo: 'pending')
          .snapshots()
          .map((s) => s.docs.map(PlanSuggestion.fromDoc).toList());

  /// [playerId]'s approved "lighter week for this muscle" suggestions.
  Stream<List<PlanSuggestion>> watchApprovedMuscleLightening(
          String playerId) =>
      _suggestions(playerId)
          .where('kind', isEqualTo: 'muscle_lighten')
          .where('status', isEqualTo: 'approved')
          .snapshots()
          .map((s) => s.docs.map(PlanSuggestion.fromDoc).toList());

  /// Records the decision on suggestion [suggestionId]: [status] is
  /// approved, adjusted or rejected; [applied] is what was changed, if
  /// anything.
  Future<void> decideSuggestion({
    required String playerId,
    required String suggestionId,
    required String status,
    String? decidedBy,
    Map<String, dynamic>? applied,
  }) =>
      _suggestions(playerId).doc(suggestionId).update({
        'status': status,
        'decidedAt': FieldValue.serverTimestamp(),
        'decidedBy': decidedBy,
        'applied': ?applied,
      });
}
