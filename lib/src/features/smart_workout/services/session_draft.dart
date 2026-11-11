import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The session in progress, kept on the device after every logged set so a
/// closed app, a dead battery or a back tap doesn't lose the sets already
/// done. One draft at a time; finishing the session clears it.
///
/// Only what the player did is kept, by exercise name: the weight and reps
/// as typed, the reps left, done/skipped, the set check (pain, form) and
/// the real rest — plus the pain follow-up, the warm-up answer and today's
/// readiness. Nothing here is sent anywhere: the saved session is what
/// reaches the server, once, under the id Firestore gives it.
class SessionDraft {
  const SessionDraft({
    required this.routineId,
    required this.savedAt,
    required this.sets,
    this.painCheck = const {},
    this.warmUp = const {},
    this.readiness,
  });

  /// The routine this draft belongs to.
  final String routineId;

  /// When it was last saved.
  final DateTime savedAt;

  /// Per exercise name, its sets in order. Each set:
  /// {kg, reps, rir?, done, skipped, pain?, formBreak?, restSec?}.
  final Map<String, List<Map<String, dynamic>>> sets;

  /// The pain follow-up per exercise name: 'none' | 'mild' | 'worse'.
  final Map<String, String> painCheck;

  /// The warm-up card per exercise name: 'done' | 'skipped'.
  final Map<String, String> warmUp;

  /// Today's readiness summary: {verdict, choice}.
  final Map<String, dynamic>? readiness;

  /// A draft older than this is a session that was abandoned, not paused.
  static const maxAge = Duration(hours: 12);

  static const _key = 'active_session_draft_v1';

  /// How many sets are marked done.
  int get doneSets =>
      sets.values.expand((s) => s).where((s) => s['done'] == true).length;

  /// Worth restoring into a session of [routineId] at [now]: the same
  /// routine, recent, and at least one set done.
  bool restorableFor(String routineId, DateTime now) =>
      routineId == this.routineId &&
      now.difference(savedAt) <= maxAge &&
      !now.isBefore(savedAt.subtract(const Duration(minutes: 5))) &&
      doneSets > 0;

  Map<String, dynamic> toJson() => {
    'routineId': routineId,
    'savedAt': savedAt.toIso8601String(),
    'sets': sets,
    'painCheck': painCheck,
    'warmUp': warmUp,
    'readiness': ?readiness,
  };

  /// Null for anything that isn't a draft this version wrote.
  static SessionDraft? fromJson(Object? json) {
    if (json is! Map) return null;
    final routineId = json['routineId'];
    final savedAt = DateTime.tryParse('${json['savedAt']}');
    final raw = json['sets'];
    if (routineId is! String || savedAt == null || raw is! Map) return null;
    final sets = <String, List<Map<String, dynamic>>>{};
    for (final e in raw.entries) {
      final list = e.value;
      if (e.key is! String || list is! List) continue;
      sets[e.key as String] = [
        for (final s in list)
          if (s is Map) Map<String, dynamic>.from(s),
      ];
    }
    Map<String, String> names(Object? m) => {
      if (m is Map)
        for (final e in m.entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
    };
    final r = json['readiness'];
    return SessionDraft(
      routineId: routineId,
      savedAt: savedAt,
      sets: sets,
      painCheck: names(json['painCheck']),
      warmUp: names(json['warmUp']),
      readiness: r is Map ? Map<String, dynamic>.from(r) : null,
    );
  }

  /// The saved draft, or null. Never throws: a broken draft is dropped.
  static Future<SessionDraft?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(_key);
      if (text == null) return null;
      return fromJson(jsonDecode(text));
    } catch (_) {
      return null;
    }
  }

  /// Replaces the saved draft with this one. Best-effort.
  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(toJson()));
    } catch (_) {
      // A draft that can't be kept only means a crash loses the sets, as
      // before; the session itself goes on.
    }
  }

  /// Removes the saved draft. Best-effort.
  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}
