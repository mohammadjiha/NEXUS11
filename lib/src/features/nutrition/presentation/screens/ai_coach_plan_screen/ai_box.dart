part of '../ai_coach_plan_screen.dart';

extension _AiCoachPlanScreenAiBox on AiCoachPlanScreen {
  Widget _buildAiBox(String summary, BuildContext context) {
    return _AiSummaryCard(summary: summary);
  }

  /// Today's targets: calories in the ring, the three macros beside it, and a
  /// quiet strip of the day's extras underneath. The workout focus used to sit
  /// in that strip as a fourth "number" and wrapped onto four lines; it now
  /// has its own one-line row at the top of the card.
  Widget _buildSummaryRing(AICoachPlan plan, BuildContext context) {
    int currentCalories = 0;
    for (final m in plan.meals) {
      currentCalories += m.eatenCalories;
    }
    int caloriesLeft = plan.totalCalories - currentCalories;
    if (caloriesLeft < 0) caloriesLeft = 0;
    final calPct = plan.totalCalories == 0
        ? 0.0
        : (currentCalories / plan.totalCalories).clamp(0.0, 1.0);

    double pct(int current, int target) =>
        target == 0 ? 0 : (current / target).clamp(0.0, 1.0);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      padding: EdgeInsets.fromLTRB(4.w, 2.2.h, 4.w, 2.h),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'todays_targets'.tr(context),
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Hp.ink),
          ),
          if (plan.workoutFocus.trim().isNotEmpty) ...[
            SizedBox(height: 1.2.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: Hp.orangeBg,
                borderRadius: BorderRadius.circular(2.5.w),
              ),
              child: Row(
                children: [
                  AppGlyph(PhosphorIconsDuotone.barbell, size: 14.sp, color: Hp.orange),
                  SizedBox(width: 2.w),
                  Text(
                    'todays_workout'.tr(context),
                    style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.muted),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      plan.workoutFocus,
                      style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
          SizedBox(height: 2.h),
          Row(
            children: [
              SizedBox(
                width: 30.w,
                height: 30.w,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: Size(30.w, 30.w),
                      painter: _CalorieRingPainter(progress: calPct),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$caloriesLeft',
                          style: TextStyle(fontSize: 22.sp, fontWeight: FontWeight.w800, color: Hp.ink, letterSpacing: -0.5, height: 1),
                        ),
                        SizedBox(height: 0.4.h),
                        Text(
                          'left_text'.tr(context),
                          style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w700, color: Hp.muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: 5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '$currentCalories / ${plan.totalCalories} kcal',
                      style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                    ),
                    SizedBox(height: 1.6.h),
                    _buildMacroBar('protein_title'.tr(context), plan.protein.current, plan.protein.target, pct(plan.protein.current, plan.protein.target), NexusPalette.protein),
                    SizedBox(height: 1.2.h),
                    _buildMacroBar('carbs_title'.tr(context), plan.carbs.current, plan.carbs.target, pct(plan.carbs.current, plan.carbs.target), NexusPalette.carbs),
                    SizedBox(height: 1.2.h),
                    _buildMacroBar('fat_title'.tr(context), plan.fat.current, plan.fat.target, pct(plan.fat.current, plan.fat.target), NexusPalette.fat),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          Row(
            children: [
              _buildStatChip(PhosphorIconsDuotone.trendDown, '${plan.calorieDeficit}', 'deficit_upper'.tr(context)),
              SizedBox(width: 2.w),
              _buildStatChip(PhosphorIconsDuotone.fire, '${plan.caloriesBurned}', 'burned_upper'.tr(context)),
              SizedBox(width: 2.w),
              _buildStatChip(PhosphorIconsDuotone.drop, '${plan.waterLiters}L', 'water_upper'.tr(context)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatChip(DuoIcon icon, String val, String lbl) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.2.h, horizontal: 2.w),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppGlyph(icon, size: 13.sp, color: Hp.orange),
                SizedBox(width: 1.w),
                Flexible(
                  child: Text(
                    val,
                    style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            SizedBox(height: 0.3.h),
            Text(
              lbl,
              style: TextStyle(fontSize: 11.5.sp, fontWeight: FontWeight.w600, color: Hp.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMacroBar(String name, int current, int target, double pctVal, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 2.w,
              height: 2.w,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            SizedBox(width: 1.5.w),
            Expanded(
              child: Text(name, style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.inkSoft)),
            ),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '$current', style: const TextStyle(color: Hp.ink, fontWeight: FontWeight.w800)),
                  TextSpan(text: ' / ${target}g', style: const TextStyle(color: Hp.muted, fontWeight: FontWeight.w600)),
                ],
              ),
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 12.sp),
            ),
          ],
        ),
        SizedBox(height: 0.6.h),
        ClipRRect(
          borderRadius: BorderRadius.circular(1.h),
          child: LinearProgressIndicator(
            value: pctVal,
            backgroundColor: Hp.fill,
            color: color,
            minHeight: 0.7.h,
          ),
        ),
      ],
    );
  }

  Widget _buildMealsSection(AICoachPlan plan, WidgetRef ref, BuildContext context) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      clipBehavior: Clip.antiAlias,
      decoration: Hp.card,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 2.2.h, 4.w, 1.2.h),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'ai_suggested_meals'.tr(context),
                    style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                SizedBox(width: 2.w),
                GestureDetector(
                  onTap: () => ref.read(aiCoachPlanProvider.notifier).refreshPlan(),
                  child: Text(
                    'refresh_text'.tr(context),
                    style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600, color: Hp.blueText),
                  ),
                ),
              ],
            ),
          ),
          ...plan.meals.asMap().entries.map((entry) {
            final idx = entry.key;
            final meal = entry.value;
            final isLast = idx == plan.meals.length - 1;
            final isPostWorkout = meal.name.toLowerCase().contains('post');

            final mealRow = _buildMealRow(
              context: context,
              ref: ref,
              idx: idx,
              meal: meal,
              iconBg: isPostWorkout ? Hp.goodBg : Hp.fill,
              color: isPostWorkout ? Hp.good : Hp.blueText,
              border: !isPostWorkout, // If post-workout, we handle border differently
              foods: [
                for (var f = 0; f < meal.foods.length; f++)
                  _buildFoodItem(
                    food: meal.foods[f],
                    color: isPostWorkout ? Hp.good : Hp.blueText,
                    onToggle: () => ref.read(aiCoachPlanProvider.notifier).toggleFoodEaten(idx, f),
                  ),
              ],
            );

            if (isPostWorkout) {
              return Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Hp.good, width: 0.5),
                  borderRadius: isLast
                      ? BorderRadius.only(bottomLeft: Radius.circular(4.5.w), bottomRight: Radius.circular(4.5.w))
                      : BorderRadius.zero,
                ),
                child: Column(
                  children: [
                    mealRow,
                    Padding(
                      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          'anabolic_window'.tr(context),
                          style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.good),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }
            return mealRow;
          }),
        ],
      ),
    );
  }

  Widget _buildMealRow({
    required BuildContext context,
    required WidgetRef ref,
    required int idx,
    required AIPlanMeal meal,
    required Color iconBg,
    required Color color,
    required List<Widget> foods,
    bool border = true,
  }) {
    return Container(
      decoration: border ? const BoxDecoration(border: Border(top: BorderSide(color: Hp.line, width: 0.5))) : null,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Row(
              children: [
                // Foods are ticked one by one below; only a meal with no food
                // list keeps a tick of its own.
                if (meal.foods.isEmpty)
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: 3.w),
                    child: _tickBox(
                      checked: meal.isEaten,
                      color: color,
                      onTap: () => ref.read(aiCoachPlanProvider.notifier).toggleMealEaten(idx),
                    ),
                  ),
                Container(
                  width: 10.w, height: 10.w,
                  decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(2.5.w)),
                  alignment: Alignment.center,
                  child: Text(meal.icon, style: TextStyle(fontSize: 19.sp)),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: GestureDetector(
                    onTap: () async {
                      TimeOfDay initialTime = TimeOfDay.now();
                      final timeStr = meal.time.toUpperCase();
                      final match = RegExp(r'(\d{1,2}):(\d{1,2})\s*(AM|PM)?').firstMatch(timeStr);
                      if (match != null) {
                        int hour = int.parse(match.group(1)!);
                        final minute = int.parse(match.group(2)!);
                        final ampm = match.group(3);
                        if (ampm == 'PM' && hour != 12) hour += 12;
                        if (ampm == 'AM' && hour == 12) hour = 0;
                        // A stored time like "25:70" keeps the current time.
                        if (hour < 24 && minute < 60) {
                          initialTime = TimeOfDay(hour: hour, minute: minute);
                        }
                      }

                      final selectedTime = await showTimePicker(
                        context: context,
                        initialTime: initialTime,
                      );

                      if (selectedTime != null && context.mounted) {
                        // Format time to "08:00 AM" style
                        final hour = selectedTime.hour == 0 ? 12 : (selectedTime.hour > 12 ? selectedTime.hour - 12 : selectedTime.hour);
                        final ampm = selectedTime.hour >= 12 ? 'PM' : 'AM';
                        final minuteStr = selectedTime.minute.toString().padLeft(2, '0');
                        final hourStr = hour.toString().padLeft(2, '0');
                        // BUG FIX: this was `const newTimeStr = r'$hourStr:$minuteStr $ampm';`
                        // — a raw string, so it saved the literal text
                        // "$hourStr:$minuteStr $ampm" instead of the actual
                        // picked time. The `r` prefix let it compile as a
                        // `const` (raw strings don't interpolate, so no
                        // "non-const in const" error), which is exactly why
                        // it went unnoticed instead of failing to build.
                        final newTimeStr = '$hourStr:$minuteStr $ampm';

                        unawaited(ref.read(aiCoachPlanProvider.notifier).updateMealTime(idx, newTimeStr));
                      }
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${meal.name} - ${meal.time}',
                                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            SizedBox(width: 1.5.w),
                            AppGlyph(PhosphorIconsDuotone.pencilSimple, size: 12.sp, color: Hp.muted),
                          ],
                        ),
                        SizedBox(height: 0.2.h),
                        Text(
                          meal.macros,
                          style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () async {
                    try {
                      final timeStr = meal.time.toUpperCase();
                      int hour = 8;
                      int minute = 0;
                      final match = RegExp(r'(\d+):(\d+)\s*(AM|PM)?').firstMatch(timeStr);
                      if (match != null) {
                        hour = int.parse(match.group(1)!);
                        minute = int.parse(match.group(2)!);
                        final ampm = match.group(3);
                        if (ampm == 'PM' && hour != 12) hour += 12;
                        if (ampm == 'AM' && hour == 12) hour = 0;
                      }
                      await AlarmService().scheduleMealAlarm(
                        id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
                        title: '${'time_for'.tr(context)} ${meal.name}!',
                        body: meal.macros,
                        time: TimeOfDay(hour: hour, minute: minute),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${'alarm_set_for'.tr(context)} ${meal.name} at ${meal.time}!')),
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${'error_scheduling_alarm'.tr(context)} $e')),
                        );
                      }
                    }
                  },
                  child: Container(
                    width: 9.w, height: 9.w,
                    decoration: BoxDecoration(
                      color: Hp.orangeBg,
                      borderRadius: BorderRadius.circular(2.5.w),
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(PhosphorIconsDuotone.alarm, color: color, size: 15.sp),
                  ),
                ),
              ],
            ),
          ),
          ...foods,
        ],
      ),
    );
  }

  Widget _tickBox({required bool checked, required Color color, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 7.w,
        height: 7.w,
        decoration: BoxDecoration(
          color: checked ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(1.5.w),
          border: Border.all(color: checked ? color : Hp.faint, width: 1.5),
        ),
        alignment: Alignment.center,
        child: checked ? AppGlyph(PhosphorIconsDuotone.check, color: Colors.white, size: 15.sp) : null,
      ),
    );
  }
}
