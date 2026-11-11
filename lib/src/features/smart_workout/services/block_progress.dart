import 'workout_plan_engine.dart';

/// When a training block moves on, by what was trained rather than by the
/// calendar alone.
///
/// The policy, week by week (only the building weeks, 1–4 of 5):
///  • a week counts when at least half of its planned sessions were done
///    (2 of 4, 2 of 3, 1 of 2);
///  • the week just ended counts → the block carries on: the next training
///    week;
///  • it doesn't → the block is EXTENDED by a week: the same training week
///    again, nothing added on top. Missed sessions are never made up — no
///    catch-up volume;
///  • at most [kMaxBlockExtensions] extensions per block; after that the
///    block carries on by the calendar, so it can't stretch forever;
///  • two weeks or more with nothing at all is a break, not a short week:
///    the comeback rules start a new, lighter block (training_conditions.dart),
///    which shortens this one;
///  • the lighter week (5 of 5) is never repeated: missing it just starts
///    the next block.
/// Every extension is written to the plan log with its reason
/// (SplitSetupData.planChanges).
const kMaxBlockExtensions = 2;

enum BlockAction {
  /// Nothing to do: the block carries on (or this week was already looked
  /// at).
  none,

  /// The week just ended didn't count: the same training week again.
  extend,
}

class BlockStep {
  const BlockStep({
    required this.action,
    required this.block,
    required this.trainingWeek,
    required this.calendarWeek,
    required this.weekStart,
    this.lastWeekDone = 0,
    this.lastWeekPlanned = 0,
    this.atCap = false,
  });

  final BlockAction action;

  /// The block (0 = the first).
  final int block;

  /// Where training stands in the block (1–5), after this step.
  final int trainingWeek;

  /// Weeks since the block began on the calendar (1-based), after this step
  /// — ahead of [trainingWeek] by the extensions.
  final int calendarWeek;

  /// The start of the current calendar week of the block: the week this step
  /// looked from (so the same week is never looked at twice).
  final DateTime weekStart;

  /// The week just ended: sessions done and planned.
  final int lastWeekDone;
  final int lastWeekPlanned;

  /// The week didn't count but the block has been extended as much as it
  /// may.
  final bool atCap;

  /// The reason, for the plan log and the card.
  String reason({required bool ar}) => switch (action) {
    BlockAction.extend =>
      ar
          ? 'مدّدنا الدورة أسبوع: الأسبوع الماضي $lastWeekDone من $lastWeekPlanned حصص، فبنعيد أسبوع التمرين $trainingWeek بدل ما نكمّل. ما في حصص تعويض.'
          : 'Block extended by a week: last week was $lastWeekDone of $lastWeekPlanned sessions, so training week $trainingWeek repeats. No sessions are made up.',
    BlockAction.none =>
      atCap
          ? (ar
                ? 'الأسبوع الماضي $lastWeekDone من $lastWeekPlanned حصص، والدورة انمدّت أسبوعين قبل: بتكمّل حسب التقويم.'
                : 'Last week was $lastWeekDone of $lastWeekPlanned sessions, and the block was already extended twice: it carries on by the calendar.')
          : '',
  };
}

/// The sessions a week must have to count.
int sessionsToCount(int planned) => planned <= 0 ? 0 : (planned + 1) ~/ 2;

/// Looks at the week just ended in the block that runs from [anchor] (the
/// training block's start, SplitSetupData.blockAnchor) and says whether the
/// block carries on or is extended. [perWeek] sessions are planned a week;
/// [sessions] are when sessions were logged; [extensions] is how many times
/// this block was already extended; [checkedWeek] the week start a previous
/// step looked from (that week is not looked at again).
BlockStep blockStepOf({
  required DateTime? anchor,
  required DateTime now,
  required int perWeek,
  required Iterable<DateTime> sessions,
  int extensions = 0,
  DateTime? checkedWeek,
}) {
  final pos = WorkoutPlanEngine.blockOf(anchor, now);
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  final a = anchor == null ? day(now) : day(anchor);
  final weekStart = a.add(
    Duration(days: (pos.block * WorkoutPlanEngine.blockWeeks + pos.week) * 7),
  );
  BlockStep keep({int done = 0, bool atCap = false}) => BlockStep(
    action: BlockAction.none,
    block: pos.block,
    trainingWeek: pos.week + 1,
    calendarWeek: pos.week + 1 + extensions,
    weekStart: weekStart,
    lastWeekDone: done,
    lastWeekPlanned: perWeek,
    atCap: atCap,
  );
  // The first week of a block has no week before it in this block; the
  // lighter week just ended starts a new block as usual.
  if (anchor == null || pos.week == 0 || perWeek <= 0) return keep();
  if (checkedWeek != null && !day(checkedWeek).isBefore(weekStart)) {
    return keep();
  }
  final lastStart = weekStart.subtract(const Duration(days: 7));
  final done = {
    for (final t in sessions)
      if (!t.isBefore(lastStart) && t.isBefore(weekStart)) day(t),
  }.length;
  if (done >= sessionsToCount(perWeek)) return keep(done: done);
  if (extensions >= kMaxBlockExtensions) return keep(done: done, atCap: true);
  return BlockStep(
    action: BlockAction.extend,
    block: pos.block,
    // The week just ended, again.
    trainingWeek: pos.week,
    calendarWeek: pos.week + 1 + extensions,
    weekStart: weekStart,
    lastWeekDone: done,
    lastWeekPlanned: perWeek,
  );
}
