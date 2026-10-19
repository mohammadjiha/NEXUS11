import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../../core/localization/app_localizations.dart';

/// «رفيق الالتزام» — two players of a gym, a shared weekly goal, and cheers.
/// buddies/{pairId} is written only by the buddy functions; each member reads
/// it. See functions/index.js «رفيق الالتزام» for every field.
///
/// Pure Dart besides the Firestore types; see test/unit/utils/buddy_test.dart.

/// The ready-made cheers, by the key the server knows them by.
const kBuddyCheers = <String, (String, String)>{
  'push': ('Keep going 💪', 'شد حيلك 💪'),
  'one_left': ('One more to go 🔥', 'باقي تمرين واحد 🔥'),
  'proud': ('Proud of you 👏', 'فخور فيك 👏'),
  'together': ("Let's keep at it together 🤝", 'يلا نكمّل سوا 🤝'),
  'rest': ('Rest well, come back stronger 😴', 'ارتاح منيح وارجع أقوى 😴'),
};

String buddyCheerText(String key) {
  final c = kBuddyCheers[key];
  return c == null ? '' : L.t(c.$1, c.$2);
}

/// Shared goals on offer: sessions a week.
const kBuddyTargets = [2, 3, 4, 5];

/// yyyy-mm-dd of [d].
String buddyDayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The Saturday that starts [d]'s week, as the server keys it.
String buddyWeekKey(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return buddyDayKey(day.subtract(Duration(days: (day.weekday + 1) % 7)));
}

class BuddyPair {
  const BuddyPair({
    required this.id,
    required this.members,
    required this.names,
    required this.status,
    required this.invitedBy,
    required this.target,
    required this.week,
    required this.progress,
    required this.lastDone,
    required this.hideProgress,
    required this.muted,
    this.blockedBy = '',
    this.endedBy = '',
    this.lastCheerFrom = '',
    this.lastCheerKey = '',
    this.lastCheerAt,
    this.cheersToday = const {},
    this.updatedAt,
  });

  final String id;
  final List<String> members;
  final Map<String, String> names;

  /// 'pending' | 'active' | 'ended' | 'declined' | 'blocked'.
  final String status;
  final String invitedBy;
  final int target;

  /// The week [progress] counts (its Saturday).
  final String week;
  final Map<String, int> progress;
  final Map<String, String> lastDone;
  final Map<String, bool> hideProgress;
  final Map<String, bool> muted;
  final String blockedBy;
  final String endedBy;
  final String lastCheerFrom;
  final String lastCheerKey;
  final DateTime? lastCheerAt;

  /// Cheers sent today, by sender: {uid: (day, n)}.
  final Map<String, (String, int)> cheersToday;
  final DateTime? updatedAt;

  bool get active => status == 'active';
  bool get pending => status == 'pending';
  bool get open => active || pending;

  /// The chat between the two: the same id as the pair (the two uids,
  /// sorted, joined by "_") — what the chat screen expects.
  String get chatId => id;

  String otherOf(String me) =>
      members.firstWhere((m) => m != me, orElse: () => '');

  String nameOf(String uid) => names[uid] ?? L.t('Your buddy', 'رفيقك');

  /// [uid]'s workouts toward the goal this week (0 once the week turned).
  int progressOf(String uid, DateTime now) =>
      week == buddyWeekKey(now) ? (progress[uid] ?? 0) : 0;

  bool doneToday(String uid, DateTime now) => lastDone[uid] == buddyDayKey(now);

  bool reached(String uid, DateTime now) => progressOf(uid, now) >= target;

  /// Cheers [uid] has left today (the server allows 3).
  int cheersLeft(String uid, DateTime now, {int perDay = 3}) {
    final c = cheersToday[uid];
    final used = c != null && c.$1 == buddyDayKey(now) ? c.$2 : 0;
    return (perDay - used).clamp(0, perDay);
  }

  factory BuddyPair.fromMap(String id, Map<String, dynamic> m) {
    Map<String, T> mapOf<T>(Object? v, T Function(Object?) f) => {
          if (v is Map)
            for (final e in v.entries)
              if (e.key is String) e.key as String: f(e.value),
        };
    final cheer = m['lastCheer'] is Map ? m['lastCheer'] as Map : const {};
    final at = cheer['at'];
    final up = m['updatedAt'];
    return BuddyPair(
      id: id,
      members: [
        for (final x in (m['members'] is List ? m['members'] as List : const []))
          if (x is String) x,
      ],
      names: mapOf(m['names'], (v) => '${v ?? ''}'),
      status: '${m['status'] ?? ''}',
      invitedBy: '${m['invitedBy'] ?? ''}',
      target: (m['target'] as num?)?.toInt() ?? 3,
      week: '${m['week'] ?? ''}',
      progress: mapOf(m['progress'], (v) => (v as num?)?.toInt() ?? 0),
      lastDone: mapOf(m['lastDone'], (v) => '${v ?? ''}'),
      hideProgress: mapOf(m['hideProgress'], (v) => v == true),
      muted: mapOf(m['muted'], (v) => v == true),
      blockedBy: '${m['blockedBy'] ?? ''}',
      endedBy: '${m['endedBy'] ?? ''}',
      lastCheerFrom: '${cheer['from'] ?? ''}',
      lastCheerKey: '${cheer['key'] ?? ''}',
      lastCheerAt: at is Timestamp ? at.toDate() : null,
      cheersToday: mapOf(m['cheers'], (v) {
        final c = v is Map ? v : const {};
        return ('${c['day'] ?? ''}', (c['n'] as num?)?.toInt() ?? 0);
      }),
      updatedAt: up is Timestamp ? up.toDate() : null,
    );
  }
}

/// Of a player's pairs, the one the buddy screen is about: an active one,
/// else a pending one, else — for a week — one the OTHER side ended (so it
/// can say «الربط انتهى» once). Null = no buddy.
BuddyPair? currentPair(List<BuddyPair> pairs, String me, DateTime now) {
  for (final p in pairs) {
    if (p.active) return p;
  }
  for (final p in pairs) {
    if (p.pending) return p;
  }
  BuddyPair? recent;
  for (final p in pairs) {
    if (p.status != 'ended' || p.endedBy == me) continue;
    final at = p.updatedAt;
    if (at == null || now.difference(at).inDays >= 7) continue;
    if (recent == null || at.isAfter(recent.updatedAt!)) recent = p;
  }
  return recent;
}
