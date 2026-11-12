import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/utils/report_error.dart';
import '../../auth/data/auth_repository.dart';
import '../data/training_repository.dart';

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

  /// Which routine this session was, when the client knew it.
  ///
  /// Null on every session logged before this field existed, and the week
  /// pool falls back to matching on routineName for those. Name matching is
  /// what this replaces: a coach renaming a workout mid-week used to orphan
  /// the sessions already logged against the old name, so a player lost
  /// credit for training they had actually done. An id does not change when
  /// a label does.
  final String? routineId;

  /// «جاهز اليوم؟» before this session: {verdict, choice} only — the
  /// player's sense of the day, kept apart from what they actually lifted
  /// (exercisesLog). Null when it wasn't asked or was skipped.
  final Map<String, dynamic>? readiness;

  /// The plan version (SplitSetupData.planVersion) this session was trained
  /// on; null before versions existed, or on a coach's plan.
  final int? planVersion;

  /// When the session really started (before any restore), the seconds
  /// spent in it, and the seconds away (app in the background, or closed
  /// and reopened). Kept apart: a night with the app closed is never
  /// session time. Null on sessions logged before these existed.
  final String? startedAtIso;
  final int? activeSec;
  final int? pausedSec;

  /// The player's after-workout answer ([WorkoutHistoryNotifier.saveFeedback]):
  /// {rating 1-4 or null, painExercises, skipped}. Read-only here — written
  /// with its own update, so [toJson] never carries it (a re-save of the
  /// session must not wipe it).
  final Map<String, dynamic>? feedback;

  CompletedSession({
    required this.date,
    required this.dayName,
    required this.routineName,
    required this.durationMinutes,
    required this.completedSets,
    required this.totalSets,
    required this.category,
    this.routineId,
    this.timestampIso,
    this.exercisesLog,
    this.source = 'self',
    this.readiness,
    this.planVersion,
    this.startedAtIso,
    this.activeSec,
    this.pausedSec,
    this.feedback,
  });

  bool get isFromCoach => source == 'coach';

  /// How it felt: 1 easy · 2 right · 3 hard · 4 too hard; null when not
  /// answered.
  int? get feedbackRating {
    final r = feedback?['rating'];
    return r is num && r >= 1 && r <= 4 ? r.toInt() : null;
  }

  /// The exercises the player said hurt after this session.
  List<String> get painExercises {
    final p = feedback?['painExercises'];
    return p is List ? [for (final x in p) '$x'] : const [];
  }

  /// [timestampIso] parsed once, and only if somebody asks.
  ///
  /// WHY THIS IS A FIELD AND NOT A METHOD
  /// ────────────────────────────────────
  /// Five providers walk the player's ENTIRE history on every rebuild —
  /// streaks, weekly activity, monthly volume, muscle frequency, achievements
  /// — and each of them called DateTime.parse on every session's string as it
  /// went. A player with 400 sessions therefore re-parsed 2,000 date strings
  /// for a single frame, and again for the next one. `late final` computes it
  /// on first access and keeps it for the object's life.
  ///
  /// tryParse, not parse: a malformed or legacy timestamp now yields null and
  /// the caller skips that session, instead of throwing inside a provider and
  /// blanking the whole screen over one bad row.
  late final DateTime? timestamp = timestampIso == null
      ? null
      : DateTime.tryParse(timestampIso!);

  Map<String, dynamic> toJson() {
    return {
      'date': date,
      'dayName': dayName,
      'routineName': routineName,
      'durationMinutes': durationMinutes,
      'completedSets': completedSets,
      'totalSets': totalSets,
      'category': category,
      if (routineId != null) 'routineId': routineId,
      'timestampIso': timestampIso ?? DateTime.now().toIso8601String(),
      if (exercisesLog != null) 'exercisesLog': exercisesLog,
      'source': source,
      'readiness': ?readiness,
      'planVersion': ?planVersion,
      'startedAtIso': ?startedAtIso,
      'activeSec': ?activeSec,
      'pausedSec': ?pausedSec,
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
      routineId: json['routineId'] as String?,
      timestampIso: json['timestampIso'] as String?,
      exercisesLog: json['exercisesLog'] as List<dynamic>?,
      source: json['source'] as String? ?? 'self',
      readiness: json['readiness'] is Map
          ? Map<String, dynamic>.from(json['readiness'] as Map)
          : null,
      planVersion: (json['planVersion'] as num?)?.toInt(),
      startedAtIso: json['startedAtIso'] as String?,
      activeSec: (json['activeSec'] as num?)?.toInt(),
      pausedSec: (json['pausedSec'] as num?)?.toInt(),
      feedback: json['feedback'] is Map
          ? Map<String, dynamic>.from(json['feedback'] as Map)
          : null,
    );
  }
}

/// The player's after-workout answer in words, or null when not answered.
String? sessionFeelLabel(int? rating) => switch (rating) {
      1 => L.t('Felt easy', 'كان سهل'),
      2 => L.t('Felt right', 'كان مناسب'),
      3 => L.t('Felt hard', 'كان صعب'),
      4 => L.t('Too hard', 'صعب كتير'),
      _ => null,
    };

/// Locale-safe "did this session happen on that calendar day?" check.
///
/// `CompletedSession.date` is a DISPLAY string formatted with the PLAYER
/// device's locale ('Jul 11' / 'يول ١١'), so comparing it against a string
/// formatted on the COACH's device silently fails whenever the two devices
/// use different languages. Always prefer the locale-neutral [timestampIso];
/// the display-string comparison remains only as a legacy fallback.
extension CompletedSessionDay on CompletedSession {
  bool isOnLocalDate(DateTime day) {
    // The cached parse, not a fresh one: a coach's calendar calls this once
    // per session per painted day.
    final t = timestamp;
    if (t != null) {
      return t.year == day.year && t.month == day.month && t.day == day.day;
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
    final t = timestamp;
    if (t != null) {
      return DateFormat('EEE d', localeTag).format(t).toUpperCase();
    }
    return dayName; // legacy fallback
  }
}

/// How many of the player's most recent sessions are kept live in memory.
///
/// The stream used to be unbounded, so it grew for the life of the account:
/// every launch re-read, re-decoded and held every session the player had ever
/// logged. A session doc is ~2 KB (the bulk of it `exercisesLog`), so three
/// years of training is ~1.6 MB and ~780 objects pinned in a provider that
/// never releases them — and it kept climbing.
///
/// 200 covers roughly a year at four sessions a week. Every consumer of this
/// list works in windows far shorter than that: 30-day volume, 7-day muscle
/// frequency, current-week activity, the 30-day log screen, and streaks (the
/// longest badge is 30 days).
///
/// The ONE thing this window cannot answer is "how many workouts, ever" — see
/// [lifetimeWorkoutsProvider], which asks Firestore to count instead.
const int kWorkoutHistoryWindow = 200;

class WorkoutHistoryNotifier extends Notifier<List<CompletedSession>> {
  StreamSubscription<List<Map<String, dynamic>>>? _sub;

  @override
  List<CompletedSession> build() {
    ref.onDispose(() => _sub?.cancel());
    ref.listen(
      authStateProvider,
      (previous, next) {
        _sub?.cancel();
        final user = next.asData?.value;
        if (user != null) {
          _listen(user.uid);
        } else {
          state = [];
        }
      },
      fireImmediately: true,
      onError: (error, _) =>
          debugPrint('WorkoutHistory: auth stream failed: $error'),
    );
    return [];
  }

  /// LIVE stream (was a one-time get()): sessions logged elsewhere — another
  /// device, or written while this screen sat open — now appear immediately
  /// instead of only after a full re-login. Also parses each doc defensively:
  /// one malformed/legacy record used to throw inside .map() and blank the
  /// player's ENTIRE history; now the bad doc is skipped.
  void _listen(String uid) {
    _sub = ref
        .read(trainingRepositoryProvider)
        .watchWorkoutHistory(uid, limit: kWorkoutHistoryWindow)
        .listen((docs) {
      state = parseSessions(docs);
    }, onError: (Object e) {
      debugPrint('workoutHistory stream error: $e');
    });
  }

  /// Saves [session] and returns the new document's id, or null if the save
  /// failed — the id is what the post-session rating attaches itself to.
  /// [id], when given, is the document id: the session's own id, made when
  /// it started, so saving the same session again overwrites it instead of
  /// adding a second one.
  Future<String?> addSession(CompletedSession session, {String? id}) async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null) return null;

    state = [session, ...state]; // optimistic

    // Batched with a lastWorkoutLogAt bump on the user doc so
    // firestore.rules' workoutLogCooldownPassed() can actually rate-limit
    // repeated creates (see firestore.rules workoutHistory create rule).
    final String sessionId;
    try {
      sessionId = await ref
          .read(trainingRepositoryProvider)
          .addWorkoutSession(user.uid, session.toJson(), id: id);
    } catch (e) {
      // The write was rejected (e.g. Security Rules) — don't crash, and roll
      // back the optimistic entry so the UI matches what actually persisted
      // instead of pretending the session saved.
      debugPrint('Failed to save workout session: $e');
      state = state.where((s) => s != session).toList();
      return null;
    }

    // The lifetime count is a separate query and does not follow the stream,
    // so it has to be told. Without this the profile still reads the old
    // total until the next launch.
    ref.invalidate(lifetimeWorkoutsProvider);
    return sessionId;
  }

  /// The player's answer to "how was it?", attached to the saved session.
  ///
  /// [rating] 1 easy · 2 right · 3 hard · 4 too hard, or null when skipped.
  /// [painExercises] names the exercises the player felt pain in — never a
  /// diagnosis; it only tells the coach, and stops the automatic suggestions
  /// for those exercises. Written even when skipped, because writing it is
  /// what runs the plan-suggestion check on the server.
  Future<void> saveFeedback(
    String sessionId, {
    int? rating,
    List<String> painExercises = const [],
  }) async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null) return;
    try {
      await ref.read(trainingRepositoryProvider).updateWorkoutSession(
          user.uid, sessionId, {
            'feedback': {
              'rating': rating,
              'painExercises': painExercises,
              'skipped': rating == null && painExercises.isEmpty,
              'at': FieldValue.serverTimestamp(),
            },
          });
    } catch (e) {
      debugPrint('Failed to save session feedback: $e');
    }
  }
}

/// How many workouts the player has EVER logged.
///
/// WHY THIS IS A SEPARATE QUERY
/// ────────────────────────────
/// [workoutHistoryProvider] is now windowed to [kWorkoutHistoryWindow], so
/// `history.length` stops being the lifetime total the moment a player passes
/// it — the profile counter and the 30/50-workout badges would freeze without
/// anyone noticing they had.
///
/// WHY NOT A STORED COUNTER
/// ────────────────────────
/// The obvious fix is a `lifetimeWorkouts` field on the user doc, incremented
/// in the batch above. It was rejected: users/{uid} updates are gated by
/// `hasOnly(selfEditableFields())` in firestore.rules, so shipping it means
/// making the field player-writable. Unlike `lastWorkoutLogAt` — which can
/// only ever make spamming HARDER — a writable counter is a number the player
/// can set to anything, and every achievement badge reads it. It would also
/// need a backfill write for existing accounts that no rule could constrain.
///
/// count() derives the number from the documents themselves, so it cannot be
/// forged, needs no new field, no rules change and no backfill. Firestore
/// bills an aggregation at one read per 1,000 documents — so this replaces
/// hundreds of document reads with one.
final lifetimeWorkoutsProvider = FutureProvider<int?>((ref) async {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return null;

  try {
    return await ref.read(trainingRepositoryProvider).countWorkouts(user.uid);
  } catch (e) {
    // null, not 0: the callers fall back to the windowed length, which is
    // correct for everyone below the window and merely conservative above it.
    // A 0 here would tell a three-year player they have never trained.
    debugPrint('lifetimeWorkouts count failed: $e');
    return null;
  }
});

/// Parses logged sessions defensively: one malformed or legacy document is
/// skipped (and logged) instead of throwing and blanking the whole history.
List<CompletedSession> parseSessions(List<Map<String, dynamic>> docs) {
  final sessions = <CompletedSession>[];
  for (final d in docs) {
    try {
      sessions.add(CompletedSession.fromJson(d));
    } catch (e) {
      logIgnoredError(e, 'workoutHistory.parse');
    }
  }
  return sessions;
}

final workoutHistoryProvider =
    NotifierProvider<WorkoutHistoryNotifier, List<CompletedSession>>(
      WorkoutHistoryNotifier.new,
    );

final recoveryScoreProvider = Provider.family<int, String>((ref, category) {
  final history = ref.watch(workoutHistoryProvider);
  final categoryHistory = history.where((h) => h.category == category).toList();
  if (categoryHistory.isEmpty) return 100;

  // .timestamp is already parsed and cached, and it is null for both a
  // missing AND a malformed string — which is exactly the two cases the
  // try/catch here was covering separately.
  final lastTime = categoryHistory.first.timestamp;
  if (lastTime == null) return 84;

  final diffHours = DateTime.now().difference(lastTime).inHours;
  return (diffHours * 2.08).round().clamp(0, 100);
});
