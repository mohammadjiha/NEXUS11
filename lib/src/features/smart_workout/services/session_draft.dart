import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// A session in progress, kept on the device after every logged set so a
/// closed app, a dead battery or a back tap doesn't lose the sets already
/// done. Finishing the session clears it.
///
/// One draft per player and routine, each under its own key: opening another
/// routine never overwrites or deletes this one. What happens to drafts:
///  • the same routine, saved within [maxAge] → put back on opening;
///  • the same routine, older than [maxAge] → the player is asked (continue
///    it, or start a new one, which removes it);
///  • another routine's draft → the player is asked (continue it, keep it
///    for later, or throw it away); keeping it is the default;
///  • any draft older than [keepFor] → removed on the next opening, and the
///    player is told which one. Never removed silently.
///
/// Only what the player did is kept, by exercise name: the weight and reps
/// as typed, the reps left, done/skipped, the set check (pain, form) and
/// the real rest — plus the pain follow-up, the warm-up answer, today's
/// readiness and the session's timing. Nothing here is sent anywhere: the
/// finished session is what reaches the server, once, under [sessionId].
class SessionDraft {
  const SessionDraft({
    required this.uid,
    required this.routineId,
    required this.sessionId,
    required this.startedAt,
    required this.savedAt,
    required this.sets,
    this.routineName = '',
    this.source = 'self',
    this.planVersion,
    this.activeSec = 0,
    this.pauses = const [],
    this.painCheck = const {},
    this.warmUp = const {},
    this.readiness,
  });

  /// The player it belongs to ('_' when no one is signed in).
  final String uid;

  /// The routine this draft belongs to, and its name to show.
  final String routineId;
  final String routineName;

  /// 'self' or 'coach': how the routine was opened.
  final String source;

  /// The own plan's version the session was started on, if any.
  final int? planVersion;

  /// The id the finished session is saved under. Made once, when the session
  /// starts, and kept through every restore: finishing a restored session
  /// twice writes the same document twice, never two sessions.
  final String sessionId;

  /// When the session first started, before any restore.
  final DateTime startedAt;

  /// When it was last saved.
  final DateTime savedAt;

  /// Seconds the session was open and in use: the session clock. Time with
  /// the app in the background or closed is not in it.
  final int activeSec;

  /// The times the session was away (app in the background, or closed and
  /// reopened later): {from, to} as ISO strings, the last [kPausesKept].
  final List<Map<String, String>> pauses;

  /// Per exercise name, its sets in order. Each set:
  /// {kg, reps, rir?, done, skipped, pain?, formBreak?, restSec?}.
  final Map<String, List<Map<String, dynamic>>> sets;

  /// The pain follow-up per exercise name: 'none' | 'mild' | 'worse'.
  final Map<String, String> painCheck;

  /// The warm-up card per exercise name: 'done' | 'skipped'.
  final Map<String, String> warmUp;

  /// Today's readiness summary: {verdict, choice, …}.
  final Map<String, dynamic>? readiness;

  /// Older than this, a draft is not put back without asking.
  static const maxAge = Duration(hours: 12);

  /// Older than this, a draft is removed (and the player told).
  static const keepFor = Duration(days: 7);

  /// Pauses kept per draft.
  static const kPausesKept = 30;

  /// A gap shorter than this between the last save and reopening is not a
  /// pause worth recording.
  static const _minPause = Duration(minutes: 1);

  static const _prefix = 'session_draft_v2|';
  static const _legacyKey = 'active_session_draft_v1';

  /// The device key of [uid]'s draft of [routineId].
  static String keyFor(String uid, String routineId) =>
      '$_prefix$uid|$routineId';

  String get key => keyFor(uid, routineId);

  /// A new session id: the start time and a random tail, unique per device.
  static String newSessionId(DateTime startedAt, [Random? random]) {
    final r = (random ?? Random.secure()).nextInt(1 << 32).toRadixString(36);
    return 's${startedAt.millisecondsSinceEpoch}_$r';
  }

  /// How many sets are marked done.
  int get doneSets =>
      sets.values.expand((s) => s).where((s) => s['done'] == true).length;

  /// Seconds spent away, summed over [pauses].
  int get pausedSec => awaySec(pauses);

  /// Seconds spent away in [pauses].
  static int awaySec(List<Map<String, String>> pauses) {
    var total = 0;
    for (final p in pauses) {
      final from = DateTime.tryParse(p['from'] ?? '');
      final to = DateTime.tryParse(p['to'] ?? '');
      if (from != null && to != null && to.isAfter(from)) {
        total += to.difference(from).inSeconds;
      }
    }
    return total;
  }

  /// Saved more than [maxAge] before [now].
  bool staleAt(DateTime now) => now.difference(savedAt) > maxAge;

  /// Saved more than [keepFor] before [now]: removed on the next opening.
  bool expiredAt(DateTime now) => now.difference(savedAt) > keepFor;

  /// Put back without asking into a session of [routineId] at [now]: the
  /// same routine, recent, and at least one set done.
  bool restorableFor(String routineId, DateTime now) =>
      routineId == this.routineId &&
      !staleAt(now) &&
      !now.isBefore(savedAt.subtract(const Duration(minutes: 5))) &&
      doneSets > 0;

  /// This draft as reopened at [now]: the time since the last save becomes a
  /// pause (the app was closed), never session time.
  SessionDraft resumedAt(DateTime now) {
    if (now.difference(savedAt) < _minPause) return this;
    return copyWith(savedAt: now, pauses: withPause(pauses, savedAt, now));
  }

  /// [pauses] with [from]–[to] added, the last [kPausesKept] kept.
  static List<Map<String, String>> withPause(
    List<Map<String, String>> pauses,
    DateTime from,
    DateTime to,
  ) {
    final all = [
      ...pauses,
      {'from': from.toIso8601String(), 'to': to.toIso8601String()},
    ];
    return all.length > kPausesKept
        ? all.sublist(all.length - kPausesKept)
        : all;
  }

  SessionDraft copyWith({
    DateTime? savedAt,
    List<Map<String, String>>? pauses,
  }) => SessionDraft(
    uid: uid,
    routineId: routineId,
    routineName: routineName,
    source: source,
    planVersion: planVersion,
    sessionId: sessionId,
    startedAt: startedAt,
    savedAt: savedAt ?? this.savedAt,
    activeSec: activeSec,
    pauses: pauses ?? this.pauses,
    sets: sets,
    painCheck: painCheck,
    warmUp: warmUp,
    readiness: readiness,
  );

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'routineId': routineId,
    'routineName': routineName,
    'source': source,
    'planVersion': ?planVersion,
    'sessionId': sessionId,
    'startedAt': startedAt.toIso8601String(),
    'savedAt': savedAt.toIso8601String(),
    'activeSec': activeSec,
    'pauses': pauses,
    'sets': sets,
    'painCheck': painCheck,
    'warmUp': warmUp,
    'readiness': ?readiness,
  };

  /// Null for anything that isn't a draft. A draft written by the first
  /// version (one draft for the device, no owner, no id) is read as [uid]'s,
  /// with an id and a start made from its save time.
  static SessionDraft? fromJson(Object? json, {String? uid}) {
    if (json is! Map) return null;
    final routineId = json['routineId'];
    final savedAt = DateTime.tryParse('${json['savedAt']}');
    final raw = json['sets'];
    if (routineId is! String || savedAt == null || raw is! Map) return null;
    final owner = json['uid'] is String ? json['uid'] as String : uid;
    if (owner == null) return null;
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
    final p = json['pauses'];
    final startedAt = DateTime.tryParse('${json['startedAt']}') ?? savedAt;
    return SessionDraft(
      uid: owner,
      routineId: routineId,
      routineName: json['routineName'] is String
          ? json['routineName'] as String
          : '',
      source: json['source'] == 'coach' ? 'coach' : 'self',
      planVersion: (json['planVersion'] as num?)?.toInt(),
      sessionId: json['sessionId'] is String
          ? json['sessionId'] as String
          : newSessionId(startedAt),
      startedAt: startedAt,
      savedAt: savedAt,
      activeSec: (json['activeSec'] as num?)?.toInt() ?? 0,
      pauses: [
        if (p is List)
          for (final x in p)
            if (x is Map && x['from'] is String && x['to'] is String)
              {'from': x['from'] as String, 'to': x['to'] as String},
      ],
      sets: sets,
      painCheck: names(json['painCheck']),
      warmUp: names(json['warmUp']),
      readiness: r is Map ? Map<String, dynamic>.from(r) : null,
    );
  }

  /// [uid]'s drafts on this device at [now]. Drafts past [keepFor] are
  /// removed and returned in `removed`, for the player to be told. A draft
  /// from the first version is moved under [uid] first.
  static Future<({List<SessionDraft> kept, List<SessionDraft> removed})> shelf(
    String uid,
    DateTime now,
  ) async {
    final kept = <SessionDraft>[];
    final removed = <SessionDraft>[];
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(_legacyKey);
      if (legacy != null) {
        final d = _decode(legacy, uid: uid);
        if (d != null && prefs.getString(d.key) == null) {
          await prefs.setString(d.key, jsonEncode(d.toJson()));
        }
        await prefs.remove(_legacyKey);
      }
      for (final key in prefs.getKeys()) {
        if (!key.startsWith('$_prefix$uid|')) continue;
        final text = prefs.getString(key);
        final d = text == null ? null : _decode(text);
        if (d == null || d.key != key) continue;
        if (d.expiredAt(now)) {
          removed.add(d);
          await prefs.remove(key);
        } else {
          kept.add(d);
        }
      }
    } catch (_) {
      // Preferences out of reach: no drafts to offer, nothing removed.
    }
    kept.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return (kept: kept, removed: removed);
  }

  static SessionDraft? _decode(String text, {String? uid}) {
    try {
      return fromJson(jsonDecode(text), uid: uid);
    } catch (_) {
      return null;
    }
  }

  /// [uid]'s draft of [routineId], or null. Never throws.
  static Future<SessionDraft?> load(String uid, String routineId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(keyFor(uid, routineId));
      return text == null ? null : _decode(text);
    } catch (_) {
      return null;
    }
  }

  /// Saves this draft under its own key; other drafts are untouched.
  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(toJson()));
    } catch (_) {
      // A draft that can't be kept only means a crash loses the sets, as
      // before; the session itself goes on.
    }
  }

  /// Removes [uid]'s draft of [routineId] only. Best-effort.
  static Future<void> clear(String uid, String routineId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(keyFor(uid, routineId));
    } catch (_) {}
  }
}
