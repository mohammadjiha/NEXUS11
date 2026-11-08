part of '../smart_workout_home_screen.dart';

extension _HistoryAndUpcoming on SmartWorkoutHomeScreen {
  Widget _buildHistoryStrip(WidgetRef ref, BuildContext context) {
    final history = ref.watch(workoutHistoryProvider);

    final now = DateTime.now();
    final offsetFromSaturday = (now.weekday + 1) % 7;
    final startOfWeek = now.subtract(Duration(days: offsetFromSaturday));
    final startOfWeekDate = DateTime(
      startOfWeek.year,
      startOfWeek.month,
      startOfWeek.day,
    );

    // This list belongs to the plan the player is following, and only to it.
    //
    // It used to show every session in the week regardless of where the
    // workout came from, so a player on their own plan read a list of their
    // coach's workouts under a pool that had never contained them. The
    // "today" card above solved the same mix by labelling it; here the player
    // asked for the plans to be kept apart, so the list is filtered instead.
    //
    // A day trained on the OTHER plan therefore shows no row at all. It is
    // not added to restDays either — those come from weekPoolProvider, which
    // still counts every session, so a day you trained is never described as
    // rest. The day is simply absent: nothing from THIS plan happened on it.
    final followingCoach =
        (ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs())
            .isCoach;

    final List<CompletedSession> filteredHistory = [];
    for (final item in history) {
      if (item.timestamp == null) continue;
      if (item.isFromCoach != followingCoach) continue;

      final sDate = item.timestamp!;
      final sDay = DateTime(sDate.year, sDate.month, sDate.day);
      if (sDay.isBefore(startOfWeekDate)) continue;

      // Every session, not one per routine name.
      //
      // This used to keep the first session of each name and drop the rest,
      // which answered "which workouts did you touch this week" — but the
      // heading says RECENT SESSIONS, and the rows carry a finish time each.
      // Training Upper Body on Saturday and again on Tuesday is two sessions,
      // and hiding the second told a player who had trained that they had
      // not. A pool can hold the same workout twice on purpose, so this is
      // not even unusual.
      filteredHistory.add(item);
    }

    // Sessions only, newest first, side by side. Rest days used to get a row
    // each between them — four «راحة» rows on a quiet week, pushing the real
    // sessions down — and the header's week strip already marks them.
    final entries = filteredHistory
      ..sort((a, b) => b.timestamp!.compareTo(a.timestamp!));

    final header = Padding(
      padding: EdgeInsetsDirectional.only(end: 2.w),
      child: Row(
        children: [
          Expanded(child: _sectionHeader(context, 'recent_sessions'.tr(context))),
          TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const WorkoutLogScreen()),
            ),
            style: TextButton.styleFrom(foregroundColor: Hp.blueText),
            child: Text(
              L.t('Full log', 'السجل الكامل'),
              style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (entries.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.4.w),
            child: Text(
              'no_recent_sessions'.tr(context),
              style: TextStyle(fontSize: 13.sp, color: Hp.muted),
            ),
          ),
        ],
      );
    }

    final locale = Localizations.localeOf(context).languageCode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(4.4.w, 0.6.h, 4.4.w, 1.6.h),
          child: Row(
            children: [
              for (final item in entries)
                Container(
                  width: 40.w,
                  margin: EdgeInsetsDirectional.only(end: 2.6.w),
                  padding: EdgeInsets.all(3.6.w),
                  decoration: Hp.card,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          AppGlyph(PhosphorIconsDuotone.checkCircle,
                              size: 14.sp, color: Hp.good),
                          SizedBox(width: 1.4.w),
                          Expanded(
                            child: Text(
                              // Viewer-locale day label from the timestamp,
                              // and the time it was finished.
                              '${item.localDayLabel(locale)} · ${DateFormat('HH:mm').format(item.timestamp!.toLocal())}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w700,
                                color: Hp.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 0.8.h),
                      Text(
                        item.routineName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                      SizedBox(height: 0.2.h),
                      Text(
                        '${item.completedSets} ${'sets'.tr(context).toLowerCase()} · ${item.durationMinutes} ${'min'.tr(context)}',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: Hp.goodText,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// What is still left to train this week.
  ///
  /// WHY THERE ARE NO DATES HERE ANY MORE
  /// ────────────────────────────────────
  /// This used to project the plan onto tomorrow, the day after, and so on to
  /// Friday, and label each one with a weekday — a schedule the player had not
  /// agreed to and could not keep. Worse, the dates were generated from the
  /// plan's cycle rather than from anything real, so a row could read "WED 19"
  /// on a Tuesday the 22nd: a session in the future, dated in the past.
  ///
  /// A pool has no dates. These are the workouts left; the player does them
  /// when they come in. Each one is tappable and starts immediately, so this
  /// doubles as a second way into any of them.
  /// On the backup week: a line saying so, and the way back to the usual
  /// plan. Otherwise, with more workouts left than days: the offer to fold
  /// them into the days there are — and a quieter "busy week?" any time.
  Widget _buildBackupWeekRow(
    BuildContext context,
    WidgetRef ref,
    List<RoutineModel> remaining,
    List<DateTime> openDays,
  ) {
    final backup = ref.watch(backupWeekProvider);
    if (backup != null) {
      return Container(
        margin: EdgeInsets.fromLTRB(4.4.w, 0, 4.4.w, 1.2.h),
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.2.h),
        decoration: BoxDecoration(
          color: Hp.blueBg,
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Row(
          children: [
            AppGlyph(PhosphorIconsDuotone.calendarBlank, color: Hp.blueText, size: 17.sp),
            SizedBox(width: 2.5.w),
            Expanded(
              child: Text(
                L.t('Backup week — ${backup.sessions.length} merged sessions',
                    'جدول احتياطي — ${backup.sessions.length} حصص مدموجة'),
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.blueText,
                ),
              ),
            ),
            TextButton(
              onPressed: () => ref
                  .read(splitSetupDataProvider.notifier)
                  .setBackupWeek(const {}),
              child: Text(
                L.t('Usual plan', 'رجّع الأساسي'),
                style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      );
    }
    if (remaining.length < 2 || openDays.isEmpty) return const SizedBox.shrink();
    void open() => openBackupWeek(
          context,
          remaining: remaining,
          openDays: openDays,
        );
    if (remaining.length > openDays.length) {
      return Container(
        margin: EdgeInsets.fromLTRB(4.4.w, 0, 4.4.w, 1.2.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: Hp.orangeBg,
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              L.t('Not enough days for them all',
                  'ما في أيام كفاية لكلهم'),
              style: TextStyle(
                fontSize: 14.5.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 0.4.h),
            Text(
              L.t(
                '${remaining.length} workouts, ${openDays.length} days. We fold the key exercises into the days you have — never two sessions a day.',
                '${remaining.length} تمارين و${openDays.length} أيام. بنجمع أهم التمارين بالأيام اللي عندك — بدون حصتين بيوم.',
              ),
              style: TextStyle(fontSize: 12.5.sp, color: Hp.inkSoft, height: 1.4),
            ),
            SizedBox(height: 1.h),
            FilledButton(
              onPressed: open,
              style: FilledButton.styleFrom(backgroundColor: Hp.orange),
              child: Text(
                L.t('Make a backup week', 'رتّبلي جدول احتياطي'),
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.onOrange,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: 2.w, bottom: 0.4.h),
        child: TextButton.icon(
          onPressed: open,
          icon: AppGlyph(PhosphorIconsDuotone.calendarX, size: 15.sp),
          label: Text(
            L.t('Busy week? Make a backup', 'أسبوع مشغول؟ رتّب جدول احتياطي'),
            style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800),
          ),
          style: TextButton.styleFrom(foregroundColor: Hp.orangeText),
        ),
      ),
    );
  }

  Widget _buildUpcomingStrip(WidgetRef ref, BuildContext context) {
    final fromCoachPlan =
        ref.watch(planSourceProvider).asData?.value.isCoach ?? false;
    // The week's cards above already list these workouts, each with its
    // start and its reminder; here only the backup-week offer is left.
    final cardsAbove = _weekCardsShown(ref, fromCoachPlan);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final remaining = ref.watch(remainingRoutinesProvider);
    final week = ref.watch(weekPoolProvider);
    final fromCoach =
        ref.watch(planSourceProvider).asData?.value.isCoach ?? false;

    final reminders = ref.watch(workoutSlotRemindersProvider);

    // Retire reminders the week has overtaken: a workout already done, or
    // any reminder on a day that already has its one session. Checked
    // synchronously so the post-frame clean-up only runs when there is
    // something to clean — it changes state, and the rebuild then finds
    // nothing left and stops.
    final trainedDays = [
      for (final d in week.days)
        if (d.outcome == DayOutcome.done ||
            (d.outcome == DayOutcome.today && week.trainedToday))
          d.date,
    ];
    final remindersNotifier = ref.read(workoutSlotRemindersProvider.notifier);
    final stale = remindersNotifier.staleIds(
      remainingIds: {for (final r in remaining) r.id},
      trainedDays: trainedDays,
    );
    if (stale.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => remindersNotifier.clearAll(stale),
      );
    }

    if (remaining.isEmpty) return const SizedBox.shrink();

    // Days still available to train in, today included when it is unused.
    final openDays = week.days
        .where((d) =>
            d.outcome == DayOutcome.upcoming ||
            (d.outcome == DayOutcome.today && !week.trainedToday))
        .map((d) => d.date)
        .toList();
    final daysLeft = openDays.length;

    if (cardsAbove) {
      return fromCoach
          ? const SizedBox.shrink()
          : _buildBackupWeekRow(context, ref, remaining, openDays);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          context,
          isAr ? 'باقي هالأسبوع' : 'LEFT THIS WEEK',
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(start: 4.4.w, bottom: 1.h),
          child: Text(
            // The two numbers that actually matter: how much is left, and how
            // much room is left to do it in.
            week.trainedToday
                ? (isAr
                    ? '${remaining.length} تمارين · بتقدر تلعبهم بكرة'
                    : '${remaining.length} workouts · available tomorrow')
                : (isAr
                    ? '${remaining.length} تمارين · $daysLeft أيام متبقية'
                    : '${remaining.length} workouts · $daysLeft days left'),
            style: TextStyle(
              fontSize: 12.sp,
              color: Hp.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        // «الجدول الاحتياطي» — the own plan in a busy week.
        if (!fromCoach) _buildBackupWeekRow(context, ref, remaining, openDays),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: 4.4.w),
          itemCount: remaining.length,
          itemBuilder: (context, i) {
            final r = remaining[i];
            final sets = r.exercises.fold<int>(0, (sum, e) => sum + e.sets);
            final at = reminders[r.id];
            return _timelineRow(
              context: context,
              // The reminder the player set for this workout — the day and
              // the hour — or a prompt to set one.
              // Missed (time passed, day not trained) stays on the row for
              // the rest of that day, then the row resets to "set a time".
              time: at == null
                  ? L.t('Set time', 'حدّد موعد')
                  : at.isBefore(DateTime.now())
                  ? '${L.t('Missed', 'فاتك')}\n${SmartWorkoutHomeScreen._hhmm(at)}'
                  : '${SmartWorkoutHomeScreen._dayShort(at, isAr)}\n${SmartWorkoutHomeScreen._hhmm(at)}',
              subLabel: '',
              onTimeTap: openDays.isEmpty
                  ? null
                  : () => _pickSlotReminder(context, ref, r, openDays, at),
              icon: PhosphorIconsDuotone.barbell,
              title: r.routineName,
              chips: [
                isAr ? '${r.exercises.length} تمارين' : '${r.exercises.length} exercises',
                isAr ? '$sets جولة' : '$sets sets',
              ],
              isLast: i == remaining.length - 1,
              // One workout a day — and this list is the OTHER way into one.
              //
              // The card above already refuses a second session once the day
              // has one, but these rows start a session too, so the limit was
              // enforced at the front door and left open at the back: finish
              // a workout, scroll down, tap another, and the day ends with
              // two. Both entry points ask the same question now.
              onTap: week.trainedToday
                  ? null
                  : () {
                      if (!fromCoach && !autoPlanMayStart(context, ref)) {
                        return;
                      }
                      runIfSubscriptionActive(ref, context, () {
                        context.push(
                          '/active-session',
                          extra: {
                            'routine': r,
                            'source': fromCoach ? 'coach' : 'self',
                          },
                        );
                      });
                    },
            );
          },
        ),
        SizedBox(height: 2.h),
      ],
    );
  }

  // ── Per-workout reminders ───────────────────────────────────────────────────
}
