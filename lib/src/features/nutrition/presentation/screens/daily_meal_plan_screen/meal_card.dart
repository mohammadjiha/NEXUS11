part of '../daily_meal_plan_screen.dart';

extension _DailyMealPlanScreenStateMealCard on _DailyMealPlanScreenState {
  Widget _buildMealCard(DietTemplateMeal meal, int mealIndex, BuildContext context) {
    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.4.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Row(
              children: [
                // Was a 🍽️ emoji, the SAME one on every meal — so it told
                // you nothing and was drawn by the system font besides.
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: Hp.orangeBg,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  alignment: Alignment.center,
                  child: AppGlyph(
                    _mealIcon(meal.mealName),
                    size: 18.sp,
                    color: Hp.orangeText,
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              localizeMealName(meal.mealName,
                                  Localizations.localeOf(context).languageCode),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: _DailyMealPlanScreenState._tMeal.sp,
                                fontWeight: FontWeight.w900,
                                color: Hp.ink,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                          SizedBox(width: 2.w),
                          // The meal's calories, beside its name instead of
                          // pushed to the far end of the row where a long
                          // name and the time chip squeezed it out.
                          Text(
                            '\u2066${meal.calories} kcal\u2069',
                            style: TextStyle(
                              fontSize: _DailyMealPlanScreenState._tChip.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.orangeText,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 0.3.h),
                      Text(
                        "${'p_label'.tr(context)}: ${meal.macros.protein}g · ${'c_label'.tr(context)}: ${meal.macros.carbs}g · ${'f_label'.tr(context)}: ${meal.macros.fat}g",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: _DailyMealPlanScreenState._sMeal.sp,
                          color: Hp.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => _pickTime(meal.mealName, mealIndex, context),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 2.5.w,
                      vertical: 0.7.h,
                    ),
                    decoration: BoxDecoration(
                      // Was violet on lavender, a colour used nowhere else in
                      // the app. It's a reminder, not a category.
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.alarm,
                          size: 13.sp,
                          color: _mealTimes.containsKey(meal.mealName)
                              ? Hp.orange
                              : Hp.muted,
                        ),
                        if (_mealTimes.containsKey(meal.mealName)) ...[
                          SizedBox(width: 1.2.w),
                          Text(
                            _mealTimes[meal.mealName]!.format(context),
                            style: TextStyle(
                              fontSize: _DailyMealPlanScreenState._tChip.sp,
                              color: Hp.ink,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),


          // Food Items
          ...List.generate(meal.items.length, (itemIndex) {
            final item = meal.items[itemIndex];
            final isChecked = _checkedItems.contains(
              '${mealIndex}_$itemIndex',
            );

            return GestureDetector(
              onTap: () => _toggleFood(mealIndex, itemIndex),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: EdgeInsets.fromLTRB(
                  3.w,
                  0,
                  3.w,
                  itemIndex == meal.items.length - 1 ? 2.h : 1.2.h,
                ),
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.4.h),
                decoration: BoxDecoration(
                  // The card is white now, so items sit on the inset fill.
                  color: isChecked ? Hp.goodBg : Hp.fill,
                  borderRadius: BorderRadius.circular(3.5.w),
                  // A ticked item gains a green edge, so a finished meal is
                  // readable down the column without checking every circle.
                  border: isChecked
                      ? Border.all(color: Hp.good, width: 1.4)
                      : null,
                ),
                child: Row(
                  children: [
                    // Was a 🥘 emoji, identical on every single item — a
                    // stew pot beside "Casein Protein". FoodImage keys off the
                    // food's own emoji and falls back to drawing it.
                    FoodImage(name: item.name, size: 9.w, inset: 0.02),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: _DailyMealPlanScreenState._tItem.sp,
                              fontWeight: FontWeight.w800,
                              color: isChecked
                                  ? Hp.good
                                  : Hp.ink,
                              height: 1.25,
                            ),
                          ),
                          SizedBox(height: 0.2.h),
                          Text(
                            item.amount,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: _DailyMealPlanScreenState._sItem.sp,
                              color: Hp.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      '\u2066${item.calories} kcal\u2069',
                      style: TextStyle(
                        fontSize: _DailyMealPlanScreenState._tItem.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                      ),
                      strutStyle: StrutStyle(
                        fontSize: _DailyMealPlanScreenState._tItem.sp,
                        forceStrutHeight: true,
                        height: 1.0,
                        leading: 0,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                    SizedBox(width: 3.w),

                    // Round, matching the meal ticks on the coach-plan screen
                    // and the supplement ticks. It was a rounded square here
                    // and a circle there, for the same action.
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 7.w,
                      height: 7.w,
                      decoration: BoxDecoration(
                        color: isChecked
                            ? Hp.good
                            : Colors.transparent,
                        border: Border.all(
                          color: isChecked
                              ? Hp.good
                              : Hp.line,
                          width: 2,
                        ),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: isChecked
                          ? AppGlyph(
                              PhosphorIconsDuotone.check,
                              color: Colors.white,
                              size: 4.8.w,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
