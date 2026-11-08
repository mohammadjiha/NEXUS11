part of '../food_detail_screen.dart';

extension _FoodDetailScreenGymPerformance on FoodDetailScreen {
  Widget _buildGymPerformance(BuildContext context) {
    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.5.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Ax.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'gym_performance_details'.tr(context),
            style: TextStyle(
              fontSize: FoodDetailScreen._tCard.sp,
              fontWeight: FontWeight.w900,
              color: Ax.ink,
              letterSpacing: -0.4,
            ),
          ),
          SizedBox(height: 2.h),
          _performanceRow(
            'protein_density'.tr(context),
            '${_proteinPer100Kcal()}g/100kcal',
            _proteinNote(context),
          ),
          _performanceRow(
            'calories_title'.tr(context),
            '${_fmt(food.calories)} kcal',
            food.calories > 300
                ? 'dense_lower'.tr(context)
                : 'manageable_lower'.tr(context),
          ),
          _performanceRow(
            'carbs_title'.tr(context),
            '${_fmt(food.carbs)}g',
            food.carbs > 25
                ? 'energy_source'.tr(context)
                : 'low_carb_lower'.tr(context),
          ),
          _performanceRow(
            'fat_title'.tr(context),
            '${_fmt(food.fat)}g',
            food.fat > 15
                ? 'high_fat_lower'.tr(context)
                : 'controlled_lower'.tr(context),
          ),
          _performanceRow(
            'best_timing'.tr(context),
            _bestTiming(context),
            '',
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _performanceRow(
    String name,
    String val,
    String note, {
    bool isLast = false,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: 1.3.h),
      decoration: BoxDecoration(
        // White hairline on the card fill, instead of grey-on-white.
        border: isLast
            ? null
            : const Border(
                bottom: BorderSide(color: Ax.line),
              ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                fontSize: FoodDetailScreen._tLabel.sp,
                fontWeight: FontWeight.w600,
                color: Ax.muted,
              ),
            ),
          ),
          SizedBox(width: 3.w),
          // The note used to sit inline after the value on the same baseline,
          // so a long label pushed the number off the edge on a narrow phone.
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  // Isolated: "9.4g/100kcal" is one Latin run.
                  '\u2066$val\u2069',
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: FoodDetailScreen._tRow.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.ink,
                  ),
                ),
                if (note.isNotEmpty) ...[
                  SizedBox(height: 0.2.h),
                  Text(
                    note,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: FoodDetailScreen._sRow.sp,
                      fontWeight: FontWeight.w600,
                      color: Ax.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Score breakdown ────────────────────────────────────────────────────────

  Widget _buildGymScoreFull(BuildContext context) {
    final score = food.gymScore.clamp(0, 10);
    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.5.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Ax.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _fmt(score),
                style: TextStyle(
                  fontSize: FoodDetailScreen._tScore.sp,
                  fontWeight: FontWeight.w900,
                  color: _scoreColor(score),
                  letterSpacing: -0.8,
                ),
                // height 1.25, NOT 1.0. forceStrutHeight pins the LINE BOX
                // to fontSize x height; Tajawal ships no Latin digits, so the
                // fallback face's ascent is taller than its em and at 1.0 the
                // digits spill out of the box above them. Invisible at 11-14sp,
                // not at this size.
                strutStyle: StrutStyle(
                  fontSize: FoodDetailScreen._tScore.sp,
                  forceStrutHeight: true,
                  height: 1.0,
                  leading: 0,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
              SizedBox(width: 2.w),
              Padding(
                padding: EdgeInsets.only(bottom: 0.5.h),
                child: Text(
                  'gym_score_10'.tr(context),
                  style: TextStyle(
                    fontSize: FoodDetailScreen._sScore.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.muted,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 2.5.h),
          _scoreBar(
            'protein_score'.tr(context),
            (food.protein / 35).clamp(0, 1),
            _fmt((food.protein / 3.5).clamp(0, 10)),
            Ax.blue,
          ),
          SizedBox(height: 1.4.h),
          _scoreBar(
            'calorie_control'.tr(context),
            (1 - (food.calories / 700)).clamp(0, 1),
            _fmt((10 - food.calories / 70).clamp(0, 10)),
            Ax.good,
          ),
          SizedBox(height: 1.4.h),
          _scoreBar(
            'energy_score'.tr(context),
            (food.carbs / 60).clamp(0, 1),
            _fmt((food.carbs / 6).clamp(0, 10)),
            FoodDetailScreen._kCarbBar,
          ),
          if (food.tags.isNotEmpty) ...[
            SizedBox(height: 2.5.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: food.tags.take(8).map(_tagBadge).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _scoreBar(String lbl, double pct, String val, Color color) {
    return Row(
      children: [
        SizedBox(
          width: 30.w,
          child: Text(
            lbl,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: FoodDetailScreen._tLabel.sp,
              fontWeight: FontWeight.w700,
              color: Ax.muted,
              height: 1.3,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: pct,
              // White track on the card fill. It was #F0F0F5, all but
              // invisible against the old white card.
              backgroundColor: Ax.fill,
              color: color,
              minHeight: 0.9.h,
            ),
          ),
        ),
        SizedBox(width: 3.w),
        SizedBox(
          width: 9.w,
          child: Text(
            val,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: FoodDetailScreen._tRow.sp,
              fontWeight: FontWeight.w900,
              color: Ax.ink,
            ),
            strutStyle: StrutStyle(
              fontSize: FoodDetailScreen._tRow.sp,
              forceStrutHeight: true,
              height: 1.0,
              leading: 0,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          ),
        ),
      ],
    );
  }

  Widget _tagBadge(String txt) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.2.w, vertical: 0.8.h),
      decoration: BoxDecoration(
        color: Ax.fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        txt,
        style: TextStyle(
          fontSize: FoodDetailScreen._tChip.sp,
          fontWeight: FontWeight.w800,
          color: Ax.ink,
        ),
      ),
    );
  }

  // ── Derived values ─────────────────────────────────────────────────────────
  // Unchanged: same thresholds, same translation keys, same arithmetic.

  String _fmt(num value) {
    return value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(1);
  }

  String _proteinPer100Kcal() {
    if (food.calories <= 0) return '0';
    return _fmt(food.protein / food.calories * 100);
  }

  String _proteinNote(BuildContext context) {
    if (food.protein >= 20) return 'protein_high'.tr(context);
    if (food.protein >= 10) return 'protein_moderate'.tr(context);
    return 'protein_low'.tr(context);
  }

  String _bestTiming(BuildContext context) {
    if (food.protein >= 20 && food.carbs <= 10) {
      return 'timing_post_workout'.tr(context);
    }
    if (food.carbs >= 25 && food.fat <= 8) {
      return 'timing_pre_workout'.tr(context);
    }
    if (food.fat >= 15) return 'timing_away_workout'.tr(context);
    return 'timing_anytime'.tr(context);
  }

  Color _scoreColor(num score) {
    // The text shades: the mid band used to be the brand orange itself,
    // which as text on white is 2.8:1.
    if (score >= 9) return Ax.goodText;
    if (score >= 7) return Ax.orangeText;
    return Ax.danger;
  }

  Color _scoreBg(num score) {
    if (score >= 9) return Ax.goodBg;
    if (score >= 7) return Ax.orangeBg;
    return Ax.dangerBg;
  }

  /// Matches the badge on the search results, so the same food carries the
  /// same mark in the list and on its own page.
  DuoIcon _scoreIcon(num score) {
    if (score >= 9) return PhosphorIconsDuotone.trophy;
    if (score >= 7) return PhosphorIconsDuotone.check;
    return PhosphorIconsDuotone.x;
  }

  String _scoreLabel(num score, BuildContext context) {
    if (score >= 9) return 'score_excellent'.tr(context);
    if (score >= 7) return 'score_good'.tr(context);
    return 'score_limit'.tr(context);
  }
}
