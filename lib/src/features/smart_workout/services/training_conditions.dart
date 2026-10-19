import '../providers/workout_history_provider.dart' show CompletedSession;

/// What happens to a player over the months, read from their log: a break
/// and the way back, whether they have outgrown their level (or it is too
/// much for them), and the weight for a lift moving to another rep range.
/// Pure functions — the plan (WorkoutPlanEngine via TrainingProfile), the
/// session and the home cards all ask the same questions here.

/// A gap this long between sessions is a break: the way back starts lighter.
const kComebackGapDays = 14;

/// A shorter gap counts as a break too once the player SAYS they were away
/// («راجع بعد انقطاع»): a week off they tell us about is worth easing into.
const kToldBreakDays = 7;

/// How long the way back lasts, from the first session after the break.
const kComebackDays = 14;

/// A break this long: the offer to train a level lower for one block.
const kLongBreakDays = 90;

/// After being sick, this many days come back lighter.
const kSickEaseDays = 7;

/// A turned-down level offer comes back this many days later.
const kLevelOfferAgainDays = 56;

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Coming back after a break (or after being sick).
///
///   2–4 weeks off   → 85 % of the last weight
///   1–2 months off  → 75 %, one set fewer
///   2 months +      → 65 %, one set fewer, one more rep in reserve
///   after sick days → 85 % for a week
///
/// No weight step up during it. [pending] = the break is still going (no
/// session since): the plan is already lighter for the first one back.
class Comeback {
  const Comeback({
    required this.gapDays,
    required this.start,
    required this.pending,
    this.fromSick = false,
    this.tired = false,
  });

  final int gapDays;

  /// The first day back (today while [pending]).
  final DateTime start;
  final bool pending;
  final bool fromSick;

  /// They said they feel a bit tired coming back: one notch lighter than
  /// the break alone would give — 10 % off, one set fewer, one more rep in
  /// reserve.
  final bool tired;

  double get _base => fromSick
      ? 0.85
      : gapDays >= 56
          ? 0.65
          : gapDays >= 28
              ? 0.75
              : 0.85;
  double get factor => tired ? (_base - 0.10).clamp(0.55, 1.0) : _base;

  int get setDrop => (!fromSick && gapDays >= 28 ? 1 : 0) + (tired ? 1 : 0);
  int get rirPlus => (!fromSick && gapDays >= 56 ? 1 : 0) + (tired ? 1 : 0);

  /// The last day of the way back.
  DateTime get until => start.add(
      Duration(days: (fromSick ? kSickEaseDays : kComebackDays) - 1));

  bool get longBreak => !fromSick && gapDays >= kLongBreakDays;

  int get percent => (factor * 100).round();
}

/// The comeback in force at [now], from the session dates; null when the
/// player is training as usual (or has never trained — nothing to come back
/// to). [sickUntil]: the last sick day the player set, if any.
///
/// [answeredFrom] / [tired]: the «راجع بعد انقطاع» answers, for the break
/// that began after the session day [answeredFrom] — a break the player told
/// us about counts from [kToldBreakDays], and "tired" makes it lighter.
Comeback? comebackOf(
  Iterable<DateTime> sessionTimes,
  DateTime now, {
  DateTime? sickUntil,
  DateTime? answeredFrom,
  bool tired = false,
}) {
  final told = answeredFrom == null ? null : _day(answeredFrom);
  final days = {for (final t in sessionTimes) _day(t)}.toList()
    ..sort((a, b) => b.compareTo(a)); // newest first
  final today = _day(now);
  if (days.isNotEmpty) {
    final idle = today.difference(days.first).inDays;
    final toldNow = told != null && told == days.first;
    if (idle >= kComebackGapDays || (toldNow && idle >= kToldBreakDays)) {
      return Comeback(
          gapDays: idle, start: today, pending: true, tired: toldNow && tired);
    }
    // Back already: the latest session that ended a break, while its two
    // weeks last.
    for (var i = 0; i < days.length - 1; i++) {
      if (today.difference(days[i]).inDays >= kComebackDays) break;
      final gap = days[i].difference(days[i + 1]).inDays;
      final toldThis = told != null && told == days[i + 1];
      if (gap >= kComebackGapDays || (toldThis && gap >= kToldBreakDays)) {
        return Comeback(
          gapDays: gap,
          start: days[i],
          pending: false,
          tired: toldThis && tired,
        );
      }
    }
  }
  if (sickUntil != null) {
    final back = _day(sickUntil).add(const Duration(days: 1));
    final since = today.difference(back).inDays;
    if (since >= 0 && since < kSickEaseDays) {
      return Comeback(
        gapDays: 0,
        start: back,
        pending: false,
        fromSick: true,
      );
    }
  }
  return null;
}

/// The session times of a log, newest first.
List<DateTime> sessionTimes(List<CompletedSession> history) => [
      for (final s in history) ?s.timestamp,
    ]..sort((a, b) => b.compareTo(a));

/// Best estimated one-rep max (Epley) per exercise, over the sessions in
/// [from, to).
Map<String, double> _bestE1rm(
  List<CompletedSession> history,
  DateTime from,
  DateTime to,
) {
  final out = <String, double>{};
  for (final s in history) {
    final t = s.timestamp;
    if (t == null || t.isBefore(from) || !t.isBefore(to)) continue;
    for (final e in s.exercisesLog ?? const []) {
      if (e is! Map) continue;
      final name = e['name'];
      final sets = e['sets'];
      if (name is! String || sets is! List) continue;
      for (final st in sets) {
        if (st is! Map || st['skipped'] == true) continue;
        final kg = double.tryParse('${st['kg']}') ?? 0;
        final reps = int.tryParse('${st['reps']}') ?? 0;
        if (kg <= 0 || reps <= 0) continue;
        final e1rm = kg * (1 + reps / 30);
        if (e1rm > (out[name] ?? 0)) out[name] = e1rm;
      }
    }
  }
  return out;
}

/// The lifts went up over the last three blocks: the best estimated 1RM of
/// each exercise in the first four weeks against the last four. At least
/// three exercises compared, and half of them up by 5 % or more — what a
/// level-up asks for besides time and sessions.
bool liftsProgressed(List<CompletedSession> history, DateTime now) {
  final early = _bestE1rm(
    history,
    now.subtract(const Duration(days: 15 * 7)),
    now.subtract(const Duration(days: 11 * 7)),
  );
  final late = _bestE1rm(
    history,
    now.subtract(const Duration(days: 4 * 7)),
    now.add(const Duration(days: 1)),
  );
  var compared = 0;
  var up = 0;
  for (final e in late.entries) {
    final before = early[e.key];
    if (before == null || before <= 0) continue;
    compared++;
    if (e.value >= before * 1.05) up++;
  }
  return compared >= 3 && up * 2 >= compared;
}

/// Share of the planned sets done over the last [n] sessions (0–1); null
/// with fewer sessions than that.
double? recentCompletion(List<CompletedSession> history, {int n = 8}) {
  final sorted = [
    for (final s in history)
      if (s.timestamp != null && s.totalSets > 0) s,
  ]..sort((a, b) => b.timestamp!.compareTo(a.timestamp!));
  if (sorted.length < n) return null;
  var done = 0;
  var planned = 0;
  for (final s in sorted.take(n)) {
    done += s.completedSets;
    planned += s.totalSets;
  }
  return planned == 0 ? null : done / planned;
}

/// Too much for this level: under 60 % of the planned sets done over the
/// last eight sessions.
const kLowCompletion = 0.6;

int? _repsTop(String reps) {
  final m = RegExp(r'^\s*(\d+)\s*(?:-\s*(\d+))?\s*$').firstMatch(reps);
  if (m == null) return null;
  return int.tryParse(m.group(2) ?? m.group(1)!);
}

int? _repsBottom(String reps) {
  final m = RegExp(r'^\s*(\d+)\s*(?:-\s*(\d+))?\s*$').firstMatch(reps);
  if (m == null) return null;
  return int.tryParse(m.group(1)!);
}

/// The last weight was lifted for [lastReps]; the plan now asks for [reps]
/// (a strength block's 4-6 after a muscle block's 8-12, or back). The
/// factor that moves the weight there — ×1.1 to heavy, ×0.88 back to the
/// usual range — or null when the range is the same.
double? repRangeFactor(int lastReps, String reps) {
  if (lastReps <= 0) return null;
  final top = _repsTop(reps);
  final bottom = _repsBottom(reps);
  if (top == null || bottom == null) return null;
  if (top <= 6 && lastReps >= 8) return 1.1;
  if (bottom >= 8 && lastReps <= 6) return 0.88;
  return null;
}

// ── Ramadan ─────────────────────────────────────────────────────────────────
//
// Ramadan mode only works in Ramadan. Its days come from the arithmetic
// (tabular) Islamic calendar — no package, no network — which lands within
// a day of the announced dates (1445: 11 Mar – 9 Apr 2024; 1447: 18 Feb –
// 19 Mar 2026). Moon sighting can move the start or the end by a day, so
// the window is one day wider on each side.

/// Julian day number of a Gregorian date (Fliegel – Van Flandern).
int _julianDay(int y, int m, int d) {
  final a = (m - 14) ~/ 12;
  return (1461 * (y + 4800 + a)) ~/ 4 +
      (367 * (m - 2 - 12 * a)) ~/ 12 -
      (3 * ((y + 4900 + a) ~/ 100)) ~/ 4 +
      d -
      32075;
}

/// The Hijri (arithmetic calendar) month and day of [date].
({int month, int day}) _hijri(DateTime date) {
  var l = _julianDay(date.year, date.month, date.day) - 1948440 + 10632;
  final n = (l - 1) ~/ 10631;
  l = l - 10631 * n + 354;
  final j = ((10985 - l) ~/ 5316) * ((50 * l) ~/ 17719) +
      (l ~/ 5670) * ((43 * l) ~/ 15238);
  l = l -
      ((30 - j) ~/ 15) * ((17719 * j) ~/ 50) -
      (j ~/ 16) * ((15238 * j) ~/ 43) +
      29;
  final month = (24 * l) ~/ 709;
  final day = l - (709 * month) ~/ 24;
  return (month: month, day: day);
}

bool _isRamadan(DateTime d) => _hijri(d).month == 9;

/// The Ramadan [now] falls in — its first and last day, a day of margin
/// each side for the moon sighting — or null outside it.
({DateTime start, DateTime end})? ramadanAround(DateTime now) {
  final today = _day(now);
  DateTime? inside;
  for (final d in [
    today,
    today.add(const Duration(days: 1)), // starts tomorrow by sighting
    today.subtract(const Duration(days: 1)), // ended yesterday by the table
  ]) {
    if (_isRamadan(d)) {
      inside = d;
      break;
    }
  }
  if (inside == null) return null;
  var start = inside;
  while (_isRamadan(start.subtract(const Duration(days: 1)))) {
    start = start.subtract(const Duration(days: 1));
  }
  var end = inside;
  while (_isRamadan(end.add(const Duration(days: 1)))) {
    end = end.add(const Duration(days: 1));
  }
  return (
    start: start.subtract(const Duration(days: 1)),
    end: end.add(const Duration(days: 1)),
  );
}

/// The first day of the next Ramadan after [now] (by the table).
DateTime nextRamadanStart(DateTime now) {
  var d = _day(now).add(const Duration(days: 1));
  while (_isRamadan(d)) {
    d = d.add(const Duration(days: 1));
  }
  while (!_isRamadan(d)) {
    d = d.add(const Duration(days: 1));
  }
  return d;
}
