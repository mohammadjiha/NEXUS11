import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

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

/// Locale-safe "did this session happen on that calendar day?" check.
///
/// `CompletedSession.date` is a DISPLAY string formatted with the PLAYER
/// device's locale ('Jul 11' / 'يول ١١'), so comparing it against a string
/// formatted on the COACH's device silently fails whenever the two devices
/// use different languages. Always prefer the locale-neutral [timestampIso];
/// the display-string comparison remains only as a legacy fallback.
extension CompletedSessionDay on CompletedSession {
  bool isOnLocalDate(DateTime day) {
    final iso = timestampIso;
    if (iso != null) {
      final t = DateTime.tryParse(iso);
      if (t != null) {
        return t.year == day.year && t.month == day.month && t.day == day.day;
      }
    }
    // Legacy doc without a parseable timestamp — fall back to the old
    // display-string comparison (works when both devices share a locale).
    return date == DateFormat('MMM d').format(day);
  }

  /// Day label ("SAT 11") rendered in the VIEWER's locale, computed from the
  /// locale-neutral timestamp. The stored [dayName] string was formatted on
  /// the device that LOGGED the session, so an Arabic player's sessions
  /// showed Arabic day names to an English coach (and vice versa) — and even
  /// the player's own old entries kept the previous app language.
  String localDayLabel(String localeTag) {
    final iso = timestampIso;
    if (iso != null) {
      final t = DateTime.tryParse(iso);
      if (t != null) {
        return DateFormat('EEE d', localeTag).format(t).toUpperCase();
      }
    }
    return dayName; // legacy fallback
  }
}

class WorkoutHistoryNotifier extends Notifier<List<CompletedSession>> {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;

  @override
  List<CompletedSession> build() {
    ref.onDispose(() => _sub?.cancel());
    ref.listen(authStateProvider, (previous, next) {
      _sub?.cancel();
      final user = next.asData?.value;
      if (user != null) {
        _listen(user.uid);
      } else {
        state = [];
      }
    }, fireImmediately: true);
    return [];
  }

  /// LIVE stream (was a one-time get()): sessions logged elsewhere — another
  /// device, or written while this screen sat open — now appear immediately
  /// instead of only after a full re-login. Also parses each doc defensively:
  /// one malformed/legacy record used to throw inside .map() and blank the
  /// player's ENTIRE history; now the bad doc is skipped.
  void _listen(String uid) {
    _sub = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('workoutHistory')
        .orderBy('timestampIso', descending: true)
        .snapshots()
        .listen((snapshot) {
      final sessions = <CompletedSession>[];
      for (final doc in snapshot.docs) {
        try {
          sessions.add(CompletedSession.fromJson(doc.data()));
        } catch (_) {
          // skip corrupt/legacy doc
        }
      }
      state = sessions;
    }, onError: (e) {
      debugPrint('workoutHistory stream error: $e');
    });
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
