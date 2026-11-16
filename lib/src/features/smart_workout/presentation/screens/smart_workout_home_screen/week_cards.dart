part of '../smart_workout_home_screen.dart';

extension _WeekCards on SmartWorkoutHomeScreen {
  /// One workout of the week in the carousel: its name, its first
  /// exercises, and start. [done] greys it with a tick and no start.
  Widget _weekWorkoutCard(
    BuildContext context,
    WidgetRef ref,
    RoutineModel r, {
    bool suggested = false,
    bool done = false,
    int? recoveryScore,
    required bool fromCoach,
    DateTime? reminder,
    List<DateTime> openDays = const [],
  }) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final sets = r.exercises.fold<int>(0, (sum, e) => sum + e.sets);
    final minutes = sets * 3; // ~3 min a set with rest, as the today card.
    void start() {
      if (!fromCoach && !autoPlanMayStart(context, ref)) return;
      runIfSubscriptionActive(ref, context, () {
        context.push(
          '/active-session',
          extra: {'routine': r, 'source': fromCoach ? 'coach' : 'self'},
        );
      });
    }

    Widget pill(String text, Color fg, Color bg) => Container(
          padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.4.h),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w900,
              color: fg,
            ),
          ),
        );

    Widget circle(DuoIcon icon, VoidCallback? onTap, {String? label}) =>
        Pressable(
          onTap: onTap,
          child: Container(
            width: 12.w,
            height: 12.w,
            decoration: const BoxDecoration(
              color: Hp.fill,
              shape: BoxShape.circle,
            ),
            child: label == null
                ? AppGlyph(icon, color: Hp.inkSoft, size: 16.sp)
                : Center(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.orangeText,
                        height: 1.1,
                      ),
                    ),
                  ),
          ),
        );

    final missed = reminder != null && reminder.isBefore(DateTime.now());

    return Pressable(
      onTap: () => _showRoutineDetails(context, r),
      child: Container(
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: done ? Hp.ground : Colors.white,
          borderRadius: BorderRadius.circular(5.5.w),
          border: Border.all(
            color: suggested ? Hp.orange : Hp.line,
            width: suggested ? 2 : 1,
          ),
          boxShadow: done ? null : Hp.cardShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (suggested)
                  pill(isAr ? 'مقترح اليوم' : 'Suggested today', Hp.onOrange,
                      Hp.orange)
                else if (done)
                  pill(isAr ? '✓ خلصته' : '✓ Done', Hp.goodText, Hp.goodBg),
                const Spacer(),
                if (recoveryScore != null)
                  Text(
                    isAr ? 'تعافي $recoveryScore%' : '$recoveryScore% recovered',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.good,
                    ),
                  ),
              ],
            ),
            SizedBox(height: 1.2.h),
            Text(
              r.routineName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 19.sp,
                fontWeight: FontWeight.w900,
                color: done ? Hp.muted : Hp.ink,
                letterSpacing: -0.3,
              ),
            ),
            SizedBox(height: 0.3.h),
            Text(
              isAr
                  ? '${r.exercises.length} تمارين · $sets جولة · ~$minutes د'
                  : '${r.exercises.length} exercises · $sets sets · ~$minutes min',
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
                color: Hp.muted,
              ),
            ),
            if (!done) ...[
              SizedBox(height: 1.4.h),
              for (final ex in r.exercises.take(3))
                Padding(
                  padding: EdgeInsets.only(bottom: 0.8.h),
                  child: Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Hp.orange,
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: 2.4.w),
                      Expanded(
                        child: Text(
                          ex.shownName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w700,
                            color: Hp.ink,
                          ),
                        ),
                      ),
                      Text(
                        '${ex.sets}×${ex.reps}',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                          color: Hp.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              if (r.exercises.length > 3)
                Text(
                  '+${r.exercises.length - 3} ${'more_exercises'.tr(context)}',
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.orangeText,
                  ),
                ),
            ],
            const Spacer(),
            SizedBox(height: 1.6.h),
            if (done)
              Container(
                height: 12.w,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  isAr ? 'شوف تمارينه' : 'See its exercises',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.inkSoft,
                  ),
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: Pressable(
                      onTap: start,
                      child: Container(
                        height: 12.w,
                        decoration: BoxDecoration(
                          color: Hp.orange,
                          borderRadius: BorderRadius.circular(99),
                          boxShadow: Hp.orangeShadow,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AppGlyph(PhosphorIconsDuotone.play,
                                color: Hp.onOrange, size: 18.sp),
                            SizedBox(width: 1.4.w),
                            Text(
                              'start_workout'.tr(context),
                              style: TextStyle(
                                fontSize: 15.5.sp,
                                fontWeight: FontWeight.w900,
                                // White on indigo: 6.3:1.
                                color: Hp.onOrange,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // The reminder that «باقي هالأسبوع» used to set per row.
                  ...[
                    SizedBox(width: 2.w),
                    circle(
                      PhosphorIconsDuotone.alarm,
                      openDays.isEmpty
                          ? null
                          : () => _pickSlotReminder(
                              context, ref, r, openDays, reminder),
                      label: reminder == null
                          ? null
                          : missed
                          ? L.t('Missed', 'فاتك')
                          : '${SmartWorkoutHomeScreen._dayShort(reminder, isAr)}\n${SmartWorkoutHomeScreen._hhmm(reminder)}',
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// Shown once a session has been logged today.
  ///
  /// One workout a day, so the remaining ones are not offered again until
  /// tomorrow — but the count stays visible, because "3 left, 4 days to go"
  /// is the number the player is actually managing.
  Widget _buildDoneForTodayCard(
    BuildContext context,
    WidgetRef ref,
    int remainingCount,
  ) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return _todayShell(
      context: context,
      tag: isAr ? 'تمّ' : 'DONE',
      tagColor: Hp.goodText,
      icon: PhosphorIconsDuotone.checkCircle,
      image: AppIcons.workoutDone,
      iconColor: Hp.good,
      title: isAr ? 'خلصت تمرين اليوم' : "Today's workout is done",
      subtitle: remainingCount == 0
          ? (isAr
              ? 'خلصت كل تمارين الأسبوع'
              : "You've finished every workout this week")
          : (isAr
              ? 'باقي $remainingCount هالأسبوع'
              : '$remainingCount left this week'),
    );
  }
}
