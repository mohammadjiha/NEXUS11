import 'step_state.dart';

/// The step counter's arithmetic — pure functions, no platform calls, so the
/// background service and the app compute the same thing from the same
/// inputs.
class StepCore {
  const StepCore._();

  /// How close to midnight the last confirmed counter value must be for it
  /// to count as "where today starts".
  static const _trustBeforeMidnight = Duration(hours: 3);

  /// Moves [s] onto the calendar day of [now], if it is not already there.
  ///
  /// THE PART THAT DECIDES ACCURACY ON ANDROID. The phone's step counter
  /// only knows "steps since the phone was switched on". Today's count is
  /// that number minus wherever it stood at midnight — and the old code took
  /// "wherever it stood" from the first reading AFTER opening the app, so
  /// every step before the player opened it that day was lost (the 0 on the
  /// steps screen).
  ///
  /// Now: if something was listening to the sensor shortly before midnight
  /// (the background service always is), the last value it saw IS midnight's
  /// value, exactly. If nothing was, the start is left unknown and the first
  /// reading sets it — undercounting the early hours rather than handing
  /// yesterday evening's steps to today.
  static StepState rollover(StepState s, DateTime now) {
    final key = stepDayKey(now);
    if (s.day == key) return s;

    int? base;
    final confirmedAt = _latest(s.trackedAt, s.lastRawAt);
    if (s.lastRaw != null && confirmedAt != null) {
      final midnight = DateTime(now.year, now.month, now.day);
      final at = DateTime.fromMillisecondsSinceEpoch(confirmedAt);
      if (!at.isAfter(midnight) &&
          midnight.difference(at) <= _trustBeforeMidnight) {
        base = s.lastRaw;
      }
    }

    return StepState(
      day: key,
      today: 0,
      base: base,
      lastRaw: s.lastRaw,
      lastRawAt: s.lastRawAt,
      trackedAt: s.trackedAt,
      lastStepAt: s.lastStepAt,
    );
  }

  /// Android: one reading of the since-boot counter.
  static StepState applyRaw(StepState s, int raw, DateTime now) {
    s = rollover(s, now);
    final ms = now.millisecondsSinceEpoch;

    var base = s.base;
    // Unknown start, or the counter went BACKWARDS (the phone rebooted and
    // it restarted from 0): carry on from today's count instead of jumping.
    if (base == null || (s.lastRaw != null && raw < s.lastRaw!)) {
      base = raw - s.today;
    }

    final fromSensor = raw - base;
    // Never backwards: a smaller figure means a source lost data, not that
    // the player un-walked.
    final today = fromSensor > s.today ? fromSensor : s.today;

    return s.copyWith(
      today: today,
      base: () => base,
      lastRaw: raw,
      lastRawAt: ms,
      lastStepAt: today > s.today ? ms : null,
    );
  }

  /// iPhone: steps since midnight, straight from the motion chip. [forDay]
  /// is the day the platform says the figure belongs to — a value from
  /// yesterday's query arriving after midnight is ignored, not added.
  static StepState applyToday(
    StepState s,
    int value,
    DateTime now, {
    required String forDay,
  }) {
    s = rollover(s, now);
    if (forDay != s.day || value <= s.today) return s;
    return s.copyWith(today: value, lastStepAt: now.millisecondsSinceEpoch);
  }

  /// Apple Health / Health Connect said [healthSteps] for today. They
  /// combine every device (a watch counts steps the phone never felt), so
  /// when they are AHEAD, the count jumps to them — and on Android the
  /// sensor's reference point moves with it, so the next live steps are
  /// added on top instead of being swallowed.
  static StepState anchor(StepState s, int healthSteps, DateTime now) {
    s = rollover(s, now);
    if (healthSteps <= s.today) return s;
    final raw = s.lastRaw;
    return s.copyWith(
      today: healthSteps,
      base: () => (s.base != null && raw != null) ? raw - healthSteps : null,
    );
  }

  /// Marks the counter as confirmed-current (called periodically by
  /// whatever is listening to the sensor).
  static StepState tracked(StepState s, DateTime now) =>
      rollover(s, now).copyWith(trackedAt: now.millisecondsSinceEpoch);

  // ── Alerts ──────────────────────────────────────────────────────────────

  static const _idleAfter = Duration(hours: 2);
  static const _idleMaxPerDay = 3;
  static const _idleFromHour = 9;
  static const _idleToHour = 21;
  static const _eveningFromHour = 20;
  static const _eveningToHour = 23;

  /// Which notifications are due, and the state with them marked as sent.
  ///
  /// [includeIdle] is false when the caller is the open app: telling someone
  /// who is looking at the app that they have not moved is pointless, and
  /// the app only knows about steps while it is open.
  static (StepState, List<StepAlert>) dueAlerts(
    StepState s,
    StepConfig cfg,
    DateTime now, {
    required bool includeIdle,
  }) {
    s = rollover(s, now);
    if (!cfg.alerts) return (s, const <StepAlert>[]);

    final day = s.day;
    final goal = cfg.goal;
    final alerts = <StepAlert>[];

    if (s.today >= goal) {
      if (s.goalDay != day) {
        alerts.add(StepAlert.goal(s.today, goal, cfg.lang));
        s = s.copyWith(goalDay: day, halfDay: day);
      }
    } else if (s.today >= goal ~/ 2 && s.halfDay != day) {
      alerts.add(StepAlert.half(s.today, goal, cfg.lang));
      s = s.copyWith(halfDay: day);
    }

    if (s.today < goal &&
        s.eveningDay != day &&
        now.hour >= _eveningFromHour &&
        now.hour < _eveningToHour) {
      alerts.add(StepAlert.evening(s.today, goal, cfg.lang));
      s = s.copyWith(eveningDay: day);
    }

    if (includeIdle && now.hour >= _idleFromHour && now.hour < _idleToHour) {
      final count = s.idleDay == day ? s.idleCount : 0;
      if (count < _idleMaxPerDay) {
        // Counted from the latest of: the last step, 9 am today, and the
        // last nudge — so the first nudge of a still morning is 11 am, and
        // two nudges are never closer than the window itself.
        final dayStart = DateTime(
          now.year,
          now.month,
          now.day,
          _idleFromHour,
        ).millisecondsSinceEpoch;
        final since = _latest(
          _latest(s.lastStepAt, dayStart),
          s.idleDay == day ? s.idleLastAt : null,
        )!;
        if (now.millisecondsSinceEpoch - since >= _idleAfter.inMilliseconds) {
          alerts.add(StepAlert.idle(cfg.lang));
          s = s.copyWith(
            idleDay: day,
            idleCount: count + 1,
            idleLastAt: now.millisecondsSinceEpoch,
          );
        }
      }
    }

    return (s, alerts);
  }

  static int? _latest(int? a, int? b) =>
      a == null ? b : (b == null ? a : (a > b ? a : b));

  // ── Text ────────────────────────────────────────────────────────────────

  /// 2574 → "2,574" (Latin digits, like every number in the app).
  static String grouped(int n) {
    final s = n.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return n < 0 ? '-$buf' : buf.toString();
  }

  /// The ongoing notification's two lines.
  static (String, String) liveText(int steps, int goal, String lang) {
    final ar = lang != 'en';
    final pct = goal > 0 ? (steps * 100 / goal).floor() : 0;
    final title = ar
        ? '${grouped(steps)} خطوة اليوم'
        : '${grouped(steps)} steps today';
    final String body;
    if (steps >= goal) {
      body = ar
          ? 'وصلت هدفك (${grouped(goal)}) — كل خطوة زيادة إضافة'
          : 'Goal reached (${grouped(goal)}) — every extra step counts';
    } else {
      body = ar
          ? '$pct% من هدف ${grouped(goal)} · باقي ${grouped(goal - steps)}'
          : '$pct% of ${grouped(goal)} · ${grouped(goal - steps)} to go';
    }
    return (title, body);
  }
}

enum StepAlertKind { half, goal, evening, idle }

class StepAlert {
  final StepAlertKind kind;
  final String title;
  final String body;

  const StepAlert(this.kind, this.title, this.body);

  /// One id per kind, so a repeat replaces the old banner instead of stacking.
  int get id => 74100 + kind.index;

  factory StepAlert.half(int steps, int goal, String lang) {
    final left = StepCore.grouped(goal - steps);
    return lang == 'en'
        ? StepAlert(
            StepAlertKind.half,
            'Halfway there',
            '${StepCore.grouped(steps)} of ${StepCore.grouped(goal)} steps — $left to go.',
          )
        : StepAlert(
            StepAlertKind.half,
            'وصلت نص الطريق',
            '${StepCore.grouped(steps)} من ${StepCore.grouped(goal)} خطوة — باقيلك $left، كمّل.',
          );
  }

  factory StepAlert.goal(int steps, int goal, String lang) => lang == 'en'
      ? StepAlert(
          StepAlertKind.goal,
          'Step goal reached!',
          '${StepCore.grouped(steps)} steps today. Nice work — anything more is a bonus.',
        )
      : StepAlert(
          StepAlertKind.goal,
          'وصلت هدفك اليوم!',
          '${StepCore.grouped(steps)} خطوة. شغل نظيف — أي خطوة زيادة هي إضافة.',
        );

  factory StepAlert.evening(int steps, int goal, String lang) {
    final left = goal - steps;
    // ~100 steps a minute at an easy walk.
    final minutes = (left / 100).ceil();
    return lang == 'en'
        ? StepAlert(
            StepAlertKind.evening,
            '${StepCore.grouped(left)} steps to your goal',
            'A ~$minutes-minute walk finishes today\'s ${StepCore.grouped(goal)}.',
          )
        : StepAlert(
            StepAlertKind.evening,
            'باقيلك ${StepCore.grouped(left)} خطوة',
            'مشوار حوالي $minutes دقيقة بيكمّل هدف اليوم (${StepCore.grouped(goal)}).',
          );
  }

  factory StepAlert.idle(String lang) => lang == 'en'
      ? const StepAlert(
          StepAlertKind.idle,
          'Time to move',
          'No steps for two hours. A 5-minute walk makes a difference.',
        )
      : const StepAlert(
          StepAlertKind.idle,
          'صرلك فترة قاعد',
          'ساعتين بدون ولا خطوة. قوم امشِ ٥ دقايق — بتفرق.',
        );
}
