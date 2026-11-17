part of '../ai_coach_dashboard_screen.dart';

extension _AiCoachDashboardScreenStateGetCategoryForDay on _AiCoachDashboardScreenState {
  String _getCategoryForDay(int weekday) {
    switch (weekday) {
      case 1:
        return 'Chest';
      case 2:
        return 'Back';
      case 3:
        return 'Rest';
      case 4:
        return 'Legs';
      case 5:
        return 'Shoulders';
      case 6:
        return 'Rest';
      case 7:
        return 'Full Body';
      default:
        return 'Rest';
    }
  }

  String _getFormattedDate() {
    final now = DateTime.now();
    const days = [
      'MONDAY',
      'TUESDAY',
      'WEDNESDAY',
      'THURSDAY',
      'FRIDAY',
      'SATURDAY',
      'SUNDAY',
    ];
    const months = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC',
    ];
    String dayName = days[now.weekday - 1];
    String monthName = months[now.month - 1];
    return '$dayName, $monthName ${now.day}';
  }

  Widget _buildGreeting(
    BuildContext context, {
    String? firstName,
    String initials = '?',
  }) {
    final greeting = firstName != null
        ? '${'good_morning'.tr(context)}, $firstName ??'
        : '${'good_morning'.tr(context)} ??';
    return Padding(
      padding: EdgeInsets.fromLTRB(4.8.w, 2.h, 4.8.w, 1.5.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _getFormattedDate(),
                style: TextStyle(
                  fontSize: 10.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.muted,
                  letterSpacing: 0.5,
                ),
              ),
              SizedBox(height: 0.4.h),
              Text(
                greeting,
                style: TextStyle(
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.ink,
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
          Row(
            children: [
              Container(
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: Hp.line),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AppGlyph(
                      PhosphorIconsDuotone.bell,
                      color: Hp.ink,
                      size: 16.sp,
                    ),
                    PositionedDirectional(
                      top: 1.5.w,
                      end: 1.5.w,
                      child: Container(
                        width: 2.w,
                        height: 2.w,
                        decoration: BoxDecoration(
                          color: Hp.danger,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                width: 9.w,
                height: 9.w,
                decoration: const BoxDecoration(
                  color: Hp.ink,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  initials,
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTodayRestCard(BuildContext context) {
    return Container(
      margin: EdgeInsets.all(4.8.w),
      padding: EdgeInsets.all(6.w),
      decoration: BoxDecoration(
        color: Hp.ink,
        borderRadius: BorderRadius.circular(5.5.w),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 1.5.w,
                height: 1.5.w,
                decoration: const BoxDecoration(
                  color: Hp.blue,
                  shape: BoxShape.circle,
                ),
              ),
              SizedBox(width: 1.5.w),
              Text(
                'today_recovery'.tr(context),
                style: TextStyle(
                  fontSize: 9.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white.withValues(alpha: 0.4),
                  letterSpacing: 0.7,
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          Text(
            'rest_day'.tr(context),
            style: TextStyle(
              fontSize: 22.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -0.6,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            'active_recovery_desc'.tr(context),
            style: TextStyle(
              fontSize: 12.sp,
              color: Colors.white.withValues(alpha: 0.6),
              height: 1.4,
            ),
          ),
          SizedBox(height: 3.h),
          Container(
            padding: EdgeInsets.all(4.w),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Row(
              children: [
                AppGlyph(
                  PhosphorIconsDuotone.personSimpleWalk,
                  color: Hp.blue,
                  size: 24.sp,
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'suggested_activity'.tr(context),
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        'light_walk_15_20'.tr(context),
                        style: TextStyle(
                          fontSize: 10.sp,
                          color: Colors.white.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTodayCompletedCard(
    BuildContext context,
    CompletedSession session,
  ) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.h),
      padding: EdgeInsets.all(6.w),
      decoration: BoxDecoration(
        color: Hp.ink,
        borderRadius: BorderRadius.circular(5.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 1.5.w,
                height: 1.5.w,
                decoration: const BoxDecoration(
                  color: Hp.good,
                  shape: BoxShape.circle,
                ),
              ),
              SizedBox(width: 1.5.w),
              Text(
                'today_workout_completed'.tr(context),
                style: TextStyle(
                  fontSize: 9.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white.withValues(alpha: 0.4),
                  letterSpacing: 0.7,
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          Text(
            '${session.routineName} \u2705',
            style: TextStyle(
              fontSize: 20.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -0.6,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            'crushed_workout_desc'.tr(context),
            style: TextStyle(
              fontSize: 12.sp,
              color: Colors.white.withValues(alpha: 0.6),
              height: 1.4,
            ),
          ),
          SizedBox(height: 3.h),
          Row(
            children: [
              _buildMiniStat('⌚', '${session.durationMinutes}m'),
              SizedBox(width: 3.w),
              _buildMiniStat(
                '💪',
                '${session.completedSets}/${session.totalSets} ${'sets'.tr(context)}',
              ),
              SizedBox(width: 3.w),
              _buildMiniStat('🔥', '~${session.completedSets * 15} kcal'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniStat(String emoji, String text) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.2.h),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Row(
        children: [
          AppGlyph.emoji(emoji, size: 14.sp, onDark: true),
          SizedBox(width: 1.5.w),
          Text(
            text,
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTodayHeroCard(
    BuildContext context,
    WidgetRef ref,
    RoutineModel routine,
    int recoveryScore,
  ) {
    int totalSets = routine.exercises.fold(0, (sum, ex) => sum + ex.sets);
    int estTime = totalSets * 3;

    return GestureDetector(
      onTap: () {
        // Go to active session later
      },
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: Hp.ink,
          borderRadius: BorderRadius.circular(5.5.w),
        ),
        child: Column(
          children: [
            Stack(
              children: [
                PositionedDirectional(
                  end: -5.w,
                  top: -5.w,
                  child: Container(
                    width: 28.w,
                    height: 28.w,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(4.w),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 1.5.w,
                                height: 1.5.w,
                                decoration: const BoxDecoration(
                                  color: Hp.good,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              SizedBox(width: 1.5.w),
                              Text(
                                'today_ai_coach_plan'.tr(context),
                                style: TextStyle(
                                  fontSize: 9.sp,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white.withValues(alpha: 0.4),
                                  letterSpacing: 0.7,
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.5.w,
                              vertical: 1.h,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF34C759,
                              ).withValues(alpha: 0.15),
                              border: Border.all(
                                color: const Color(
                                  0xFF34C759,
                                ).withValues(alpha: 0.3),
                              ),
                              borderRadius: BorderRadius.circular(3.w),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  '$recoveryScore%',
                                  style: TextStyle(
                                    fontSize: 16.sp,
                                    fontWeight: FontWeight.w800,
                                    color: Hp.good,
                                    height: 1,
                                  ),
                                ),
                                SizedBox(height: 0.3.h),
                                Text(
                                  'recovery'.tr(context).toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 8.sp,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(
                                      0xFF34C759,
                                    ).withValues(alpha: 0.7),
                                    letterSpacing: 0.3,
                                  ),
                                ),
                                Container(
                                  width: 8.w,
                                  height: 0.4.h,
                                  margin: EdgeInsets.only(top: 0.5.h),
                                  decoration: BoxDecoration(
                                    color: const Color(
                                      0xFF34C759,
                                    ).withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(1.w),
                                  ),
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Container(
                                    width: (recoveryScore / 100) * 8.w,
                                    height: 0.4.h,
                                    decoration: BoxDecoration(
                                      color: Hp.good,
                                      borderRadius: BorderRadius.circular(1.w),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Text(
                        routine.routineName,
                        style: TextStyle(
                          fontSize: 22.sp,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: -0.6,
                        ),
                      ),
                      SizedBox(height: 0.4.h),
                      Text(
                        routine.description,
                        style: TextStyle(
                          fontSize: 12.sp,
                          color: Colors.white.withValues(alpha: 0.4),
                        ),
                      ),
                      SizedBox(height: 2.h),
                      Wrap(
                        spacing: 1.5.w,
                        children: [
                          routine.category,
                        ].map((m) => _buildMuscleChip(m)).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Container(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
                ),
              ),
              child: Row(
                children: [
                  _buildStatBlock(
                    '${routine.exercises.length}',
                    'exercises'.tr(context).toUpperCase(),
                  ),
                  _buildStatBlock(
                    '$estTime ${'min'.tr(context)}',
                    'est_time'.tr(context).toUpperCase(),
                  ),
                  _buildStatBlock('~480', 'calories'.tr(context).toUpperCase()),
                  _buildStatBlock(
                    '$totalSets',
                    'sets'.tr(context).toUpperCase(),
                    noBorder: true,
                  ),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(5.5.w),
                  bottomRight: Radius.circular(5.5.w),
                ),
              ),
              child: Column(
                children: [
                  ...routine.exercises
                      .take(1)
                      .map(
                        (ex) => _buildPreviewEx(
                          true,
                          ex.name,
                          '${ex.sets}×${ex.reps}',
                        ),
                      ),
                  if (routine.exercises.length > 1)
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: 4.w,
                        top: 1.h,
                        bottom: 2.h,
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          '+${routine.exercises.length - 1} ${'more_exercises'.tr(context)}',
                          style: TextStyle(
                            fontSize: 11.sp,
                            color: Hp.muted,
                          ),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () {
                            context.push('/active-session', extra: routine);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFA4D5E),
                            padding: EdgeInsets.symmetric(vertical: 1.8.h),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3.5.w),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AppGlyph(
                                PhosphorIconsDuotone.play,
                                color: Colors.white,
                                size: 18.sp,
                              ),
                              SizedBox(width: 1.w),
                              Text(
                                'start_workout'.tr(context),
                                style: TextStyle(
                                  fontSize: 17.sp,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(width: 2.w),
                      GestureDetector(
                        onTap: () {
                          RoutineEditBottomSheet.show(context, ref, routine);
                        },
                        child: Container(
                          width: 13.w,
                          height: 13.w,
                          decoration: BoxDecoration(
                            color: Hp.fill,
                            borderRadius: BorderRadius.circular(3.5.w),
                            border: Border.all(color: Hp.line),
                          ),
                          child: AppGlyph(
                            PhosphorIconsDuotone.pencilSimple,
                            color: Hp.ink,
                            size: 16.sp,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
