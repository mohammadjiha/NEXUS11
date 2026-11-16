part of '../smart_workout_home_screen.dart';

extension _TodayCard on SmartWorkoutHomeScreen {
  Widget _buildTodayCard(
    BuildContext context,
    WidgetRef ref,
    RoutineModel routine,
    int recoveryScore, {
    bool fromCoach = false,
  }) {
    int totalSets = routine.exercises.fold(0, (sum, ex) => sum + ex.sets);
    int estTime = totalSets * 3; // Approx 3 mins per set including rest
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final lockedByCoach =
        ref.watch(planSourceProvider).asData?.value.lockedByCoach ?? false;
    final canEditRoutine = !fromCoach || !lockedByCoach;

    return _todayShell(
      context: context,
      tag: fromCoach
          ? (isArabic ? 'خطة مدرّبك' : "YOUR COACH'S PLAN")
          : 'today_ai_coach_plan'.tr(context),
      icon: PhosphorIconsDuotone.barbell,
      image: AppIcons.workoutToday,
      iconColor: Hp.orangeText,
      title: routine.routineName,
      subtitle: routine.description,
      extra: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 2.h),

          // ── Stats ────────────────────────────────────────────────────────
          // Four figures on one light row instead of the old black slab. Same
          // numbers, same order.
          Container(
            padding: EdgeInsets.symmetric(vertical: 1.6.h, horizontal: 2.w),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildStat(
                  routine.exercises.length.toString(),
                  'exercises'.tr(context),
                ),
                _buildStat(
                  '$estTime ${'min'.tr(context)}',
                  'est_time'.tr(context),
                ),
                _buildStat('~480', 'calories'.tr(context)),
                _buildStat(totalSets.toString(), 'sets'.tr(context)),
              ],
            ),
          ),
          SizedBox(height: 1.6.h),

          // ── Recovery + muscle group ──────────────────────────────────────
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 1.2.h,
                  ),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '$recoveryScore%',
                        style: TextStyle(
                          fontSize: 17.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.good,
                        ),
                      ),
                      SizedBox(width: 2.w),
                      Expanded(
                        child: Text(
                          'recovery'.tr(context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w700,
                            color: Hp.muted,
                          ),
                        ),
                      ),
                      SizedBox(width: 2.w),
                      // The bar the old badge carried, kept — a bare percentage
                      // reads as a score, the bar says how full it is.
                      Container(
                        width: 10.w,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Hp.line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          width: (recoveryScore / 100) * 10.w,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Hp.good,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 3.4.w,
                  vertical: 1.2.h,
                ),
                decoration: BoxDecoration(
                  color: Hp.orange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(3.5.w),
                ),
                child: Text(
                  routine.category,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.orangeText,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.6.h),

          // ── First exercise + "N more" ────────────────────────────────────
          ...routine.exercises
              .take(1)
              .map(
                (ex) => Padding(
                  padding: EdgeInsets.only(bottom: 1.2.h),
                  child: Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Hp.good,
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: 2.5.w),
                      Expanded(
                        child: Text(
                          ex.shownName,
                          style: TextStyle(
                            fontSize: 14.5.sp,
                            fontWeight: FontWeight.w700,
                            color: Hp.ink,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        '${ex.note == 'rehab' ? L.t('Rehab · ', 'تأهيل · ') : ''}${ex.sets}${'sets_label'.tr(context)} × ${ex.reps}',
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w600,
                          color: Hp.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          if (routine.exercises.length > 1)
            Pressable(
              onTap: () => _showRoutineDetails(context, routine),
              child: Padding(
                padding: EdgeInsets.only(bottom: 1.4.h),
                child: Text(
                  '+${routine.exercises.length - 1} ${'more_exercises'.tr(context)}',
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    color: Hp.orangeText,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),

          // ── Actions ──────────────────────────────────────────────────────
          Row(
            children: [
              Expanded(
                child: Pressable(
                  onTap: () {
                    if (!fromCoach && !autoPlanMayStart(context, ref)) return;
                    runIfSubscriptionActive(ref, context, () {
                      context.push(
                        '/active-session',
                        extra: {
                          'routine': routine,
                          'source': fromCoach ? 'coach' : 'self',
                        },
                      );
                    });
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.8.h),
                    decoration: BoxDecoration(
                      color: Hp.orange,
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: Hp.orangeShadow,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.play,
                          color: Hp.onOrange,
                          size: 18.sp,
                        ),
                        SizedBox(width: 2.w),
                        Text(
                          'start_workout'.tr(context),
                          style: TextStyle(
                            fontSize: 17.5.sp,
                            fontWeight: FontWeight.w900,
                            // White on indigo: 6.3:1.
                            color: Hp.onOrange,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Editing the WORKOUT is what a coach lock forbids.
              //
              // Moving the workout to another DAY is not editing it — the
              // exercises, sets and reps stay exactly as the coach wrote them;
              // only which day the player does them on changes. A lock that
              // also froze the calendar meant a player who could not train
              // Wednesday had no option but to miss the session entirely,
              // which serves nobody: the coach loses the workout, not just
              // the day.
              //
              // So the pencil (full editor) still obeys the lock, and a
              // dedicated swap button takes its place when locked.
              SizedBox(width: 2.w),
              Pressable(
                // Only the editor now. The fallback used to open the
                // scheduler when a coach had locked editing — a way to move
                // the day when you could not change the workout. With no
                // timetable there is nothing to move, so a locked plan is
                // simply not editable.
                onTap: canEditRoutine
                    ? () => RoutineEditBottomSheet.show(context, ref, routine)
                    : null,
                child: Container(
                  width: 13.w,
                  height: 13.w,
                  decoration: const BoxDecoration(
                    color: Hp.fill,
                    shape: BoxShape.circle,
                  ),
                  child: AppGlyph(
                    canEditRoutine
                        ? PhosphorIconsDuotone.pencilSimple
                        : PhosphorIconsDuotone.arrowsLeftRight,
                    color: Hp.inkSoft,
                    size: 16.sp,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStat(String val, String lbl) {
    return Column(
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 17.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
          ),
        ),
        SizedBox(height: 0.3.h),
        Text(
          lbl,
          style: TextStyle(
            fontSize: 11.5.sp,
            fontWeight: FontWeight.w700,
            color: Hp.muted,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  Widget _buildCustomDayCard(BuildContext context, List<String> dayMuscles) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final label = dayMuscles.isEmpty
        ? (isArabic ? 'يوم تمرين' : 'Workout')
        : dayMuscles.join(' + ');
    return Pressable(
      onTap: () => context.push('/quick-log', extra: dayMuscles),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.4.w),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.2.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.w),
          border: Border.all(
            color: Hp.line,
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 11.w,
              height: 11.w,
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(2.5.w),
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.plus,
                color: Hp.orangeText,
                size: 20.sp,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${isArabic ? 'تسجيل تمرين' : 'Log workout'} — $label',
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    isArabic
                        ? 'لازم تختار كل عضلات اليوم'
                        : 'Train all of today\'s muscles',
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
            ),
            AppGlyph(
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              color: Hp.line,
              size: 14.sp,
            ),
          ],
        ),
      ),
    );
  }
}
