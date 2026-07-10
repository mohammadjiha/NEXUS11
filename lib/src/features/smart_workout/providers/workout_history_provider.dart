import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';

class CompletedSession {
  final String date;
  final String dayName;
  final String routineName;
  final int durationMinutes;
  final int completedSets;
  final int totalSets;
  final String category;
  final String? timestampIso;
  final List<dynamic>? exercisesLog;

  /// Where this workout came from: 'coach' (coach-assigned plan) or 'self'.
  final String source;

  CompletedSession({
    required this.date,
    required this.dayName,
    required this.routineName,
    required this.durationMinutes,
    required this.completedSets,
    required this.totalSets,
    required this.category,
    this.timestampIso,
    this.exercisesLog,
    this.source = 'self',
  });

  bool get isFromCoach => source == 'coach';

  Map<String, dynamic> toJson() {
    return {
      'date': date,
      'dayName': dayName,
      'routineName': routineName,
      'durationMinutes': durationMinutes,
      'completedSets': completedSets,
      'totalSets': totalSets,
      'category': category,
      'timestampIso': timestampIso ?? DateTime.now().toIso8601String(),
      if (exercisesLog != null) 'exercisesLog': exercisesLog,
      'source': source,
    };
  }

  factory CompletedSession.fromJson(Map<String, dynamic> json) {
    return CompletedSession(
      date: json['date'] as String,
      dayName: json['dayName'] as String,
      routineName: json['routineName'] as String,
      durationMinutes: json['durationMinutes'] as int,
      completedSets: json['completedSets'] as int,
      totalSets: json['totalSets'] as int,
      category: json['category'] as String,
      timestampIso: json['timestampIso'] as String?,
      exercisesLog: json['exercisesLog'] as List<dynamic>?,
      source: json['source'] as String? ?? 'self',
    );
  }
}

class WorkoutHistoryNotifier extends Notifier<List<CompletedSession>> {
  @override
  List<CompletedSession> build() {
    ref.listen(authStateProvider, (previous, next) {
      if (next.asData?.value != null) {
        _loadData();
      } else {
        state = [];
      }
    }, fireImmediately: true);
    return [];
  }

  Future<void> _loadData() async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null) {
      state = [];
      return;
    }

    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('workoutHistory')
        .orderBy('timestampIso', descending: true)
        .get();

    state = snapshot.docs
        .map((doc) => CompletedSession.fromJson(doc.data()))
        .toList();
  }

  Future<void> addSession(CompletedSession session) async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null) return;

    state = [session, ...state]; // optimistic

    // Batched with a lastWorkoutLogAt bump on the user doc so
    // firestore.rules' workoutLogCooldownPassed() can actually rate-limit
    // repeated creates (see firestore.rules workoutHistory create rule).
    final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
    final sessionRef = userRef.collection('workoutHistory').doc();
    final batch = FirebaseFirestore.instance.batch();
    batch.set(sessionRef, {
      ...session.toJson(),
      'userId': user.uid,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(userRef, {
      'lastWorkoutLogAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    try {
      await batch.commit();
    } catch (e) {
      // The write was rejected (e.g. Security Rules) — don't crash, and roll
      // back the optimistic entry so the UI matches what actually persisted
      // instead of pretending the session saved.
      debugPrint('Failed to save workout session: $e');
      state = state.where((s) => s != session).toList();
    }
  }
}

final workoutHistoryProvider =
    NotifierProvider<WorkoutHistoryNotifier, List<CompletedSession>>(
      WorkoutHistoryNotifier.new,
    );

final recoveryScoreProvider = Provider.family<int, String>((ref, category) {
  final history = ref.watch(workoutHistoryProvider);
  final categoryHistory = history.where((h) => h.category == category).toList();
  if (categoryHistory.isEmpty) return 100;

  final lastSession = categoryHistory.first;
  if (lastSession.timestampIso == null) return 84;

  try {
    final lastTime = DateTime.parse(lastSession.timestampIso!);
    final diffHours = DateTime.now().difference(lastTime).inHours;
    final recovery = (diffHours * 2.08).round();
    return recovery.clamp(0, 100);
  } catch (e) {
    return 84;
  }
});
