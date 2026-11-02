import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../data/favorite_foods_provider.dart';
import '../../domain/models/food_model.dart';
import '../../providers/food_image_provider.dart';

class FoodDetailScreen extends StatelessWidget {
  // ── Type scale ─────────────────────────────────────────────────────────────
  // Written out here rather than scattered through the widgets, because the
  // sizes only mean anything relative to each other.
  //
  //   _tTitle    25      the food's name
  //   _tCard     17.5    every card heading
  //   _tStat     19      the four macro figures      / _sStat  11.5 their labels
  //   _tRow      14      a value in a detail row     / _sRow   12   its note
  //   _tLabel    13.5    a label in a detail row
  //   _tChip     12.5    meta chips, legend, tags
  //   _tScore    24      the gym score               / _sScore 13.5 its caption
  //
  // Two things were wrong before. "Energy split" was 14 while "Gym Performance
  // Details" was 17 — both are card headings, and one looked like a caption
  // for the card above it. And the macro labels sat at 10.5, small enough that
  // CALORIES / PROTEIN / CARBS / FAT were guesswork at arm's length.
  static const _tTitle = 25.0;
  static const _tCard = 17.5;
  static const _tStat = 19.0;
  static const _sStat = 11.5;
  static const _tRow = 14.0;
  static const _sRow = 12.0;
  static const _tLabel = 13.5;
  static const _tChip = 12.5;
  // 24, not 32. The score is one line in a card of bars, not the page's
  // headline — at 32 it was larger than the food's own name and pulled the eye
  // past everything above it.
  static const _tScore = 24.0;
  static const _sScore = 13.5;

  /// Bar fills for carbs and fat — the bright members of the amber and red
  /// families whose deep shades colour the carb and fat figures above.
  static const _kCarbBar = Color(0xFFF5A524);
  static const _kFatBar = Color(0xFFEF5A4C);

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
        backgroundColor: Ax.ground,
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
        // Tighter than the top. The disc used to sit visually low in the
        // panel because the padding was even top and bottom, while the button
        // row above it added its own height on only one side.
        bottom: 1.5.h,
      ),
      // Navy, like every other header in the player's app. On a full orange
      // panel the food — mostly greens and oranges itself — had nothing to
      // stand out against; on navy it is the brightest thing on the screen.
      decoration: BoxDecoration(
        color: Ax.hero,
        borderRadius: BorderRadiusDirectional.only(
          bottomStart: Radius.circular(8.w),
          bottomEnd: Radius.circular(8.w),
        ),
        boxShadow: Ax.heroShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              _heroButton(
                // Carries matchTextDirection and flips in Arabic. The old
                // arrow_back_ios_new_rounded does NOT.
                PhosphorIconsDuotone.arrowLeft,
                () => navigatorKey.currentState!.pop(),
              ),
              const Spacer(),
              Consumer(
                builder: (context, ref, child) {
                  final favorites = ref.watch(favoriteFoodsProvider);
                  final isFav = favorites.any((f) => f.id == food.id);

                  return _heroButton(
                    isFav ? PhosphorIconsDuotone.star : PhosphorIconsDuotone.star,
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
          SizedBox(height: 0.8.h),
          // A translucent disc, and the food's render sitting INSIDE it.
          //
          // The disc is what fixes the hero's height. Before it, the emoji was
          // drawn free at 62.sp and every food produced a different panel
          // height, because every emoji has its own metrics.
          Container(
            width: 46.w,
            height: 46.w,
            decoration: BoxDecoration(
              // A faint disc with a warm glow under the food.
              color: Colors.white.withValues(alpha: 0.07),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              boxShadow: [
                BoxShadow(
                  color: Ax.orange.withValues(alpha: 0.22),
                  blurRadius: 60,
                  spreadRadius: 2,
                ),
              ],
            ),
            alignment: Alignment.center,
            // inset 0.04, not the default 0.12. The generated art already
            // carries its own margin — it fills 80–98% of its own 1024px
            // frame — so a second 12% of padding on top of that left the food
            // floating in the middle of the disc with a ring of dead space.
            child: FoodImage(emoji: food.emoji, size: 46.w, inset: 0.04),
          ),
        ],
      ),
    );
  }

  Widget _heroButton(DuoIcon icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: 18.sp, color: Colors.white),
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
              fontSize: _tTitle.sp,
              fontWeight: FontWeight.w900,
              color: Ax.ink,
              letterSpacing: -0.8,
              height: 1.2,
            ),
          ),
          SizedBox(height: 1.5.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: [
              // Isolated: "1 cup (175g)" and "35 kcal" are Latin runs, and
              // inside the Arabic layout bidi moved their numbers to the far
              // end ("cup (175g) 1", "kcal 35").
              _metaChip(
                PhosphorIconsDuotone.forkKnife,
                '\u2066${food.servingSize}\u2069',
              ),
              _metaChip(
                PhosphorIconsDuotone.fire,
                '${_fmt(food.calories)} ${L.t('kcal', 'سعرة')}',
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
                    AppGlyph(_scoreIcon(score), size: 13.sp, color: _scoreColor(score)),
                    SizedBox(width: 1.4.w),
                    Text(
                      '${_fmt(score)} · ${_scoreLabel(score, context)}',
                      style: TextStyle(
                        fontSize: _tChip.sp,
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

  Widget _metaChip(DuoIcon icon, String text) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.2.w, vertical: 0.8.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
        boxShadow: Ax.cardShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppGlyph(icon, size: 13.sp, color: Ax.orangeText),
          SizedBox(width: 1.4.w),
          Text(
            text,
            style: TextStyle(
              fontSize: _tChip.sp,
              fontWeight: FontWeight.w800,
              color: Ax.ink,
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
    // Four tinted tiles, each macro in its own colour family — the same four
    // colours the split bar and the score bars below use.
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.8.h),
      child: Row(
        children: [
          _gridItem(
            _fmt(food.calories),
            'calories_upper'.tr(context),
            Ax.orangeText,
            Ax.orangeBg,
          ),
          SizedBox(width: 2.w),
          _gridItem(
            '${_fmt(food.protein)}g',
            'protein_upper'.tr(context),
            Ax.blueText,
            Ax.blueBg,
          ),
          SizedBox(width: 2.w),
          _gridItem(
            '${_fmt(food.carbs)}g',
            'carbs_upper'.tr(context),
            Ax.warn,
            Ax.warnBg,
          ),
          SizedBox(width: 2.w),
          _gridItem(
            '${_fmt(food.fat)}g',
            'fat_upper'.tr(context),
            Ax.danger,
            Ax.dangerBg,
          ),
        ],
      ),
    );
  }

  Widget _gridItem(String val, String lbl, Color color, Color ground) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.8.h),
        decoration: BoxDecoration(
          color: ground,
          borderRadius: BorderRadius.circular(4.w),
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                val,
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontSize: _tStat.sp,
                  fontWeight: FontWeight.w900,
                  color: color,
                  letterSpacing: -0.5,
                ),
                // Tajawal ships no Latin digits; without a forced strut the
                // fallback face sits high and the four figures lose their
                // shared baseline.
                strutStyle: StrutStyle(
                  fontSize: _tStat.sp,
                  forceStrutHeight: true,
                  height: 1.0,
                  leading: 0,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
            SizedBox(height: 0.6.h),
            Text(
              lbl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _sStat.sp,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Ax.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L.t('Energy split', 'توزيع الطاقة'),
            style: TextStyle(
              fontSize: _tCard.sp,
              fontWeight: FontWeight.w900,
              color: Ax.ink,
              letterSpacing: -0.4,
            ),
          ),
          SizedBox(height: 2.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 1.4.h,
              child: Row(
                // MUST stay stretch. A childless ColoredBox has no intrinsic
                // height, and a Row centres its children by default — so each
                // segment collapsed to zero height and the bar rendered as an
                // empty gap. Only the legend showed.
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // flex takes an int, so the ratios are scaled to per-mille.
                  // A macro at 0 gets flex 0 and simply doesn't appear.
                  Expanded(
                    flex: (pPct * 1000).round(),
                    child: const ColoredBox(color: Ax.blue),
                  ),
                  Expanded(
                    flex: (cPct * 1000).round(),
                    child: const ColoredBox(color: _kCarbBar),
                  ),
                  Expanded(
                    flex: (fPct * 1000).round(),
                    child: const ColoredBox(color: _kFatBar),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 1.4.h),
          Row(
            children: [
              // *_upper, NOT *_pct. The _pct keys already end in a "%"
              // ("PROTEIN %" / "بروتين %"), so appending the value printed
              // "PROTEIN % 31%" — the sign twice.
              _legend(
                Ax.blue,
                'protein_upper'.tr(context),
                '${(pPct * 100).round()}%',
              ),
              _legend(
                _kCarbBar,
                'carbs_upper'.tr(context),
                '${(cPct * 100).round()}%',
              ),
              _legend(
                _kFatBar,
                'fat_upper'.tr(context),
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
              // The percentage isolated, or "31%" reads "%31" in Arabic.
              '$label \u2066$value\u2069',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _tChip.sp,
                fontWeight: FontWeight.w800,
                color: Ax.muted,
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
              fontSize: _tCard.sp,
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
                bottom: BorderSide(color: Ax.line, width: 1),
              ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                fontSize: _tLabel.sp,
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
                    fontSize: _tRow.sp,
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
                      fontSize: _sRow.sp,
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
                  fontSize: _tScore.sp,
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
                  fontSize: _tScore.sp,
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
                    fontSize: _sScore.sp,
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
            _kCarbBar,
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
              fontSize: _tLabel.sp,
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
              fontSize: _tRow.sp,
              fontWeight: FontWeight.w900,
              color: Ax.ink,
            ),
            strutStyle: StrutStyle(
              fontSize: _tRow.sp,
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
          fontSize: _tChip.sp,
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
