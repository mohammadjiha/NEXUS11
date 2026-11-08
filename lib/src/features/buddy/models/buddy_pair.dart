import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../../core/localization/app_localizations.dart';

/// «رفيق الالتزام» — two players of a gym who train together, by choice: a
/// one-off shared workout or a standing buddy, an agreed time, a shared
/// reminder, «تمرّنا سوا» from both, and a together goal — never a
/// comparison of weights or performance.
/// buddies/{pairId} is written only by the buddy functions; each member reads
/// it. See functions/buddy.js «رفيق الالتزام» for every field, and
/// functions/buddy_rules.js for the rules this file mirrors.
///
/// Pure Dart besides the Firestore types; see test/unit/utils/buddy_test.dart.

/// The ready-made messages, by the key the server knows them by: cheers,
/// then the short ones for a session day.
const kBuddyCheers = <String, (String, String)>{
  'push': ('Keep going 💪', 'شد حيلك 💪'),
  'one_left': ('One more to go 🔥', 'باقي تمرين واحد 🔥'),
  'proud': ('Proud of you 👏', 'فخور فيك 👏'),
  'together': ("Let's keep at it together 🤝", 'يلا نكمّل سوا 🤝'),
  'rest': ('Rest well, come back stronger 😴', 'ارتاح منيح وارجع أقوى 😴'),
};

const kBuddyQuick = <String, (String, String)>{
  'arrived': ("I'm here 📍", 'أنا وصلت 📍'),
  'waiting': ('Waiting for you ⏳', 'ناطرَك ⏳'),
  'on_way': ('On my way 🚗', 'بالطريق 🚗'),
  'late': ('Running a bit late 🙏', 'تأخرت شوي 🙏'),
  'well_done': ('Well done 💪', 'يعطيك العافية 💪'),
};

String buddyCheerText(String key) {
  final c = kBuddyQuick[key] ?? kBuddyCheers[key];
  return c == null ? '' : L.t(c.$1, c.$2);
}

/// Shared goals on offer: sessions TOGETHER a week.
const kBuddyTargets = [1, 2, 3, 4];

/// Together sessions before the «رفيق تمرين نشط» badge can be offered.
const kBuddyBadgeAt = 10;

/// Days of the gym week, Saturday first.
const kBuddyDays = ['sat', 'sun', 'mon', 'tue', 'wed', 'thu', 'fri'];

String buddyDayLabel(String d, {bool short = false}) => switch (d) {
  'sat' => L.t(short ? 'Sat' : 'Saturday', 'السبت'),
  'sun' => L.t(short ? 'Sun' : 'Sunday', 'الأحد'),
  'mon' => L.t(short ? 'Mon' : 'Monday', 'الاثنين'),
  'tue' => L.t(short ? 'Tue' : 'Tuesday', 'الثلاثاء'),
  'wed' => L.t(short ? 'Wed' : 'Wednesday', 'الأربعاء'),
  'thu' => L.t(short ? 'Thu' : 'Thursday', 'الخميس'),
  'fri' => L.t(short ? 'Fri' : 'Friday', 'الجمعة'),
  _ => d,
};

/// Parts of the day a player can say they are free, and the hour the app
/// suggests for each.
const kBuddySlots = <String, String>{'m': '09:00', 'a': '14:00', 'e': '18:00'};

String buddySlotLabel(String s) => switch (s) {
  'm' => L.t('Morning', 'صبح'),
  'a' => L.t('Afternoon', 'ظهر'),
  'e' => L.t('Evening', 'مسا'),
  _ => s,
};

/// yyyy-mm-dd of [d].
String buddyDayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime buddyDayOf(String key) {
  final p = key.split('-');
  if (p.length != 3) return DateTime(0);
  return DateTime(
    int.tryParse(p[0]) ?? 0,
    int.tryParse(p[1]) ?? 1,
    int.tryParse(p[2]) ?? 1,
  );
}

/// The Saturday that starts [d]'s week, as the server keys it.
String buddyWeekKey(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return buddyDayKey(day.subtract(Duration(days: (day.weekday + 1) % 7)));
}

/// "sat" … "fri" of [d].
String buddyDayName(DateTime d) => kBuddyDays[(d.weekday + 1) % 7];

/// "18:00" → minutes, or null.
int? buddyMinutes(String t) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(t.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!), mm = int.parse(m.group(2)!);
  return h > 23 || mm > 59 ? null : h * 60 + mm;
}

/// "18:00" → "6:00 PM" / "6:00 مساءً".
String buddyTimeLabel(String t) {
  final m = buddyMinutes(t);
  if (m == null) return t;
  final h = m ~/ 60, h12 = h % 12 == 0 ? 12 : h % 12;
  final mm = (m % 60).toString().padLeft(2, '0');
  return h < 12
      ? L.t('$h12:$mm AM', '$h12:$mm صباحاً')
      : L.t('$h12:$mm PM', '$h12:$mm مساءً');
}

/// The agreed (or proposed) time. Ongoing: weekdays; once: one date.
class BuddyPlan {
  const BuddyPlan({
    this.days = const [],
    this.date = '',
    required this.time,
    this.by = '',
    this.agreed = false,
    this.agreedOn = '',
  });

  final List<String> days;
  final String date;
  final String time;
  final String by;
  final bool agreed;

  /// The day it was agreed (yyyy-mm-dd): no session is asked about before it.
  final String agreedOn;

  static BuddyPlan? fromMap(Object? v) {
    if (v is! Map) return null;
    final time = '${v['time'] ?? ''}';
    if (buddyMinutes(time) == null) return null;
    return BuddyPlan(
      days: [
        for (final d in (v['days'] is List ? v['days'] as List : const []))
          if (kBuddyDays.contains(d)) d as String,
      ],
      date: '${v['date'] ?? ''}',
      time: time,
      by: '${v['by'] ?? ''}',
      agreed: v['agreed'] == true,
      agreedOn: '${v['agreedOn'] ?? ''}',
    );
  }

  /// «كل السبت والثلاثاء · 6:00 مساءً» / «السبت 24/10 · 6:00 مساءً».
  String label({required bool once}) {
    if (once) {
      final d = buddyDayOf(date);
      return '${buddyDayLabel(buddyDayName(d))} ${d.day}/${d.month} · ${buddyTimeLabel(time)}';
    }
    final names = days.map((d) => buddyDayLabel(d)).join(L.t(' & ', ' و'));
    return L.t(
      'Every $names · ${buddyTimeLabel(time)}',
      'كل $names · ${buddyTimeLabel(time)}',
    );
  }
}

/// One session day: each one's answer before it and after it.
class BuddySession {
  const BuddySession({
    this.rsvp = const {},
    this.out = const {},
    this.counted = false,
  });

  /// {uid: coming | postpone | excuse}
  final Map<String, String> rsvp;

  /// {uid: together | postponed | excused}
  final Map<String, String> out;
  final bool counted;

  /// What it became — functions/buddy_rules.js sessionStatus. An apology or
  /// a postponement settles it that way; it is never «missed».
  String status(List<String> members) {
    if (members.any((m) => out[m] == 'excused' || rsvp[m] == 'excuse')) {
      return 'excused';
    }
    if (members.any((m) => out[m] == 'postponed' || rsvp[m] == 'postpone')) {
      return 'postponed';
    }
    if (members.isNotEmpty && members.every((m) => out[m] == 'together')) {
      return 'together';
    }
    return 'open';
  }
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
    this.kind = 'ongoing',
    this.blockedBy = '',
    this.endedBy = '',
    this.lastCheerFrom = '',
    this.lastCheerKey = '',
    this.lastCheerAt,
    this.cheersToday = const {},
    this.updatedAt,
    this.startedAt,
    this.overlap = const [],
    this.availSet = const {},
    this.plan,
    this.sessions = const {},
    this.togetherWeek = '',
    this.togetherN = 0,
    this.togetherTotal = 0,
    this.muteReminders = const {},
    this.shareHistory = const {},
    this.shareWorkout = const {},
    this.shared = const {},
    this.pausedUntil = '',
    this.checkInOpen = false,
    this.checkInReason = '',
    this.checkInVotes = const {},
    this.badgeVotes = const {},
    this.badgeOn = false,
  });

  final String id;
  final List<String> members;
  final Map<String, String> names;

  /// 'pending' | 'active' | 'ended' | 'declined' | 'blocked'.
  final String status;
  final String invitedBy;

  /// 'ongoing' (a standing buddy) | 'once' (one shared workout).
  final String kind;

  /// Sessions together a week.
  final int target;

  /// The week [progress] counts (its Saturday).
  final String week;

  /// Each one's own workouts — only "trained today" is ever shown.
  final Map<String, int> progress;
  final Map<String, String> lastDone;

  /// «خبّي التزامي»: the buddy does not see that I trained on my own.
  final Map<String, bool> hideProgress;

  /// Messages and cheers muted.
  final Map<String, bool> muted;
  final String blockedBy;

  /// A uid, or 'checkin' when the private question ended it (nobody learns
  /// who said no).
  final String endedBy;
  final String lastCheerFrom;
  final String lastCheerKey;
  final DateTime? lastCheerAt;

  /// Cheers sent today, by sender: {uid: (day, n)}.
  final Map<String, (String, int)> cheersToday;
  final DateTime? updatedAt;
  final DateTime? startedAt;

  /// Slots ("sat_e") both are free in — all either sees of the other's.
  final List<String> overlap;
  final Map<String, bool> availSet;
  final BuddyPlan? plan;
  final Map<String, BuddySession> sessions;
  final String togetherWeek;
  final int togetherN;
  final int togetherTotal;
  final Map<String, bool> muteReminders;
  final Map<String, bool> shareHistory;
  final Map<String, bool> shareWorkout;

  /// What a member chose to share of a workout: {uid: (day, title, names)}.
  final Map<String, (String, String, List<String>)> shared;

  /// Paused for both until this day (yyyy-mm-dd), or ''.
  final String pausedUntil;
  final bool checkInOpen;

  /// 'period' (every 4 weeks) | 'once' (a one-off done — keep going?).
  final String checkInReason;
  final Map<String, String> checkInVotes;
  final Map<String, bool> badgeVotes;
  final bool badgeOn;

  bool get active => status == 'active';
  bool get pending => status == 'pending';
  bool get open => active || pending;
  bool get once => kind == 'once';

  /// The chat between the two: the same id as the pair (the two uids,
  /// sorted, joined by "_") — what the chat screen expects.
  String get chatId => id;

  String otherOf(String me) =>
      members.firstWhere((m) => m != me, orElse: () => '');

  String nameOf(String uid) => names[uid] ?? L.t('Your buddy', 'رفيقك');

  bool doneToday(String uid, DateTime now) => lastDone[uid] == buddyDayKey(now);

  /// [uid]'s own workouts this week (0 once the week turned).
  int progressOf(String uid, DateTime now) =>
      week == buddyWeekKey(now) ? (progress[uid] ?? 0) : 0;

  /// Sessions together this week.
  int togetherThisWeek(DateTime now) =>
      togetherWeek == buddyWeekKey(now) ? togetherN : 0;

  /// The history is shown only when both agreed to it.
  bool get historyShared =>
      members.isNotEmpty && members.every((m) => shareHistory[m] ?? false);

  bool paused(DateTime now) =>
      pausedUntil.isNotEmpty && pausedUntil.compareTo(buddyDayKey(now)) >= 0;

  /// Messages [uid] has left today (the server allows 6).
  int cheersLeft(String uid, DateTime now, {int perDay = 6}) {
    final c = cheersToday[uid];
    final used = c != null && c.$1 == buddyDayKey(now) ? c.$2 : 0;
    return (perDay - used).clamp(0, perDay);
  }

  bool get agreed => plan?.agreed ?? false;

  bool isSessionDay(DateTime d) {
    final p = plan;
    if (p == null || !p.agreed) return false;
    return once ? p.date == buddyDayKey(d) : p.days.contains(buddyDayName(d));
  }

  BuddySession sessionOn(String day) => sessions[day] ?? const BuddySession();

  String statusOn(String day) => sessionOn(day).status(members);

  /// When the session of [day] starts.
  DateTime? startOn(DateTime day) {
    final m = buddyMinutes(plan?.time ?? '');
    if (m == null) return null;
    return DateTime(day.year, day.month, day.day, m ~/ 60, m % 60);
  }

  /// The next session day from [now] on (today counts until 3 hours after
  /// its start), within [days].
  DateTime? nextSession(DateTime now, {int days = 14}) {
    final today = DateTime(now.year, now.month, now.day);
    for (var i = 0; i <= days; i++) {
      final d = today.add(Duration(days: i));
      if (!isSessionDay(d)) continue;
      final s = startOn(d);
      if (i == 0 && s != null && now.isAfter(s.add(const Duration(hours: 3)))) {
        continue;
      }
      return d;
    }
    return null;
  }

  /// A recent session day [me] still has to say how it went: started, not
  /// settled, no answer from me yet. Today first, then up to 3 days back.
  DateTime? toConfirm(String me, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    for (var i = 0; i <= 3; i++) {
      final d = today.subtract(Duration(days: i));
      final key = buddyDayKey(d);
      final s = sessionOn(key);
      final started = startOn(d);
      final since = plan?.agreedOn ?? '';
      final isSession =
          (isSessionDay(d) && (since.isEmpty || key.compareTo(since) >= 0)) ||
          s.out.isNotEmpty;
      if (!isSession || s.out[me] != null || statusOn(key) != 'open') continue;
      if (i == 0 && started != null && now.isBefore(started)) continue;
      return d;
    }
    return null;
  }

  factory BuddyPair.fromMap(String id, Map<String, dynamic> m) {
    Map<String, T> mapOf<T>(Object? v, T Function(Object?) f) => {
      if (v is Map)
        for (final e in v.entries)
          if (e.key is String) e.key as String: f(e.value),
    };
    DateTime? ts(Object? v) => v is Timestamp ? v.toDate() : null;
    final cheer = m['lastCheer'] is Map ? m['lastCheer'] as Map : const <dynamic, dynamic>{};
    final together = m['together'] is Map ? m['together'] as Map : const <dynamic, dynamic>{};
    final checkIn = m['checkIn'] is Map ? m['checkIn'] as Map : const <dynamic, dynamic>{};
    final badge = m['badge'] is Map ? m['badge'] as Map : const <dynamic, dynamic>{};
    return BuddyPair(
      id: id,
      members: [
        for (final x
            in (m['members'] is List ? m['members'] as List : const []))
          if (x is String) x,
      ],
      names: mapOf(m['names'], (v) => '${v ?? ''}'),
      status: '${m['status'] ?? ''}',
      invitedBy: '${m['invitedBy'] ?? ''}',
      kind: m['kind'] == 'once' ? 'once' : 'ongoing',
      target: (m['target'] as num?)?.toInt() ?? 2,
      week: '${m['week'] ?? ''}',
      progress: mapOf(m['progress'], (v) => (v as num?)?.toInt() ?? 0),
      lastDone: mapOf(m['lastDone'], (v) => '${v ?? ''}'),
      hideProgress: mapOf(m['hideProgress'], (v) => v == true),
      muted: mapOf(m['muted'], (v) => v == true),
      blockedBy: '${m['blockedBy'] ?? ''}',
      endedBy: '${m['endedBy'] ?? ''}',
      lastCheerFrom: '${cheer['from'] ?? ''}',
      lastCheerKey: '${cheer['key'] ?? ''}',
      lastCheerAt: ts(cheer['at']),
      cheersToday: mapOf(m['cheers'], (v) {
        final c = v is Map ? v : const <dynamic, dynamic>{};
        return ('${c['day'] ?? ''}', (c['n'] as num?)?.toInt() ?? 0);
      }),
      updatedAt: ts(m['updatedAt']),
      startedAt: ts(m['startedAt']),
      overlap: [
        for (final x
            in (m['overlap'] is List ? m['overlap'] as List : const []))
          if (x is String) x,
      ],
      availSet: mapOf(m['availSet'], (v) => v == true),
      plan: BuddyPlan.fromMap(m['plan']),
      sessions: mapOf(m['sessions'], (v) {
        final s = v is Map ? v : const <dynamic, dynamic>{};
        return BuddySession(
          rsvp: mapOf(s['rsvp'], (x) => '${x ?? ''}'),
          out: mapOf(s['out'], (x) => '${x ?? ''}'),
          counted: s['counted'] == true,
        );
      }),
      togetherWeek: '${together['week'] ?? ''}',
      togetherN: (together['n'] as num?)?.toInt() ?? 0,
      togetherTotal: (m['togetherTotal'] as num?)?.toInt() ?? 0,
      muteReminders: mapOf(m['muteReminders'], (v) => v == true),
      shareHistory: mapOf(m['shareHistory'], (v) => v == true),
      shareWorkout: mapOf(m['shareWorkout'], (v) => v == true),
      shared: mapOf(m['shared'], (v) {
        final s = v is Map ? v : const <dynamic, dynamic>{};
        return (
          '${s['day'] ?? ''}',
          '${s['title'] ?? ''}',
          [
            for (final e
                in (s['exercises'] is List ? s['exercises'] as List : const []))
              '$e',
          ],
        );
      }),
      pausedUntil: '${m['pausedUntil'] ?? ''}',
      checkInOpen: checkIn['open'] == true,
      checkInReason: '${checkIn['reason'] ?? ''}',
      checkInVotes: mapOf(checkIn['votes'], (v) => '${v ?? ''}'),
      badgeVotes: mapOf(badge['votes'], (v) => v == true),
      badgeOn: badge['on'] == true,
    );
  }
}

/// A suggested plan from the slots both are free in: the part of the day
/// they share most, on up to [target] days spread over the week (ongoing),
/// or the first such day from [now] on (once). Null when they share none.
BuddyPlan? suggestPlan(
  List<String> overlap, {
  required bool once,
  required int target,
  required DateTime now,
}) {
  if (overlap.isEmpty) return null;
  if (once) {
    final today = DateTime(now.year, now.month, now.day);
    for (var i = 0; i <= 14; i++) {
      final d = today.add(Duration(days: i));
      for (final s in kBuddySlots.keys) {
        if (!overlap.contains('${buddyDayName(d)}_$s')) continue;
        final time = kBuddySlots[s]!;
        if (i == 0 &&
            now.isAfter(
              DateTime(d.year, d.month, d.day, buddyMinutes(time)! ~/ 60),
            )) {
          continue;
        }
        return BuddyPlan(date: buddyDayKey(d), time: time);
      }
    }
    return null;
  }
  String? best;
  var bestDays = <String>[];
  for (final s in kBuddySlots.keys) {
    final days = [
      for (final d in kBuddyDays)
        if (overlap.contains('${d}_$s')) d,
    ];
    if (days.length > bestDays.length) {
      best = s;
      bestDays = days;
    }
  }
  if (best == null) return null;
  final n = target.clamp(1, bestDays.length);
  // Spread: every (length / n)-th day, so two sessions are not back to back.
  final step = bestDays.length / n;
  final days = [for (var i = 0; i < n; i++) bestDays[(i * step).floor()]];
  return BuddyPlan(days: days, time: kBuddySlots[best]!);
}

/// Of a player's pairs, the ones the buddy screen is about: open ones (a
/// standing buddy first, then a one-off), else — for a week — one the OTHER
/// side ended (so it can say so once). Empty = no buddy.
List<BuddyPair> openPairs(List<BuddyPair> pairs, String me, DateTime now) {
  final open =
      [
        for (final p in pairs)
          if (p.open) p,
      ]..sort((a, b) {
        if (a.once != b.once) return a.once ? 1 : -1;
        if (a.active != b.active) return a.active ? -1 : 1;
        return 0;
      });
  if (open.isNotEmpty) return open;
  BuddyPair? recent;
  for (final p in pairs) {
    if (p.status != 'ended' || p.endedBy == me) continue;
    final at = p.updatedAt;
    if (at == null || now.difference(at).inDays >= 7) continue;
    if (recent == null || at.isAfter(recent.updatedAt!)) recent = p;
  }
  return recent == null ? const [] : [recent];
}

/// The first of [openPairs], or null.
BuddyPair? currentPair(List<BuddyPair> pairs, String me, DateTime now) {
  final l = openPairs(pairs, me, now);
  return l.isEmpty ? null : l.first;
}
