part of '../smart_workout_home_screen.dart';

extension _RoutineDetails on SmartWorkoutHomeScreen {
  void _showRoutineDetails(BuildContext context, RoutineModel routine) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _buildRoutineDetailsSheet(context, routine),
    );
  }

  Widget _buildRoutineDetailsSheet(BuildContext context, RoutineModel routine) {
    return Container(
      height: 78.h,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(7.w)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A grab handle, not a black slab: the sheet is white throughout now,
          // so the header no longer needs to announce itself as a separate
          // surface.
          Container(
            padding: EdgeInsets.fromLTRB(5.w, 1.6.h, 5.w, 2.h),
            child: Column(
              children: [
                Container(
                  width: 12.w,
                  height: 0.5.h,
                  decoration: BoxDecoration(
                    color: Hp.line,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                SizedBox(height: 2.h),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 3.w,
                              vertical: 0.4.h,
                            ),
                            decoration: BoxDecoration(
                              color: Hp.orange.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              routine.category,
                              style: TextStyle(
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.orangeText,
                              ),
                            ),
                          ),
                          SizedBox(height: 1.h),
                          Text(
                            routine.routineName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 22.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.ink,
                              letterSpacing: -0.4,
                              height: 1.15,
                            ),
                          ),
                          SizedBox(height: 0.6.h),
                          Text(
                            '${routine.exercises.length} ${'exercises'.tr(context)}',
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w700,
                              color: Hp.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Pressable(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        width: 10.w,
                        height: 10.w,
                        decoration: const BoxDecoration(
                          color: Hp.fill,
                          shape: BoxShape.circle,
                        ),
                        child: AppGlyph(
                          PhosphorIconsDuotone.x,
                          color: Hp.inkSoft,
                          size: 16.sp,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              // Extra bottom padding + the device's bottom inset so the last
              // exercise never hides under the phone's navigation bar.
              padding: EdgeInsets.fromLTRB(
                5.w,
                5.w,
                5.w,
                5.w + 4.h + MediaQuery.of(context).viewPadding.bottom,
              ),
              itemCount: routine.exercises.length,
              itemBuilder: (ctx, idx) {
                final ex = routine.exercises[idx];
                return Container(
                  margin: EdgeInsets.only(bottom: 1.4.h),
                  padding: EdgeInsets.all(3.4.w),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(4.5.w),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 10.w,
                        height: 10.w,
                        decoration: BoxDecoration(
                          color: Hp.orange,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${idx + 1}',
                          // Same strut fix as everywhere else: Tajawal has no
                          // Latin digits, so the numeral comes from a fallback
                          // face and would otherwise sit high in its box.
                          strutStyle: StrutStyle(
                            fontSize: 14.sp,
                            height: 1.0,
                            leading: 0,
                            forceStrutHeight: true,
                            leadingDistribution:
                                TextLeadingDistribution.even,
                          ),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                            leadingDistribution:
                                TextLeadingDistribution.even,
                            color: Hp.onOrange,
                          ),
                        ),
                      ),
                      SizedBox(width: 3.5.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ex.shownName,
                              // Exercise names in this library run very long
                              // ("Decline Smith Machine Bench Press Video
                              // Exercise Guide") — one line clipped most of it.
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.ink,
                                height: 1.25,
                              ),
                            ),
                            SizedBox(height: 0.6.h),
                            Text(
                              // The gentle rehab exercise an injury puts
                              // first (WorkoutPlanEngine.withRehab).
                              '${ex.note == 'rehab' ? L.t('Rehab · ', 'تأهيل · ') : ''}${ex.sets} ${'sets_label'.tr(context)} × ${ex.reps}',
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w700,
                                color: Hp.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Today, once it's finished.
  ///
  /// Runs through the same [_todayShell] as an upcoming or rest day, so the
  /// card keeps its shape and only its colour and contents change. It used to
  /// be a black slab with emoji chips, which made the finished state look like
  /// a different screen from the one the player was on a minute earlier.
  ///
  /// A player can switch between their coach's plan and their own, and this
  /// card shows whatever they trained today either way. So a coach workout
  /// used to appear above a pool of the player's own workouts that had never
  /// contained it — the card said "completed" and the list below it had not
  /// moved. The note says which plan it came from; the pool below counts only
  /// its own (see computeWeek).
  Widget _buildTodayCompletedCard(
    CompletedSession session,
    BuildContext context, {
    required bool followingCoach,
  }) {
    const green = Hp.good;
    final fromOtherPlan = session.isFromCoach != followingCoach;

    return _todayShell(
      context: context,
      tagColor: green,
      tagLabel: L.t('DONE', 'تم'),
      tag: 'today_workout_completed'.tr(context),
      icon: PhosphorIconsDuotone.check,
      image: AppIcons.workoutDone,
      iconColor: green,
      title: session.routineName,
      note: !fromOtherPlan
          ? null
          : session.isFromCoach
              ? L.t("From your coach's plan", 'من خطة الكوتش')
              : L.t('From your own plan', 'من خطتك أنت'),
      subtitle: 'crushed_workout_desc'.tr(context),
      extra: Column(
        children: [
          SizedBox(height: 2.h),
          Row(
            children: [
              Expanded(
                child: _buildMiniStat(
                  PhosphorIconsDuotone.clock,
                  '${session.durationMinutes}m',
                ),
              ),
              SizedBox(width: 2.5.w),
              Expanded(
                child: _buildMiniStat(
                  PhosphorIconsDuotone.repeat,
                  '${session.completedSets}/${session.totalSets}',
                ),
              ),
              SizedBox(width: 2.5.w),
              Expanded(
                child: _buildMiniStat(
                  PhosphorIconsDuotone.fire,
                  '~${session.completedSets * 15} kcal',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniStat(DuoIcon icon, String text) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 1.w, vertical: 1.6.h),
      decoration: BoxDecoration(
        // White on the card's #F5F5F7 — the same inset treatment the training
        // day's stats row uses, rather than a translucent overlay.
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AppGlyph(icon, size: 16.sp, color: Hp.orange),
          SizedBox(width: 1.5.w),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
              // Tajawal ships no Latin digits, so "63" falls back to another
              // face and floats high without a forced strut.
              strutStyle: StrutStyle(
                fontSize: 14.sp,
                forceStrutHeight: true,
                height: 1.0,
                leading: 0,
                leadingDistribution: TextLeadingDistribution.even,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
