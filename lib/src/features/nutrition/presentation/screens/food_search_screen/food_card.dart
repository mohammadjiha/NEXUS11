part of '../food_search_screen.dart';

extension _FoodSearchScreenStateFoodCard on _FoodSearchScreenState {
  Widget _buildFoodCard(FoodModel food, BuildContext context) {
    final locale = ref.read(localeProvider).languageCode;
    final displayName = food.localizedName(locale);

    // Three bands of food quality. The colours are a scale, not brand accents,
    // so they stay — but the suffixes were emoji ( 🏆 / ✓ / ❌ ), drawn by the
    // system font at whatever size and colour the platform chose, and sitting
    // off the badge's baseline. Material icons instead, tinted to match.
    final Color scoreColor;
    final Color scoreBg;
    final DuoIcon scoreIcon;

    if (food.gymScore >= 9.0) {
      scoreColor = NexusPalette.scoreHigh;
      scoreBg = NexusPalette.scoreHighBg;
      scoreIcon = PhosphorIconsDuotone.trophy;
    } else if (food.gymScore >= 7.0) {
      scoreColor = NexusPalette.scoreMid;
      scoreBg = NexusPalette.scoreMidBg;
      scoreIcon = PhosphorIconsDuotone.check;
    } else {
      scoreColor = NexusPalette.scoreLow;
      scoreBg = NexusPalette.scoreLowBg;
      scoreIcon = PhosphorIconsDuotone.x;
    }

    // Determine primary tag if available, or just use serving size and protein
    String subtitle =
        "${food.servingSize}${'gym_score_separator'.tr(context)}${food.gymScore}";
    if (food.protein > 10) {
      subtitle =
          "${food.servingSize}${'high_protein_gym_score'.tr(context)}${food.gymScore}";
    } else if (food.tags.contains('cheat')) {
      subtitle =
          "${food.servingSize}${'not_recommended_gym_score'.tr(context)}${food.gymScore}";
    } else if (food.carbs > 20) {
      subtitle =
          "${food.servingSize}${'high_carbs_gym_score'.tr(context)}${food.gymScore}";
    }

    return GestureDetector(
      onTap: () => widget.navigatorKey.currentState!.pushNamed(
        '/food_detail',
        arguments: food,
      ),
      child: Container(
        margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.2.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: _kFill,
          borderRadius: BorderRadius.circular(5.w),
        ),
        child: Row(
          children: [
            // The food's render on a white tile. FoodImage falls back to
            // drawing food.emoji when the category PNG is missing, so this is
            // the same picture the detail screen shows — one food, one image,
            // in the list and on its own page.
            Container(
              width: 13.w,
              height: 13.w,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              alignment: Alignment.center,
              // Less inset than the hero: at 13.w the tile is small, and the
              // hero's 12% padding left the render too little room to read.
              child: FoodImage(emoji: food.emoji, size: 13.w, inset: 0.06),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: _kInk,
                      letterSpacing: -0.3,
                      height: 1.25,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: _kMuted,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 2.w),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '\u2066${food.calories.toInt()} kcal\u2069',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                    color: _kInk,
                  ),
                  // Tajawal ships no Latin digits; without a forced strut the
                  // fallback face sits high above the badge below it.
                  strutStyle: StrutStyle(
                    fontSize: 14.sp,
                    forceStrutHeight: true,
                    height: 1.0,
                    leading: 0,
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                ),
                SizedBox(height: 0.7.h),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 2.6.w,
                    vertical: 0.5.h,
                  ),
                  decoration: BoxDecoration(
                    color: scoreBg,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${food.gymScore}',
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w900,
                          color: scoreColor,
                        ),
                      ),
                      SizedBox(width: 1.2.w),
                      AppGlyph(scoreIcon, size: 13.sp, color: scoreColor),
                    ],
                  ),
                ),
              ],
            ),
            // "+" quick-add removed — tapping the row opens the food details
            // (where the amount is entered) instead.
          ],
        ),
      ),
    );
  }

  void _showSortBottomSheet(BuildContext context) {
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 8.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 12.w,
                    height: 0.6.h,
                    decoration: BoxDecoration(
                      color: Ax.line,
                      borderRadius: BorderRadius.circular(1.w),
                    ),
                  ),
                ),
                SizedBox(height: 3.h),
                Text(
                  'sort_by'.tr(context),
                  style: TextStyle(
                    fontSize: 19.sp,
                    fontWeight: FontWeight.w900,
                    color: _kInk,
                    letterSpacing: -0.5,
                  ),
                ),
                SizedBox(height: 3.h),
                _buildSortOption('sort_default'.tr(context), SortOption.none),
                _buildSortOption(
                  'sort_calories_low_high'.tr(context),
                  SortOption.caloriesLowToHigh,
                ),
                _buildSortOption(
                  'sort_calories_high_low'.tr(context),
                  SortOption.caloriesHighToLow,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSortOption(String title, SortOption option) {
    final isSelected = _sortOption == option;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _rebuild(() => _sortOption = option);
        Navigator.pop(context);
      },
      child: Container(
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
        decoration: BoxDecoration(
          color: _kFill,
          borderRadius: BorderRadius.circular(4.w),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                  color: isSelected ? _kInk : _kMuted,
                ),
              ),
            ),
            if (isSelected)
              Container(
                width: 6.w,
                height: 6.w,
                decoration: const BoxDecoration(
                  color: kBrandOrange,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: AppGlyph(
                  PhosphorIconsDuotone.check,
                  color: Ax.onOrange,
                  size: 14.sp,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
