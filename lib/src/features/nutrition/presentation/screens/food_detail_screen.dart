import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../data/favorite_foods_provider.dart';
import '../../domain/models/food_model.dart';

class FoodDetailScreen extends StatelessWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final FoodModel food;

  const FoodDetailScreen({
    super.key,
    required this.navigatorKey,
    required this.food,
  });

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The hero runs under the status bar, so its icons flip to white.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        // No AppBar: the hero IS the top of the screen and has to paint behind
        // the status bar. An AppBar would have reserved a white strip above it.
        // The back and favourite buttons float on the hero instead.
        //
        // This screen is reached from the food-search browser — it's for
        // viewing nutrition info only, so there's no "add to meal" button
        // (adding happens inside the meal-plan picker, not here).
        body: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: 14.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHero(context),
              _buildTitleBlock(context),
              _buildMacroGrid(context),
              _buildSplitBar(context),
              _buildGymPerformance(context),
              _buildGymScoreFull(context),
            ],
          ),
        ),
      ),
    );
  }

  // ── Hero ───────────────────────────────────────────────────────────────────

  /// Orange panel with the food's emoji set large in the middle.
  ///
  /// The reference design puts a photograph here. FoodModel carries no image
  /// URL — only `emoji` — and there is no photo source for a database of
  /// thousands of foods, so inventing a picture slot would leave every item
  /// showing the same grey placeholder. The emoji is the picture this data
  /// actually has, so it gets the space a picture would have had.
  Widget _buildHero(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return Container(
      width: double.infinity,
      padding: EdgeInsetsDirectional.only(
        start: 4.w,
        end: 4.w,
        top: topInset + 1.h,
        bottom: 4.h,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFB923C), kBrandOrange],
        ),
        borderRadius: BorderRadiusDirectional.only(
          bottomStart: Radius.circular(8.w),
          bottomEnd: Radius.circular(8.w),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _heroButton(
                // Carries matchTextDirection and flips in Arabic. The old
                // arrow_back_ios_new_rounded does NOT.
                Icons.arrow_back_rounded,
                () => navigatorKey.currentState!.pop(),
              ),
              const Spacer(),
              Consumer(
                builder: (context, ref, child) {
                  final favorites = ref.watch(favoriteFoodsProvider);
                  final isFav = favorites.any((f) => f.id == food.id);

                  return _heroButton(
                    isFav ? Icons.star_rounded : Icons.star_border_rounded,
                    () {
                      ref
                          .read(favoriteFoodsProvider.notifier)
                          .toggleFavorite(food);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isFav
                                ? 'removed_from_favorites'.tr(context)
                                : 'added_to_favorites'.tr(context),
                          ),
                          behavior: SnackBarBehavior.floating,
                          duration: const Duration(seconds: 1),
                        ),
                      );
                    },
                  );
                },
              ),
            ],
          ),
          SizedBox(height: 1.h),
          Text(food.emoji, style: TextStyle(fontSize: 62.sp)),
        ],
      ),
    );
  }

  Widget _heroButton(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.22),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 18.sp, color: Colors.white),
      ),
    );
  }

  /// Name, serving size, and the score badge — the three things you look for
  /// first. They used to be split between a black slab at the top and a card
  /// most of a screen further down.
  Widget _buildTitleBlock(BuildContext context) {
    final displayName = food.localizedName(
      Localizations.localeOf(context).languageCode,
    );
    final score = food.gymScore.clamp(0, 10);

    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 2.5.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            displayName,
            style: TextStyle(
              fontSize: 24.sp,
              fontWeight: FontWeight.w900,
              color: NexusPalette.ink,
              letterSpacing: -0.8,
              height: 1.2,
            ),
          ),
          SizedBox(height: 1.5.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: [
              _metaChip(Icons.restaurant_rounded, food.servingSize),
              _metaChip(
                Icons.local_fire_department_rounded,
                '${_fmt(food.calories)} kcal',
              ),
              // The score's colour and word, together. The badge used to say
              // "Excellent" in a pale green pill with no number beside it, and
              // the number sat alone in another corner of the card.
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 3.2.w,
                  vertical: 0.8.h,
                ),
                decoration: BoxDecoration(
                  color: _scoreBg(score),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_scoreIcon(score), size: 13.sp, color: _scoreColor(score)),
                    SizedBox(width: 1.4.w),
                    Text(
                      '${_fmt(score)} · ${_scoreLabel(score, context)}',
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w900,
                        color: _scoreColor(score),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metaChip(IconData icon, String text) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.2.w, vertical: 0.8.h),
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.sp, color: NexusPalette.muted),
          SizedBox(width: 1.4.w),
          Text(
            text,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: NexusPalette.ink,
            ),
          ),
        ],
      ),
    );
  }

  // ── Macros ─────────────────────────────────────────────────────────────────

  /// Four figures on one card.
  ///
  /// The old grid was 4×2: the top row held the grams, the bottom row held the
  /// same three macros again as percentages, plus a "TAGS: 2" cell that told
  /// you a count and nothing else. The percentages are a split of one whole,
  /// which is a bar, not four cells — see [_buildSplitBar]. The tag count is
  /// gone; the tags themselves are listed further down.
  Widget _buildMacroGrid(BuildContext context) {
    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.5.h),
      padding: EdgeInsets.symmetric(vertical: 2.h, horizontal: 2.w),
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _gridItem(
            _fmt(food.calories),
            'calories_upper'.tr(context),
            kBrandOrange,
          ),
          _gridItem(
            '${_fmt(food.protein)}g',
            'protein_upper'.tr(context),
            NexusPalette.protein,
          ),
          _gridItem(
            '${_fmt(food.carbs)}g',
            'carbs_upper'.tr(context),
            NexusPalette.carbs,
          ),
          _gridItem(
            '${_fmt(food.fat)}g',
            'fat_upper'.tr(context),
            NexusPalette.fat,
          ),
        ],
      ),
    );
  }

  Widget _gridItem(String val, String lbl, Color color) {
    return Column(
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w900,
            color: color,
            letterSpacing: -0.5,
          ),
          // Tajawal ships no Latin digits; without a forced strut the fallback
          // face sits high and the four figures lose their shared baseline.
          strutStyle: const StrutStyle(
            forceStrutHeight: true,
            height: 1.0,
            leading: 0,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
        SizedBox(height: 0.5.h),
        Text(
          lbl,
          style: TextStyle(
            fontSize: 10.5.sp,
            fontWeight: FontWeight.w700,
            color: NexusPalette.muted,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  /// The macro split as one stacked bar.
  ///
  /// Protein + carbs + fat always sum to 100% of the food's energy, so three
  /// separate percentage cells asked the reader to add them up to see the
  /// shape. One bar shows the shape directly.
  Widget _buildSplitBar(BuildContext context) {
    final total = food.protein * 4 + food.carbs * 4 + food.fat * 9;
    if (total <= 0) return const SizedBox.shrink();

    final pPct = food.protein * 4 / total;
    final cPct = food.carbs * 4 / total;
    final fPct = food.fat * 9 / total;

    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.5.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L.t('Energy split', 'توزيع الطاقة'),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: NexusPalette.ink,
            ),
          ),
          SizedBox(height: 1.4.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 1.4.h,
              child: Row(
                children: [
                  // flex takes an int, so the ratios are scaled to per-mille.
                  // A macro at 0 gets flex 0 and simply doesn't appear.
                  Expanded(
                    flex: (pPct * 1000).round(),
                    child: const ColoredBox(color: NexusPalette.protein),
                  ),
                  Expanded(
                    flex: (cPct * 1000).round(),
                    child: const ColoredBox(color: NexusPalette.carbs),
                  ),
                  Expanded(
                    flex: (fPct * 1000).round(),
                    child: const ColoredBox(color: NexusPalette.fat),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 1.4.h),
          Row(
            children: [
              _legend(
                NexusPalette.protein,
                'protein_pct'.tr(context),
                '${(pPct * 100).round()}%',
              ),
              _legend(
                NexusPalette.carbs,
                'carbs_pct'.tr(context),
                '${(cPct * 100).round()}%',
              ),
              _legend(
                NexusPalette.fat,
                'fat_pct'.tr(context),
                '${(fPct * 100).round()}%',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legend(Color color, String label, String value) {
    return Expanded(
      child: Row(
        children: [
          Container(
            width: 2.2.w,
            height: 2.2.w,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          SizedBox(width: 1.5.w),
          Flexible(
            child: Text(
              '$label $value',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w800,
                color: NexusPalette.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Gym performance ────────────────────────────────────────────────────────

  Widget _buildGymPerformance(BuildContext context) {
    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.5.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'gym_performance_details'.tr(context),
            style: TextStyle(
              fontSize: 17.sp,
              fontWeight: FontWeight.w900,
              color: NexusPalette.ink,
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
                bottom: BorderSide(color: Colors.white, width: 1.2),
              ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w600,
                color: NexusPalette.muted,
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
                  val,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w900,
                    color: NexusPalette.ink,
                  ),
                ),
                if (note.isNotEmpty) ...[
                  SizedBox(height: 0.2.h),
                  Text(
                    note,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w600,
                      color: NexusPalette.muted,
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
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(5.w),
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
                  fontSize: 34.sp,
                  fontWeight: FontWeight.w900,
                  color: _scoreColor(score),
                  letterSpacing: -1.5,
                ),
                strutStyle: const StrutStyle(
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
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: NexusPalette.muted,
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
            NexusPalette.protein,
          ),
          SizedBox(height: 1.4.h),
          _scoreBar(
            'calorie_control'.tr(context),
            (1 - (food.calories / 700)).clamp(0, 1),
            _fmt((10 - food.calories / 70).clamp(0, 10)),
            NexusPalette.good,
          ),
          SizedBox(height: 1.4.h),
          _scoreBar(
            'energy_score'.tr(context),
            (food.carbs / 60).clamp(0, 1),
            _fmt((food.carbs / 6).clamp(0, 10)),
            NexusPalette.carbs,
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
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: NexusPalette.muted,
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
              backgroundColor: Colors.white,
              color: color,
              minHeight: 0.9.h,
            ),
          ),
        ),
        SizedBox(width: 3.w),
        SizedBox(
          width: 8.w,
          child: Text(
            val,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w900,
              color: NexusPalette.ink,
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        txt,
        style: TextStyle(
          fontSize: 12.sp,
          fontWeight: FontWeight.w800,
          color: NexusPalette.ink,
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
    if (score >= 9) return NexusPalette.scoreHigh;
    if (score >= 7) return NexusPalette.scoreMid;
    return NexusPalette.scoreLow;
  }

  Color _scoreBg(num score) {
    if (score >= 9) return NexusPalette.scoreHighBg;
    if (score >= 7) return NexusPalette.scoreMidBg;
    return NexusPalette.scoreLowBg;
  }

  /// Matches the badge on the search results, so the same food carries the
  /// same mark in the list and on its own page.
  IconData _scoreIcon(num score) {
    if (score >= 9) return Icons.emoji_events_rounded;
    if (score >= 7) return Icons.check_rounded;
    return Icons.close_rounded;
  }

  String _scoreLabel(num score, BuildContext context) {
    if (score >= 9) return 'score_excellent'.tr(context);
    if (score >= 7) return 'score_good'.tr(context);
    return 'score_limit'.tr(context);
  }
}
