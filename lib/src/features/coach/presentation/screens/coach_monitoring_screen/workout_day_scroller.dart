part of '../coach_monitoring_screen.dart';

extension _CoachMonitoringScreenStateWorkoutDayScroller on _CoachMonitoringScreenState {
  Widget _buildWorkoutDayScroller() {
    final today = DateTime.now();
    return SizedBox(
      height: 11.h,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
        itemCount: 7,
        itemBuilder: (_, i) {
          final date = today.subtract(Duration(days: 6 - i));
          final isSelected = DateFormat('yyyy-MM-dd').format(date) ==
              DateFormat('yyyy-MM-dd').format(_selectedWorkoutDate);
          final isToday = DateFormat('yyyy-MM-dd').format(date) ==
              DateFormat('yyyy-MM-dd').format(today);
          final dayName = AppIntl.weekday(context, date);

          return GestureDetector(
            onTap: () => _rebuild(() => _selectedWorkoutDate = date),
            child: Container(
              width: 11.w,
              margin: EdgeInsets.only(right: 2.w),
              decoration: BoxDecoration(
                color: isSelected
                    ? Hp.ink
                    : Colors.white,
                borderRadius: BorderRadius.circular(3.w),
                border: Border.all(
                  color: isSelected
                      ? Hp.ink
                      : isToday
                          ? Hp.ink.withValues(alpha: 0.4)
                          : Hp.line,
                ),
              ),
              alignment: Alignment.center,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    dayName,
                    style: TextStyle(
                      fontSize: 9.sp,
                      fontWeight: FontWeight.w600,
                      color: isSelected ? Colors.white : Hp.muted,
                    ),
                  ),
                  SizedBox(height: 0.4.h),
                  Text(
                    '${date.day}',
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: isSelected ? Colors.white : Hp.ink,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRestDayCard() {
    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
      padding: EdgeInsets.symmetric(vertical: 5.h, horizontal: 4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        children: [
          AppGlyph.emoji('😴', size: 40.sp),
          SizedBox(height: 1.h),
          Text(
            'rest_day'.tr(context),
            style: TextStyle(
              fontSize: 20.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.5.h),
          Text(
            'recovery_is_part_of_training'.tr(context),
            style: TextStyle(
              fontSize: 13.sp,
              color: Hp.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompletedWorkoutContent(CompletedSession session, UserModel player) {
    final exercisesLog = session.exercisesLog;
    return Column(
      children: [
        // Completed session header card
        Container(
          margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Hp.ink,
            borderRadius: BorderRadius.circular(4.5.w),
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
                    'completed_upper'.tr(context),
                    style: TextStyle(
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w700,
                      color: Colors.white.withValues(alpha: 0.5),
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.h),
              Text(
                session.routineName,
                style: TextStyle(
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: 0.5.h),
              Text(
                '${session.durationMinutes} min · ${session.completedSets}/${session.totalSets} sets',
                style: TextStyle(
                  fontSize: 12.sp,
                  color: Colors.white.withValues(alpha: 0.4),
                ),
              ),
              // Whose plan it came from, and how it felt — the player's
              // answer after the workout.
              SizedBox(height: 0.6.h),
              Text(
                [
                  session.isFromCoach
                      ? L.t('From your plan', 'من خطتك إلو')
                      : L.t('From their own plan', 'من خطته الخاصة'),
                  ?sessionFeelLabel(session.feedbackRating),
                  if (session.painExercises.isNotEmpty)
                    '${L.t('Pain', 'ألم')}: ${session.painExercises.map(cleanExerciseName).join('، ')}',
                ].join(' · '),
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                  color: session.painExercises.isNotEmpty
                      ? Hp.orange
                      : Colors.white.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
        // Exercises with actual weights
        if (exercisesLog != null && exercisesLog.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 0.5.h),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                'exercises_performed_upper'.tr(context),
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.muted,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
          ...exercisesLog.asMap().entries.map((entry) {
            final index = entry.key + 1;
            final ex = entry.value as Map<dynamic, dynamic>;
            final name = cleanExerciseName(ex['name'] as String? ??
                'exercise_num'.trP(context, {'n': index}));
            final sets = (ex['sets'] as List<dynamic>?) ?? [];

            final doneCount = sets.where((s) => (s as Map)['skipped'] != true).length;
            final totalCount = sets.length;

            final String statusLabel;
            final _EtState headerState;
            if (doneCount == 0) {
              statusLabel = 'skipped_label'.tr(context);
              headerState = _EtState.skip;
            } else if (doneCount == totalCount) {
              statusLabel = 'done_label'.tr(context);
              headerState = _EtState.active;
            } else {
              statusLabel = 'count_of_count_sets'.trP(context, {'done': doneCount, 'total': totalCount});
              headerState = _EtState.active;
            }

            // NEXUS Scan: the machine it was done on, and the plan's
            // exercise it stood in for.
            final machine = ex['machineName'] is String ? ex['machineName'] as String : '';
            final instead = ex['insteadOf'] is String
                ? cleanExerciseName(ex['insteadOf'] as String)
                : '';
            return _buildExerciseTrack(
              index.toString(),
              name,
              [
                'sets_completed_count'.trP(context, {'done': doneCount, 'total': totalCount}),
                if (machine.isNotEmpty) L.t('on $machine', 'على $machine'),
                if (instead.isNotEmpty) L.t('instead of $instead', 'بدل $instead'),
              ].join(' · '),
              statusLabel,
              headerState,
              sets.map((s) {
                final setMap = s as Map<dynamic, dynamic>;
                final kg = setMap['kg']?.toString() ?? '0';
                final reps = setMap['reps']?.toString() ?? '0';
                final skipped = setMap['skipped'] == true;
                return _EtSet(
                  kg.isEmpty || kg == '0'
                      ? '--'
                      : ref.read(weightUnitProvider).withUnit(double.tryParse(kg) ?? 0),
                  '×$reps',
                  skipped ? _EtState.skip : _EtState.active,
                );
              }).toList(),
            );
          }),
        ] else ...[
          Container(
            margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
            padding: EdgeInsets.all(4.w),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Text(
              'session_logged_no_details'.tr(context),
              style: TextStyle(fontSize: 12.sp, color: Hp.muted),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPendingWorkoutContent(
    RoutineModel? routine,
    WorkoutDay? planDay,
    UserModel player,
  ) {
    final routineName = planDay?.assignedRoutineName ?? routine?.routineName ?? 'workout_label'.tr(context);

    return Column(
      children: [
        Container(
          margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Hp.ink,
            borderRadius: BorderRadius.circular(4.5.w),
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
                      color: Hp.muted,
                      shape: BoxShape.circle,
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Text(
                    'pending_not_logged'.tr(context),
                    style: TextStyle(
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w700,
                      color: Colors.white.withValues(alpha: 0.5),
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.h),
              Text(
                routineName,
                style: TextStyle(
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                ),
              ),
              if (routine != null) ...[
                SizedBox(height: 0.5.h),
                Text(
                  'exercises_planned_count'.trP(context, {'count': routine.exercises.length}),
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: Colors.white.withValues(alpha: 0.4),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (routine != null) ...[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 0.5.h),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                'planned_exercises_upper'.tr(context),
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.muted,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
          ...routine.exercises.asMap().entries.map((e) {
            final index = e.key + 1;
            final exercise = e.value;
            return _buildExerciseTrack(
              index.toString(),
              exercise.shownName,
              'target_sets_reps'.trP(context, {'sets': exercise.sets, 'reps': exercise.reps}),
              'pending_label'.tr(context),
              _EtState.wait,
              List.generate(
                exercise.sets,
                (i) => _EtSet(
                  exercise.weight > 0 ? ref.read(weightUnitProvider).withUnit(exercise.weight) : '--',
                  '×${exercise.reps}',
                  _EtState.wait,
                ),
              ),
            );
          }),
        ] else ...[
          Container(
            margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
            padding: EdgeInsets.all(4.w),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Text(
              'workout_scheduled_no_routine'.tr(context),
              style: TextStyle(fontSize: 12.sp, color: Hp.muted),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildHeroStatDivider() {
    return Container(
      width: 1,
      height: 3.h,
      color: Colors.white.withValues(alpha: 0.1),
    );
  }

  Widget _buildExerciseTrack(
    String num,
    String name,
    String target,
    String status,
    _EtState state,
    List<_EtSet> sets,
  ) {
    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.5.h),
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6.w,
                height: 6.w,
                decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(2.w),
                ),
                alignment: Alignment.center,
                child: Text(
                  num,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.muted,
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    Text(
                      target,
                      style: TextStyle(
                        fontSize: 13.sp,
                        color: Hp.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.5.h),
                decoration: BoxDecoration(
                  color: state == _EtState.active
                      ? Hp.good.withValues(alpha: 0.12)
                      : state == _EtState.skip
                          ? Hp.danger.withValues(alpha: 0.10)
                          : Hp.fill,
                  borderRadius: BorderRadius.circular(2.w),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: state == _EtState.active
                        ? Hp.good
                        : state == _EtState.skip
                            ? Hp.danger
                            : Hp.muted,
                  ),
                ),
              ),
            ],
          ),
          if (sets.isNotEmpty) ...[
            SizedBox(height: 1.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: sets.map((s) => _buildSetChip(s)).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSetChip(_EtSet s) {
    final Color chipColor;
    final Color chipBg;
    final Color borderColor;
    if (s.state == _EtState.active) {
      chipColor = Hp.good;
      chipBg = Hp.goodBg;
      borderColor = Hp.good.withValues(alpha: 0.4);
    } else if (s.state == _EtState.skip) {
      chipColor = Hp.danger;
      chipBg = Hp.dangerBg;
      borderColor = Hp.danger.withValues(alpha: 0.35);
    } else {
      chipColor = Hp.faint;
      chipBg = Hp.fill;
      borderColor = Hp.faint;
    }
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.5.h),
      decoration: BoxDecoration(
        color: chipBg,
        borderRadius: BorderRadius.circular(2.5.w),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          Text(
            s.state == _EtState.skip ? 'skip_label'.tr(context) : s.w,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: chipColor,
            ),
          ),
          Text(
            s.state == _EtState.skip ? '—' : s.r,
            style: TextStyle(fontSize: 12.sp, color: chipColor),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // TAB 3: NUTRITION
  // =========================================================================
  Widget _buildNutritionTab(
    UserModel player,
    AsyncValue<Map<String, dynamic>?> nutritionAsync,
  ) {
    return nutritionAsync.when(
      data: (nutData) {
        int cP = (nutData?['proteinCurrent'] as num?)?.round() ?? 0;
        int tP = (nutData?['proteinTarget'] as num?)?.round() ?? 0;
        int cC = (nutData?['carbsCurrent'] as num?)?.round() ?? 0;
        int tC = (nutData?['carbsTarget'] as num?)?.round() ?? 0;
        int cF = (nutData?['fatCurrent'] as num?)?.round() ?? 0;
        int tF = (nutData?['fatTarget'] as num?)?.round() ?? 0;
        int cKcal = (nutData?['caloriesCurrent'] as num?)?.round() ??
            (cP * 4) + (cC * 4) + (cF * 9);
        int tKcal = (nutData?['totalCaloriesTarget'] as num?)?.round() ?? 0;

        double pPct = tP > 0 ? (cP / tP) * 100 : 0;
        double cPct = tC > 0 ? (cC / tC) * 100 : 0;
        double fPct = tF > 0 ? (cF / tF) * 100 : 0;
        double kcalPct = tKcal > 0 ? (cKcal / tKcal) * 100 : 0;

        return Column(
          children: [
            _buildNutHero(cKcal, tKcal, cP, cC, cF, context,
              waterMl: (nutData?['waterMl'] as num?)?.toDouble() ?? 0),
            _buildCard(
              title: 'plan_vs_eaten'.tr(context),
              icon: '📊',
              iconBg: Hp.goodBg,
              children: [
                _buildProgressBarRow(
                  '🔥',
                  'Calories ($cKcal / $tKcal)',
                  kcalPct.toInt(),
                  Hp.good,
                ),
                _buildProgressBarRow(
                  '🍗',
                  'Protein (${cP}g / ${tP}g)',
                  pPct.toInt(),
                  Hp.blueText,
                ),
                _buildProgressBarRow(
                  '🍚',
                  'Carbs (${cC}g / ${tC}g)',
                  cPct.toInt(),
                  Hp.orange,
                ),
                _buildProgressBarRow(
                  '🥑',
                  'Fat (${cF}g / ${tF}g)',
                  fPct.toInt(),
                  Hp.danger,
                ),
              ],
            ),
            _buildCard(
              title: 'todays_meals'.tr(context),
              icon: '🍽️',
              iconBg: Hp.orangeBg,
              children: [
                Padding(
                  padding: EdgeInsets.all(4.w),
                  child: Text(
                    nutData != null
                        ? 'Nutrition data received from player'
                        : 'coach_nutrition_not_available'.tr(context),
                    style: TextStyle(
                      color: Hp.muted,
                      fontSize: 12.sp,
                    ),
                  ),
                ),
              ],
            ),
            _buildFeedbackForm(
              player,
              'nf-types',
              '🍗 ${'nutrition_feedback_title'.tr(context)}',
              _nutritionFeedbackController,
              _nfTypeSelected,
              (val) => _rebuild(() => _nfTypeSelected = val),
              opts: [
                '🍗 Add protein',
                '🚫 Skip junk',
                '💧 Drink more',
                '🕐 Meal timing',
              ],
            ),
          ],
        );
      },
      loading: () => const SkeletonListPage(count: 5),
      error: (e, st) => Center(child: Text('${'error_prefix'.tr(context)}$e')),
    );
  }
}
