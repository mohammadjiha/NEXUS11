part of '../coach_monitoring_screen.dart';

extension _CoachMonitoringScreenStateTopbar on _CoachMonitoringScreenState {
  Widget _buildTopbar(UserModel player, BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 1.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _circleButton(PhosphorIconsDuotone.caretLeft, () => context.pop()),
          Text('monitoring'.tr(context), style: Hp.title),
          Row(
            children: [
              // kg | lb for the training weights (body weight stays kg).
              if (_currentTab == 1) ...[
                const WeightUnitToggle(),
                SizedBox(width: 2.w),
              ],
              if (_currentTab == 3)
                _circleButton(PhosphorIconsDuotone.downloadSimple, () {
                  final metricsAsync = ref.read(
                    playerBodyMetricsProvider(player.uid),
                  );
                  final historyAsync = ref.read(
                    playerWorkoutHistoryProvider(player.uid),
                  );
                  final metrics = metricsAsync.value ?? const BodyMetrics();
                  final history = historyAsync.value ?? [];
                  _exportProgressReport(context, player, metrics, history);
                })
              else
                _circleButton(PhosphorIconsDuotone.arrowClockwise, () {
                  _showToast('refreshing_data'.tr(context));
                  // Riverpod streams will auto update if firebase changes
                }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _circleButton(DuoIcon icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: NxIconSize.md, color: Hp.ink),
      ),
    );
  }

  Widget _buildTabs() {
    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
      padding: EdgeInsets.all(1.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: NxRadius.pillAll,
        boxShadow: Hp.cardShadow,
      ),
      child: Row(
        children: [
          _tabButton(0, 'today_label'.tr(context)),
          _tabButton(1, 'workout_label'.tr(context)),
          _tabButton(2, 'nutrition_label'.tr(context)),
          _tabButton(3, 'progress_label'.tr(context)),
        ],
      ),
    );
  }

  Widget _tabButton(int index, String label) {
    final selected = _currentTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => _rebuild(() => _currentTab = index),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.2.h),
          decoration: BoxDecoration(
            color: selected ? Hp.ink : Colors.transparent,
            borderRadius: NxRadius.pillAll,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w800,
              color: selected ? Colors.white : Hp.muted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentTab(
    UserModel player,
    AsyncValue<List<CompletedSession>> historyAsync,
    AsyncValue<BodyMetrics> metricsAsync,
    AsyncValue<List<RoutineModel>> routinesAsync,
    AsyncValue<Map<String, dynamic>?> nutritionAsync,
    AsyncValue<List<WorkoutDay>> planAsync,
    AsyncValue<SplitSetupData> splitAsync,
  ) {
    switch (_currentTab) {
      case 0:
        return _buildTodayTab(
          player,
          historyAsync,
          routinesAsync,
          nutritionAsync,
        );
      case 1:
        return _buildWorkoutTab(player, routinesAsync, historyAsync, planAsync, splitAsync);
      case 2:
        return _buildNutritionTab(player, nutritionAsync);
      case 3:
        return _buildProgressTab(player, metricsAsync, historyAsync);
      default:
        return const SizedBox();
    }
  }

  // =========================================================================
  // TAB 1: TODAY
  // =========================================================================
  Widget _buildTodayTab(
    UserModel player,
    AsyncValue<List<CompletedSession>> historyAsync,
    AsyncValue<List<RoutineModel>> routinesAsync,
    AsyncValue<Map<String, dynamic>?> nutritionAsync,
  ) {
    final history = historyAsync.value ?? [];
    // Locale-safe: the stored date string is in the PLAYER's locale, so a
    // string compare fails when coach and player use different languages.
    final hasSessionToday =
        history.isNotEmpty && history.first.isOnLocalDate(DateTime.now());
    final routines = routinesAsync.value ?? [];
    final activeRoutine = routines.isNotEmpty ? routines.first : null;
    final nutData = nutritionAsync.value;

    return Column(
      children: [
        _buildPlayerMiniHeader(player, hasSessionToday, activeRoutine),
        _buildTodayHero(player, hasSessionToday, activeRoutine, history),
        _buildTodaySnapshot(
          player,
          hasSessionToday,
          nutData,
          activeRoutine,
          history,
        ),
        _buildWeeklyAdherence(player, history),
        _buildFeedbackForm(
          player,
          'fb-types',
          '📝 ${'send_feedback_title'.tr(context)}',
          _feedbackController,
          _fbTypeSelected,
          (val) => _rebuild(() => _fbTypeSelected = val),
        ),
      ],
    );
  }

  Widget _buildPlayerMiniHeader(
    UserModel player,
    bool hasSessionToday,
    RoutineModel? routine,
  ) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      child: Row(
        children: [
          Stack(
            children: [
              Container(
                width: 14.w,
                height: 14.w,
                decoration: const BoxDecoration(
                  color: Hp.goodBg,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: AppGlyph.emoji('💪', size: 22.sp),
              ),
              PositionedDirectional(
                bottom: 0,
                end: 0,
                child: Container(
                  width: 4.w,
                  height: 4.w,
                  decoration: BoxDecoration(
                    color: Hp.good,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Hp.fill,
                      width: 2,
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _displayName(player),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
                Text(
                  '${routine?.routineName ?? "No plan"} · ${hasSessionToday ? "Active today" : "Offline"}',
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: Hp.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTodayHero(
    UserModel player,
    bool hasSessionToday,
    RoutineModel? routine,
    List<CompletedSession> history,
  ) {
    final sessionToday = hasSessionToday ? history.first : null;
    final plannedSets =
        routine?.exercises.fold<int>(0, (sum, ex) => sum + ex.sets) ?? 0;
    final hasPlannedWorkout = routine != null && plannedSets > 0;
    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Hp.hero, Hp.heroRaised],
        ),
        borderRadius: NxRadius.lgAll,
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 2.w,
                height: 2.w,
                decoration: const BoxDecoration(
                  color: Hp.good,
                  shape: BoxShape.circle,
                ),
              ),
              SizedBox(width: 2.w),
              Text(
                '${'today'.tr(context).toUpperCase()} · ${AppIntl.weekdayFull(context, DateTime.now()).toUpperCase()} ${AppIntl.shortDate(context, DateTime.now()).toUpperCase()}',
                style: TextStyle(
                  fontSize: 10.sp,
                  fontWeight: FontWeight.w700,
                  color: Colors.white.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          Text(
            hasSessionToday
                ? '${sessionToday?.routineName ?? "Workout"} Completed'
                : hasPlannedWorkout
                    ? 'Pending Workout / ${routine.routineName}'
                    : 'Pending Workout / Rest',
            style: TextStyle(
              fontSize: 24.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -0.4,
            ),
          ),
          SizedBox(height: 0.5.h),
          Text(
            hasSessionToday
                ? 'min_elapsed_sets'.trP(context, {
                    'min': sessionToday?.durationMinutes ?? 0,
                    'sets': sessionToday?.completedSets ?? 0,
                  })
                : hasPlannedWorkout
                    ? '${routine.exercises.length} exercises planned today'
                    : 'player_not_completed_workout_today'.tr(context),
            style: TextStyle(
              fontSize: 15.sp,
              color: Colors.white.withValues(alpha: 0.6),
            ),
          ),
          SizedBox(height: 2.h),
          Row(
            children: [
              _buildHeroStat(
                hasSessionToday
                    ? '${sessionToday?.completedSets ?? 0}/${sessionToday?.totalSets ?? 0}'
                    : hasPlannedWorkout
                        ? '0/$plannedSets'
                        : '0/0',
                'sets_done_upper'.tr(context),
              ),
              _buildHeroStat(
                '142',
                'avg_hr_upper'.tr(context),
                valColor: const Color(0xFFFF8A80),
              ), // Fixed HR as requested
              _buildHeroStat(
                hasSessionToday ? '84%' : '100%',
                'recovery_upper'.tr(context),
                valColor: Hp.goodOnHero,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroStat(String val, String label, {Color? valColor}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            val,
            style: TextStyle(
              fontSize: 20.sp,
              fontWeight: FontWeight.w800,
              color: valColor ?? Colors.white,
            ),
          ),
          SizedBox(height: 0.5.h),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.6),
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTodaySnapshot(
    UserModel player,
    bool hasSessionToday,
    Map<String, dynamic>? nutData,
    RoutineModel? activeRoutine,
    List<CompletedSession> history,
  ) {
    int workoutCompletion = 0;
    final plannedSets =
        activeRoutine?.exercises.fold<int>(0, (sum, ex) => sum + ex.sets) ?? 0;
    if (hasSessionToday && history.isNotEmpty) {
      final sessionToday = history.first;
      workoutCompletion = sessionToday.totalSets > 0
          ? ((sessionToday.completedSets / sessionToday.totalSets) * 100)
                .clamp(0, 100)
                .toInt()
          : 100;
    }

    int cKcal = 0;
    int tKcal = 0;
    double nutCompletion = 0;
    if (nutData != null) {
      // Same numbers as the nutrition tab: the saved calorie total first,
      // macros 4/4/9 only for older days that never saved it.
      cKcal = (nutData['caloriesCurrent'] as num?)?.round() ??
          (((nutData['proteinCurrent'] as num?) ?? 0) * 4 +
                  ((nutData['carbsCurrent'] as num?) ?? 0) * 4 +
                  ((nutData['fatCurrent'] as num?) ?? 0) * 9)
              .round();
      tKcal = (nutData['totalCaloriesTarget'] as num?)?.round() ?? 0;
      if (tKcal > 0) {
        nutCompletion = ((cKcal / tKcal) * 100).clamp(0, 100);
      }
    }

    return _buildCard(
      title: 'today_snapshot'.tr(context),
      icon: '🏋🏻',
      iconBg: Hp.goodBg,
      children: [
        _buildProgressBarRow(
          '🏋️',
          'workout_completion'.tr(context),
          workoutCompletion,
          Hp.blueText,
          valText: hasSessionToday || plannedSets == 0 ? null : '0/$plannedSets',
        ),
        _buildProgressBarRow(
          '🍗',
          '${'nutrition'.tr(context)} ($cKcal/$tKcal kcal)',
          nutCompletion.toInt(),
          Hp.good,
        ),
        _buildProgressBarRow(
          '💧',
          '${'water'.tr(context)} (0/0 ml)',
          0,
          Hp.blueText,
        ),
        _buildProgressBarRow(
          '❤️',
          'avg_hr_during_workout'.tr(context),
          hasSessionToday ? 100 : 0,
          Hp.danger,
          valText: hasSessionToday ? '--' : '0',
        ),
      ],
    );
  }

  Widget _buildWeeklyAdherence(
    UserModel player,
    List<CompletedSession> history,
  ) {
    final now = DateTime.now();
    List<Widget> dayWidgets = [];

    // Generate last 7 days including today
    for (int i = 6; i >= 0; i--) {
      final date = now.subtract(Duration(days: i));
      final dayName = AppIntl.weekday(context, date).toUpperCase();

      // Locale-safe: compares via timestampIso, not the player-locale string.
      final hasWorkout = history.any((h) => h.isOnLocalDate(date));
      final isToday = i == 0;

      if (hasWorkout) {
        dayWidgets.add(
          _buildAdherenceDay(
            dayName,
            '💪',
            'done_label'.tr(context),
            Hp.good,
            Hp.goodBg,
            hasBorder: isToday,
          ),
        );
      } else {
        dayWidgets.add(
          _buildAdherenceDay(
            dayName,
            '😴',
            'rest_day_short_label'.tr(context),
            Hp.muted,
            Hp.fill,
            hasBorder: isToday,
          ),
        );
      }
    }

    return _buildCard(
      title: 'last_7_days'.tr(context),
      icon: '📅',
      iconBg: Hp.orangeBg,
      actionText: 'full_arrow'.tr(context),
      onAction: () => _rebuild(() => _currentTab = 3),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: dayWidgets,
          ),
        ),
      ],
    );
  }

  Widget _buildAdherenceDay(
    String day,
    String icon,
    String pct,
    Color color,
    Color bg, {
    bool hasBorder = false,
  }) {
    return Column(
      children: [
        Text(
          day,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w600,
            color: hasBorder ? color : Hp.muted,
          ),
        ),
        SizedBox(height: 0.5.h),
        Container(
          width: 12.w,
          height: 12.w,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: hasBorder ? Border.all(color: color, width: 1.5) : null,
          ),
          alignment: Alignment.center,
          child: AppGlyph.emoji(icon, size: 18.sp),
        ),
      ],
    );
  }

  // =========================================================================
  // TAB 2: WORKOUT
  // =========================================================================
  Widget _buildWorkoutTab(
    UserModel player,
    AsyncValue<List<RoutineModel>> routinesAsync,
    AsyncValue<List<CompletedSession>> historyAsync,
    AsyncValue<List<WorkoutDay>> planAsync,
    AsyncValue<SplitSetupData> splitAsync,
  ) {
    final history = historyAsync.value ?? [];
    final plan = planAsync.value ?? [];
    final splitData = splitAsync.value;

    // Find the session for the selected date (locale-safe via timestampIso —
    // the stored date string is written in the PLAYER's locale).
    // Every session that day, oldest first: a player who trained twice (a
    // second workout, or a quick one of their own on top of the plan's) used
    // to show only the first one found.
    final daySessions = [
      for (final s in history)
        if (s.isOnLocalDate(_selectedWorkoutDate)) s,
    ]..sort((a, b) => (a.timestampIso ?? '').compareTo(b.timestampIso ?? ''));
    final selectedSession = daySessions.isEmpty ? null : daySessions.first;

    // Check if the selected date is a rest day (from plan or trainingDays)
    final selectedFullDate = DateFormat('yyyy-MM-dd').format(_selectedWorkoutDate);
    WorkoutDay? planDay;
    for (final day in plan) {
      if (day.fullDate == selectedFullDate) {
        planDay = day;
        break;
      }
    }

    // Determine rest vs workout day
    const weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    final selectedDayName = weekdays[_selectedWorkoutDate.weekday - 1];
    bool isRestDay;
    if (planDay != null) {
      isRestDay = planDay.isRest;
    } else if (splitData != null && splitData.trainingDays.isNotEmpty) {
      // Fall back to weekday check
      isRestDay = !splitData.trainingDays.contains(selectedDayName);
    } else {
      // If no plan and no setup, show based on whether session exists
      isRestDay = selectedSession == null;
    }

    // Resolve the routine for THIS specific day (not just "today") — respects
    // whether the player follows their coach's plan or their own, so the
    // 7-day scroller never shows the wrong workout for a past/other day.
    // ref.READ (not watch) inside this build-helper: the main build() already
    // watches playerRoutineProvider, which itself watches planSource/coachPlan/
    // generatedRoutines — so the screen still rebuilds when any of them change.
    // Watching again HERE registered a second, helper-scoped subscription that
    // could fire mid-teardown (with Sizer's LayoutBuilder re-running builds),
    // throwing "Using ref when a widget is about to or has been unmounted".
    final planPrefs =
        ref.read(playerPlanSourceProvider(player.uid)).value ??
            const PlanPrefs();
    RoutineModel? selectedRoutine;
    if (planPrefs.isCoach) {
      // With the player's own edits laid over the coach's days — what they
      // actually trained from.
      final coachPlan = ref.read(playerEffectiveCoachPlanProvider(player.uid));

      // Resolved through the player's day swaps.
      //
      // The real weekday, with no swap resolution — a plan is a pool now, so
      // there is no rearranged calendar to resolve against.
      selectedRoutine = coachPlan
          ?.routineFor(weekdays[_selectedWorkoutDate.weekday - 1]);
    } else if (planDay?.assignedRoutineId != null) {
      final generated = ref.read(playerShownRoutinesProvider(player.uid));
      selectedRoutine = generated[planDay!.assignedRoutineId];
    }
    if (selectedRoutine != null) {
      isRestDay = false;
    }

    return Column(
      children: [
        // 7-day date scroller
        _buildWorkoutDayScroller(),
        // Day content
        if (isRestDay && selectedSession == null)
          _buildRestDayCard()
        else if (selectedSession != null)
          for (final session in daySessions)
            _buildCompletedWorkoutContent(session, player)
        else
          _buildPendingWorkoutContent(selectedRoutine, planDay, player),
        _buildFeedbackForm(
          player,
          'wf-types',
          '💬 ${'workout_feedback_title'.tr(context)}',
          _workoutFeedbackController,
          _wfTypeSelected,
          (val) => _rebuild(() => _wfTypeSelected = val),
          opts: [
            '✅ Good form',
            '📈 Increase weight',
            '⚠️ Check form',
            '🔄 Rest more',
          ],
        ),
      ],
    );
  }
}
