part of '../coach_plan_screen.dart';

extension _CoachPlanScreenStateMealsSection on _CoachPlanScreenState {
  Widget _buildMealsSection(BuildContext context, CoachNutritionPlan plan,
      DailyMealTracking? tracking) {
    if (plan.meals.isEmpty) return const SizedBox.shrink();

    final uid = ref.read(authStateProvider).asData?.value?.uid ?? '';
    final mealNames = plan.meals.map((m) => m.name).toList();

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.5.w, 2.5.h, 4.5.w, 1.5.h),
            child: Row(
              children: [
                Text(
                  'coachs_meal_plan'.tr(context),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: _kInk,
                    letterSpacing: -0.4,
                  ),
                ),
              ],
            ),
          ),
          ...plan.meals.asMap().entries.map((e) {
            final isCompleted = tracking != null &&
                e.key < tracking.meals.length &&
                tracking.meals[e.key].completed;
            return _buildMealRow(
              context,
              meal: e.value,
              mealIdx: e.key,
              playerUid: uid,
              mealNames: mealNames,
              isCompleted: isCompleted,
              isLast: e.key == plan.meals.length - 1,
            );
          }),
        ],
      ),
    );
  }

  Widget _buildMealRow(BuildContext context,
      {required CoachMeal meal,
      required int mealIdx,
      required String playerUid,
      required List<String> mealNames,
      bool isCompleted = false,
      bool isLast = false}) {
    final mealCal = meal.totalCalories;
    // LRI…PDI: a Latin run inside an Arabic line. Without the isolate the
    // bidi algorithm put the unit before the number ("kcal 480").
    final macroStr = '\u2066$mealCal kcal'
        ' · P:${meal.totalProtein.toStringAsFixed(0)}g'
        ' · C:${meal.totalCarbs.toStringAsFixed(0)}g'
        ' · F:${meal.totalFat.toStringAsFixed(0)}g\u2069';

    return Container(
      // Hairline separators, now white on the card fill instead of grey on
      // white — the same divider, the other way round.
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Colors.white, width: 1.2)),
      ),
      padding: EdgeInsets.only(bottom: isLast ? 2.h : 0),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.all(4.5.w),
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: isCompleted
                        ? _kGreen.withValues(alpha: 0.12)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  alignment: Alignment.center,
                  // meal.icon is the COACH's own emoji, typed per meal — it
                  // varies and it's theirs, so it stays. Only the app's own
                  // decorative emoji were replaced with icons.
                  child: Text(meal.icon, style: TextStyle(fontSize: 19.sp)),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        meal.time.isNotEmpty
                            ? '${meal.name} · ${meal.time}'
                            : meal.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w900,
                          color: isCompleted ? _kGreen : _kInk,
                          letterSpacing: -0.3,
                          height: 1.25,
                        ),
                      ),
                      SizedBox(height: 0.3.h),
                      Text(
                        macroStr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w600,
                          color: _kMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 2.w),
                // ── Done button ─────────────────────────────────────────────
                GestureDetector(
                  // opaque: the tick was an 8.w circle with no padding around
                  // it, well under a comfortable tap target.
                  behavior: HitTestBehavior.opaque,
                  onTap: () async {
                    try {
                      await ref.read(dailyMealTrackingRepositoryProvider).toggleMeal(
                        playerUid: playerUid, mealIdx: mealIdx, mealNames: mealNames,
                      );
                    } catch (_) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text(
                          'تعذّر تحديث الوجبة. افتح الخطة مجدداً وحاول مرة ثانية.')),
                      );
                    }
                  },
                  child: Padding(
                    padding: EdgeInsets.all(1.5.w),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 7.w,
                      height: 7.w,
                      decoration: BoxDecoration(
                        color: isCompleted ? _kGreen : Colors.transparent,
                        border: Border.all(
                          color: isCompleted
                              ? _kGreen
                              : Hp.line,
                          width: 2,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: isCompleted
                          ? AppGlyph(
                              PhosphorIconsDuotone.check,
                              color: Colors.white,
                              size: 14.sp,
                            )
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ...meal.foods.map((f) => _buildFoodItem(f)),
        ],
      ),
    );
  }

  Widget _buildFoodItem(CoachFoodItem food) {
    final macroStr =
        '${food.amount}${food.amount.isNotEmpty ? ' · ' : ''}P:${food.protein.toStringAsFixed(0)}g · C:${food.carbs.toStringAsFixed(0)}g · F:${food.fat.toStringAsFixed(0)}g';

    return Container(
      // Indented and untinted, so the foods read as belonging to the meal
      // above them rather than as more rows of the same rank.
      padding: EdgeInsetsDirectional.fromSTEB(9.w, 1.4.h, 4.5.w, 1.4.h),
      child: Row(
        children: [
          // Also the coach's own emoji, per food item.
          Text(food.emoji, style: TextStyle(fontSize: 19.sp)),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  food.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: _kInk,
                  ),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  macroStr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w600,
                    color: _kMuted,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 2.w),
          Text(
            '\u2066${food.calories} kcal\u2069',
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w900,
              color: Hp.orangeText,
            ),
            strutStyle: StrutStyle(
              fontSize: 12.5.sp,
              forceStrutHeight: true,
              height: 1.0,
              leading: 0,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          ),
        ],
      ),
    );
  }
}
