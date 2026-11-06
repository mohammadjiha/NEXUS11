part of '../player_dashboard_screen.dart';

/// Bevel's «Today's foods»: a tick dial with today's calories in it, and
/// beside it one dot grid per macro. Today's numbers, from the same
/// nutrition history the Nutrition tab reads; opens Nutrition.
class _TodayFoodsCard extends ConsumerWidget {
  const _TodayFoodsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nutrition = ref.watch(nutritionTodayProvider);
    final cKcal = nutrition['cKcal'] ?? 0;
    final tKcal = nutrition['tKcal'] ?? 0;
    final fraction = tKcal > 0 ? (cKcal / tKcal).clamp(0.0, 1.0) : 0.0;
    final macros = ref.watch(macroTotalsProvider(KcalRange.day));
    final total = macros.protein + macros.carbs + macros.fat;
    final g = L.t('g', 'غ');

    return Pressable(
      scale: 0.98,
      onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(3),
      child: Container(
        padding: EdgeInsets.all(NxSpace.md),
        decoration: _softCard,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    L.t("Today's food", 'أكل اليوم'),
                    style: NxType.heading.copyWith(color: _kMuted),
                  ),
                ),
                _cornerArrow(),
              ],
            ),
            SizedBox(height: NxSpace.sm),
            Row(
              children: [
                SizedBox(
                  width: 26.w,
                  height: 26.w,
                  child: CustomPaint(
                    painter: _TickDialPainter(
                      fraction: fraction.toDouble(),
                      color: _kCalories,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_groupedInt(cKcal), style: _number),
                          Text(
                            tKcal > 0
                                ? '/ ${_groupedInt(tKcal)}'
                                : 'kcal_upper'.tr(context).toLowerCase(),
                            textDirection: TextDirection.ltr,
                            style: _unit.copyWith(color: _kAccentInk),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(width: NxSpace.md),
                for (final (i, (label, grams, color)) in [
                  (L.t('Protein', 'بروتين'), macros.protein, _kProtein),
                  (L.t('Carbs', 'كربوهيدرات'), macros.carbs, _kCarbs),
                  (L.t('Fat', 'دهون'), macros.fat, _kFat),
                ].indexed) ...[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$grams$g',
                          style: NxType.body.copyWith(
                            color: color,
                            fontWeight: NxType.strong,
                          ),
                        ),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _label,
                        ),
                        SizedBox(height: NxSpace.xs),
                        // Share of today's grams, as Bevel fills its grids:
                        // a composition, not a target.
                        _DotGrid(
                          fraction: total > 0 ? grams / total : 0,
                          color: color,
                        ),
                      ],
                    ),
                  ),
                  if (i < 2) SizedBox(width: NxSpace.xs),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A 4×6 grid of dots, lit from the bottom row up to [fraction].
class _DotGrid extends StatelessWidget {
  const _DotGrid({required this.fraction, required this.color});

  static const int _rows = 4;
  static const int _cols = 6;

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final lit = (fraction.clamp(0.0, 1.0) * _rows * _cols).round();
    return Column(
      children: [
        for (int r = 0; r < _rows; r++)
          Padding(
            padding: EdgeInsets.only(bottom: 0.7.w),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (int c = 0; c < _cols; c++)
                  Container(
                    width: 1.6.w,
                    height: 1.6.w,
                    decoration: BoxDecoration(
                      // Filled from the bottom-start corner.
                      color: ((_rows - 1 - r) * _cols + c) < lit
                          ? color
                          : color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
