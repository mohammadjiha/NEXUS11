part of '../smart_workout_home_screen.dart';

extension _WeekOverview on SmartWorkoutHomeScreen {
  /// The CURRENT CALENDAR WEEK across the top of the header, Saturday first.
  ///
  /// It used to be a rolling seven days starting today, which meant the row
  /// re-flowed every morning and never matched a week anyone recognises: on a
  /// Wednesday it read WED-THU-FRI-SAT-SUN-MON-TUE, with two different weeks
  /// side by side and no visible boundary between them.
  ///
  /// Now it is one week, Saturday through Friday, the way the calendar runs
  /// here. Today keeps its white highlight but no longer sits at the left
  /// edge; it moves across the row as the week passes, and the row rolls over
  /// to the next Saturday once Friday is done.
  ///
  /// Read-only. Selecting a day would mean introducing a "viewed day" separate
  /// from "today", and every card below is built around today.
  ///
  /// Each chip now reports what the day WAS — a session, or a day that passed
  /// without one — instead of what the plan said it should be.
  Widget _buildWeekStrip(BuildContext context, WeekPool week) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    const daysEn = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    const daysAr = ['اثن', 'ثلا', 'أرب', 'خمي', 'جمع', 'سبت', 'أحد'];

    // Every chip's state comes from the week pool, which derives it from the
    // sessions actually logged. The strip used to project the plan's 7-day
    // cycle forward and dot the days it EXPECTED to be training days — a
    // prediction, shown as if it were fact, that stayed wrong all week once
    // the player trained on any other day.
    return SizedBox(
      height: 9.h,
      child: Row(
        children: List.generate(7, (offset) {
          final day = week.days[offset];
          final date = day.date;
          final isToday = day.outcome == DayOutcome.today;
          final isPast = day.outcome == DayOutcome.done ||
              day.outcome == DayOutcome.rest;

          return Expanded(
            child: Container(
              margin: EdgeInsets.symmetric(horizontal: 0.6.w),
              decoration: BoxDecoration(
                // Today is the indigo chip, as on the home screen's week strip.
                color: isToday
                    ? Hp.orange
                    : Colors.white.withValues(alpha: isPast ? 0.05 : 0.10),
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    isAr
                        ? daysAr[date.weekday - 1]
                        : daysEn[date.weekday - 1],
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w700,
                      color: isToday
                          ? Colors.white.withValues(alpha: 0.8)
                          : Colors.white.withValues(alpha: isPast ? 0.45 : 0.75),
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    '${date.day}',
                    // Same strut treatment as the wizard's day tiles: Tajawal
                    // ships no Latin digits, so the numeral comes from a
                    // fallback face whose descent would otherwise push it high.
                    strutStyle: StrutStyle(
                      fontSize: 15.sp,
                      height: 1.0,
                      leading: 0,
                      forceStrutHeight: true,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                      leadingDistribution: TextLeadingDistribution.even,
                      color: isToday
                          ? Colors.white
                          : Colors.white.withValues(alpha: isPast ? 0.5 : 1),
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  // What the day turned out to be, not what was planned for
                  // it. A filled dot is a session that happened; a hollow
                  // ring is a day that passed without one. Both occupy the
                  // same box so the numerals stay on one baseline.
                  SizedBox(
                    height: 1.6.w,
                    child: switch (day.outcome) {
                      DayOutcome.done => Container(
                          width: 1.6.w,
                          height: 1.6.w,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            // Green for a session done, as on home.
                            color: isToday ? Colors.white : Hp.good,
                          ),
                        ),
                      DayOutcome.rest => Container(
                          width: 1.6.w,
                          height: 1.6.w,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.35),
                              width: 0.6,
                            ),
                          ),
                        ),
                      // Today before training, and days still to come, are
                      // undecided — nothing to show yet.
                      DayOutcome.today || DayOutcome.upcoming =>
                        const SizedBox.shrink(),
                    },
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  /// «تمرّنت 2 من 4 هالأسبوع» and a segment per workout, on the header —
  /// the week's score at a glance, above the days it happened on.
  Widget _buildWeekProgress(BuildContext context, WidgetRef ref) {
    final total = ref.watch(weekRoutinesProvider).length;
    if (total == 0) return SizedBox(height: 0.6.h);
    final left = ref.watch(remainingRoutinesProvider).length;
    final doneCount = (total - left).clamp(0, total);
    return Padding(
      padding: EdgeInsets.only(top: 2.h),
      child: Row(
        children: [
          Text(
            L.t('Trained $doneCount of $total this week',
                'تمرّنت $doneCount من $total هالأسبوع'),
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Row(
              children: [
                for (int i = 0; i < total; i++) ...[
                  Expanded(
                    child: Container(
                      height: 0.7.h,
                      decoration: BoxDecoration(
                        color: i < doneCount
                            ? Hp.good
                            : Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  if (i < total - 1) SizedBox(width: 1.w),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCoachSessionBanner(BuildContext context, CoachSession session) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final timeStr = DateFormat('EEE, MMM d · h:mm a').format(session.sessionAt);
    return Container(
      margin: EdgeInsetsDirectional.only(start: 4.4.w, end: 4.4.w, bottom: 2.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Hp.ink,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(3.w),
            ),
            child: AppGlyph(PhosphorIconsDuotone.alarm, color: Colors.white, size: 18.sp),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr ? 'جلستك مع الكوتش' : 'Your coach session',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 0.3.h),
                Text(
                  timeStr,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The week's remaining workouts, for the player to choose from.
  ///
  /// WHY A CHOICE AND NOT A SCHEDULE
  /// ───────────────────────────────
  /// This card used to name one workout — the one the plan pinned to today's
  /// weekday — and offer Start. If the player wanted to train something else,
  /// their only route was the day-swap sheet: reschedule the calendar in order
  /// to change their mind about one session.
  ///
  /// Now the week is a pool. Whatever is left is offered, the player picks,
  /// and the day takes its name from what they actually did.
  Widget _buildPickWorkoutCard(
    BuildContext context,
    WidgetRef ref,
    List<RoutineModel> remaining,
    int recoveryScore, {
    required bool fromCoach,
  }) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    // Only one left: no point making someone choose from a list of one.
    if (remaining.length == 1) {
      return _buildTodayCard(
        context, ref, remaining.first, recoveryScore, fromCoach: fromCoach);
    }

    // The week's workouts as cards to swipe through — what is left first,
    // the first one suggested for today, and the ones already trained this
    // week at the end, greyed with a tick.
    //
    // This used to be a «شو بدك تلعب اليوم؟» card listing the same workouts
    // that «باقي هالأسبوع» listed again under it. Each card now carries what
    // both did: start it, see its exercises, set its reminder.
    final week = ref.watch(weekPoolProvider);
    final all = ref.watch(weekRoutinesProvider);
    final done = List<RoutineModel>.from(all);
    for (final r in remaining) {
      final i = done.indexWhere((d) => d.id == r.id);
      if (i >= 0) done.removeAt(i);
    }
    final reminders = ref.watch(workoutSlotRemindersProvider);
    final openDays = week.days
        .where((d) =>
            d.outcome == DayOutcome.upcoming ||
            (d.outcome == DayOutcome.today && !week.trainedToday))
        .map((d) => d.date)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkoutSectionLabel(
          isAr ? 'تمارين هالأسبوع' : "This week's workouts",
          trailing: fromCoach
              ? (isAr ? 'خطة مدرّبك' : "Your coach's plan")
              : (isAr
                  ? 'باقي ${remaining.length} · ${openDays.length} أيام'
                  : '${remaining.length} left · ${openDays.length} days'),
        ),
        WeekCardsCarousel(
          cardWidth: 76.w,
          cards: [
            for (int i = 0; i < remaining.length; i++)
              _weekWorkoutCard(
                context,
                ref,
                remaining[i],
                suggested: i == 0,
                recoveryScore: i == 0 ? recoveryScore : null,
                fromCoach: fromCoach,
                reminder: reminders[remaining[i].id],
                openDays: openDays,
              ),
            for (final r in done)
              _weekWorkoutCard(context, ref, r,
                  done: true, fromCoach: fromCoach),
          ],
        ),
      ],
    );
  }

  /// Whether today's slot shows the week's cards (_buildPickWorkoutCard with
  /// two or more left) — the same tests the today slot makes, in its order.
  bool _weekCardsShown(WidgetRef ref, bool fromCoach) {
    final routines = ref.watch(msRoutinesProvider).asData?.value;
    if (routines == null || routines.isEmpty) return false;
    final history = ref.watch(workoutHistoryProvider);
    final last = history.isEmpty ? null : history.first.timestamp?.toLocal();
    final now = DateTime.now();
    if (last != null &&
        last.year == now.year &&
        last.month == now.month &&
        last.day == now.day) {
      return false;
    }
    if (!fromCoach &&
        ref.watch(splitSetupDataProvider).value?.splitType == 'custom') {
      return false;
    }
    if (ref.watch(weekPoolProvider).trainedToday) return false;
    return ref.watch(remainingRoutinesProvider).length >= 2;
  }
}
