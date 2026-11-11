part of '../food_detail_screen.dart';

extension _FoodDetailScreenHero on FoodDetailScreen {
  /// Orange panel with the food's emoji set large in the middle.
  ///
  /// The reference design puts a photograph here. FoodModel carries no image
  /// URL — only `emoji` — and there is no photo source for a database of
  /// thousands of foods, so inventing a picture slot would leave every item
  /// showing the same grey placeholder. The emoji is the picture this data
  /// actually has, so it gets the space a picture would have had.
  /// The hero's full height, status bar included.
  ///
  /// Computed rather than measured, because the scroll view underneath needs
  /// it as top padding in the same frame. It is the sum of exactly what
  /// [_buildHero] lays out — keep the two in step: the vertical padding, the
  /// button row (11.w), the gap (0.8.h) and the disc (46.w).
  double _heroHeight(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return topInset + 1.h + 11.w + 0.8.h + 46.w + 1.5.h;
  }

  Widget _buildHero(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return Container(
      width: double.infinity,
      // Fixed to the same figure the scroll view pads by, so the first card
      // always starts right under the hero's bottom edge.
      height: _heroHeight(context),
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
              fontSize: FoodDetailScreen._tTitle.sp,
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
                        fontSize: FoodDetailScreen._tChip.sp,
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
              fontSize: FoodDetailScreen._tChip.sp,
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
                  fontSize: FoodDetailScreen._tStat.sp,
                  fontWeight: FontWeight.w900,
                  color: color,
                  letterSpacing: -0.5,
                ),
                // Tajawal ships no Latin digits; without a forced strut the
                // fallback face sits high and the four figures lose their
                // shared baseline.
                strutStyle: StrutStyle(
                  fontSize: FoodDetailScreen._tStat.sp,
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
                fontSize: FoodDetailScreen._sStat.sp,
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
              fontSize: FoodDetailScreen._tCard.sp,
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
                    child: const ColoredBox(color: FoodDetailScreen._kCarbBar),
                  ),
                  Expanded(
                    flex: (fPct * 1000).round(),
                    child: const ColoredBox(color: FoodDetailScreen._kFatBar),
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
                FoodDetailScreen._kCarbBar,
                'carbs_upper'.tr(context),
                '${(cPct * 100).round()}%',
              ),
              _legend(
                FoodDetailScreen._kFatBar,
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
                fontSize: FoodDetailScreen._tChip.sp,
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
}
