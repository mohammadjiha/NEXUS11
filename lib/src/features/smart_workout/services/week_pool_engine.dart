/// The week as a POOL of workouts, not a calendar.
///
/// WHY THIS REPLACES THE WEEKDAY SCHEDULE
/// ──────────────────────────────────────
/// A plan used to pin each workout to a weekday: Saturday back, Sunday legs.
/// Real training does not work that way — the player comes to the gym when
/// they can, and picks what to train when they get there. Pinning meant a
/// missed Saturday was a missed BACK day rather than simply a day off, and it
/// forced a whole day-swapping feature just to let someone move leg day.
///
/// Here a week holds N workouts (daysPerWeek) with no dates attached. The
/// player picks any of the remaining ones on any day.
///
/// NOTHING HERE IS STORED
/// ──────────────────────
/// Done and rest are DERIVED from workoutHistory, which the app
/// already writes when a session finishes. Storing them would need something
/// to write "rest" every midnight — a scheduled job, per timezone, that keeps
/// running while a player is asleep, travelling or offline, and that can
/// disagree with what actually happened. A derived answer cannot drift from
/// the sessions it is computed from.
library;

/// What a single day of the week turned out to be.
enum DayOutcome {
  /// A session was logged on this day.
  done,

  /// The day has passed with no session.
  rest,

  /// Today, still open — the player can still train.
  today,

  /// Later this week; nothing decided yet.
  upcoming,
}

class DayStatus {
  const DayStatus({
    required this.date,
    required this.outcome,
    this.workoutName,
    this.fromOtherPlan = false,
  });

  final DateTime date;
  final DayOutcome outcome;

  /// The workout trained, when [outcome] is [DayOutcome.done].
  final String? workoutName;

  /// This session came from the plan the player is NOT following right now.
  ///
  /// A player can switch between their coach's plan and their own, and the
  /// history keeps both. Training a coach workout and then switching to your
  /// own plan used to show "Today — Workout Completed: صدر + باي" above a
  /// pool that has no صدر + باي in it, as if you had finished something from
  /// a list you were looking at.
  ///
  /// The day still counts as trained — you did train — but the UI can say
  /// where it came from, and the pool below does not count it. See the
  /// [computeWeek] note on why these are two different questions.
  final bool fromOtherPlan;
}

class WeekPool {
  const WeekPool({
    required this.weekStart,
    required this.days,
    required this.done,
    required this.remaining,
  });

  final DateTime weekStart;

  /// Saturday through Friday, always seven entries.
  final List<DayStatus> days;

  /// Workout names already trained this week.
  final List<String> done;

  /// Workouts from the pool not yet trained.
  ///
  /// Not called "skipped": inside a running week an untrained workout is
  /// simply not done yet, and there is still time. Skipped is a verdict on a
  /// week that has ended — see [skippedInWeek].
  final List<String> remaining;

  /// Whether a session was already logged today — one workout per day, so
  /// this is what closes the picker for the rest of the day.
  bool get trainedToday =>
      days.any((d) => d.outcome == DayOutcome.done && _isToday(d.date));
}

bool _isToday(DateTime d) {
  final n = DateTime.now();
  return d.year == n.year && d.month == n.month && d.day == n.day;
}

/// The Saturday that starts [d]'s week.
///
/// Dart's DateTime.weekday is Mon=1..Sun=7. The step back to Saturday is
/// (weekday + 1) % 7:
///
///   Sat 6 -> 0    Sun 7 -> 1    Mon 1 -> 2    Tue 2 -> 3
///   Wed 3 -> 4    Thu 4 -> 5    Fri 5 -> 6
///
/// The obvious-looking `weekday % 7` is wrong: it sends Saturday back six
/// days into the previous week, which silently shifted every status by a day
/// and dropped Saturday's own session out of the week entirely.
DateTime weekStartSaturday(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: (day.weekday + 1) % 7));
}

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// One workout in the week's pool.
typedef PoolItem = ({String id, String name});

/// One logged session. [routineId] is null for anything logged before that
/// field existed. [source] is 'coach' or 'self' — which plan the workout came
/// from, recorded on the session at the time it was trained.
typedef LoggedSession = ({
  DateTime date,
  String? routineId,
  String name,
  String source,
});

/// Works out the week from the [pool] and the [sessions] logged.
///
/// [now] is injected rather than read from the clock so this can be tested at
/// any point in any week.
///
/// TWO QUESTIONS, TWO SETS OF SESSIONS
/// ───────────────────────────────────
/// [planSource] ('coach' or 'self') is the plan the player follows right now,
/// and it splits this function in half, because "did you train today" and
/// "how much of THIS plan is left" are not the same question:
///
///   • The seven days, and trainedToday with them, come from EVERY session.
///     A player who trained this morning trained this morning; which list the
///     workout was picked from does not change that. Counting only the
///     current plan here would blank the day and hand the player a second
///     workout to do — the one-a-day limit would have a door in the back of
///     it that opens just by switching plans.
///
///   • done and remaining come only from sessions whose [source] matches
///     [planSource]. A coach workout is not progress through your own pool,
///     and showing it as done there marks off something that was never in
///     the list.
///
/// Days trained on the other plan are flagged [DayStatus.fromOtherPlan] so
/// the UI can say so rather than leave it unexplained.
WeekPool computeWeek({
  required List<PoolItem> pool,
  required List<LoggedSession> sessions,
  required DateTime now,
  required String planSource,
}) {
  final start = weekStartSaturday(now);
  final end = start.add(const Duration(days: 6));
  final today = DateTime(now.year, now.month, now.day);

  // Only this week's sessions count. A workout trained last week does not
  // make this week's copy of it done.
  final thisWeek = sessions
      .where((s) {
        final d = DateTime(s.date.year, s.date.month, s.date.day);
        return !d.isBefore(start) && !d.isAfter(end);
      })
      .toList()
    ..sort((a, b) => a.date.compareTo(b.date));

  // One workout per day: if more than one session lands on a day, the first
  // is the one that day is named after. The extras still count as sessions,
  // they just do not get a second row in a seven-row week.
  final byDay = <String, LoggedSession>{};
  for (final s in thisWeek) {
    final key = '${s.date.year}-${s.date.month}-${s.date.day}';
    byDay.putIfAbsent(key, () => s);
  }

  final days = <DayStatus>[];
  for (var i = 0; i < 7; i++) {
    final date = start.add(Duration(days: i));
    final key = '${date.year}-${date.month}-${date.day}';
    final session = byDay[key];

    if (session != null) {
      days.add(DayStatus(
        date: date,
        outcome: DayOutcome.done,
        workoutName: session.name,
        fromOtherPlan: session.source != planSource,
      ));
    } else if (_isSameDay(date, today)) {
      days.add(DayStatus(date: date, outcome: DayOutcome.today));
    } else if (date.isBefore(today)) {
      days.add(DayStatus(date: date, outcome: DayOutcome.rest));
    } else {
      days.add(DayStatus(date: date, outcome: DayOutcome.upcoming));
    }
  }

  // Match trained sessions back to the pool, consuming each entry at most
  // once — a pool can legitimately hold the same workout twice (two push days
  // a week), and training it once should leave the second copy available.
  //
  // By id first, by name only as a fallback. Name matching is what the id
  // was added to replace: a coach renaming a workout mid-week orphaned every
  // session already logged under the old name, so the player lost credit for
  // training they had done. Sessions logged before the id existed still have
  // nothing else to match on, which is why the fallback stays.
  final remaining = List<PoolItem>.from(pool);
  final done = <String>[];
  for (final s in thisWeek) {
    // Only this plan's sessions move this plan's pool. See the planSource
    // note above.
    if (s.source != planSource) continue;
    var i = -1;
    if (s.routineId != null && s.routineId!.isNotEmpty) {
      i = remaining.indexWhere((p) => p.id == s.routineId);
    }
    if (i < 0) {
      i = remaining.indexWhere(
        (p) => p.name.trim().toLowerCase() == s.name.trim().toLowerCase(),
      );
    }
    if (i >= 0) done.add(remaining.removeAt(i).name);
  }

  return WeekPool(
    weekStart: start,
    days: days,
    done: done,
    remaining: remaining.map((p) => p.name).toList(),
  );
}

/// How many pool workouts went untrained in the week starting [weekStart].
///
/// Separate from [computeWeek] because it answers a backward-looking
/// question. Used for the previous-week summary and for the nudge that tells
/// a player what they have left.
/// [planSource] filters the same way [computeWeek] does: a workout trained on
/// the other plan did not cover a gap in this one, so it must not hide a
/// skipped entry.
List<String> skippedInWeek({
  required List<PoolItem> pool,
  required List<LoggedSession> sessions,
  required DateTime weekStart,
  required String planSource,
}) {
  final start = weekStartSaturday(weekStart);
  final end = start.add(const Duration(days: 6));
  final inWeek = sessions.where((s) {
    if (s.source != planSource) return false;
    final d = DateTime(s.date.year, s.date.month, s.date.day);
    return !d.isBefore(start) && !d.isAfter(end);
  });

  final remaining = List<PoolItem>.from(pool);
  for (final s in inWeek) {
    var i = -1;
    if (s.routineId != null && s.routineId!.isNotEmpty) {
      i = remaining.indexWhere((p) => p.id == s.routineId);
    }
    if (i < 0) {
      i = remaining.indexWhere(
        (p) => p.name.trim().toLowerCase() == s.name.trim().toLowerCase(),
      );
    }
    if (i >= 0) remaining.removeAt(i);
  }
  return remaining.map((p) => p.name).toList();
}
