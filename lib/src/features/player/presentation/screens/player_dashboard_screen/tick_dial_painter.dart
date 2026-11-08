part of '../player_dashboard_screen.dart';

/// Bevel's dial: short radial ticks around three quarters of a circle, lit
/// up to [fraction], with a white disc under them. [faded] lights every tick
/// in a soft tint instead, for a frame with no value behind it.
class _TickDialPainter extends CustomPainter {
  const _TickDialPainter({
    required this.fraction,
    required this.color,
    this.faded = false,
  });

  final double fraction;
  final Color color;
  final bool faded;

  static const int _count = 36;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;

    // The disc, with Bevel's soft lift.
    canvas.drawCircle(
      center.translate(0, radius * 0.04),
      radius * 0.86,
      Paint()
        ..color = _kInk.withValues(alpha: 0.06)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.08),
    );
    canvas.drawCircle(center, radius * 0.86, Paint()..color = Colors.white);

    // 270° of ticks, open at the bottom.
    const start = 0.75 * 3.141592653589793;
    const sweep = 1.5 * 3.141592653589793;
    final lit = (fraction.clamp(0.0, 1.0) * _count).round();
    final paint = Paint()
      ..strokeWidth = radius * 0.05
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < _count; i++) {
      final a = start + sweep * i / (_count - 1);
      final dir = Offset(cos(a), sin(a));
      paint.color = faded
          ? color.withValues(alpha: 0.18 + 0.5 * i / _count)
          : (i < lit ? color : _kLine);
      canvas.drawLine(
        center + dir * radius * 0.88,
        center + dir * radius * 0.99,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TickDialPainter old) =>
      old.fraction != fraction || old.color != color || old.faded != faded;
}

/// Today at a glance, after Bevel's Strain / Recovery / Sleep card: three
/// rings in one card with a single summary line beneath.
///
/// Nothing new is computed. Calories come from nutritionTodayProvider, steps
/// from stepsProvider / stepGoalProvider, and water from waterTodayProvider /
/// waterGoalProvider. Each ring opens the place its number lives.
class _TodayRingsCard extends ConsumerWidget {
  const _TodayRingsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nutrition = ref.watch(nutritionTodayProvider);
    final cKcal = nutrition['cKcal'] ?? 0;
    final tKcal = nutrition['tKcal'] ?? 0;
    final kcalFraction = tKcal > 0 ? (cKcal / tKcal).clamp(0.0, 1.0) : 0.0;

    final steps = ref.watch(stepsProvider).asData?.value ?? 0;
    final goal = ref.watch(stepGoalProvider);
    final stepFraction = goal > 0 ? (steps / goal).clamp(0.0, 1.0) : 0.0;

    final water = ref.watch(waterTodayProvider).asData?.value ?? 0;
    final waterGoal = ref.watch(waterGoalProvider);
    final waterFraction =
        waterGoal > 0 ? (water / waterGoal).clamp(0.0, 1.0) : 0.0;
    const grouped = _groupedInt;

    void toTab(int i) => ref.read(bottomNavIndexProvider.notifier).setIndex(i);

    return Container(
      // A hairline that warms from orange to blue, the reference's
      // gradient edge in the NEXUS colours.
      padding: const EdgeInsets.all(1.2),
      decoration: BoxDecoration(
        borderRadius: NxRadius.lgAll,
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            _kAccent.withValues(alpha: 0.35),
            Colors.white,
            Colors.white,
            _kBlue.withValues(alpha: 0.30),
          ],
        ),
        boxShadow: _kCardShadow,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: NxRadius.lgAll,
        ),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.only(top: NxSpace.md, bottom: NxSpace.sm),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _ring(
                        value: kcalFraction.toDouble(),
                        color: _kCalories,
                        center: tKcal > 0
                            ? Text(
                                '${(kcalFraction * 100).round()}%',
                                style: _ringNumber,
                              )
                            : AppGlyph(
                                PhosphorIconsDuotone.fire,
                                size: NxIconSize.md,
                                color: _kCalories,
                              ),
                        label: L.t('Calories', 'السعرات'),
                        sub: tKcal > 0
                            ? '${grouped(cKcal)} / ${grouped(tKcal)}'
                            : grouped(cKcal),
                        onTap: () => toTab(3),
                      ),
                    ),
                    const VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: _kLine,
                    ),
                    Expanded(
                      child: _ring(
                        value: stepFraction.toDouble(),
                        color: _kSteps,
                        center: Text(
                          '${(stepFraction * 100).round()}%',
                          style: _ringNumber,
                        ),
                        label: L.t('Steps', 'الخطوات'),
                        sub: '${grouped(steps)} / ${grouped(goal)}',
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const StepsDetailScreen(),
                          ),
                        ),
                      ),
                    ),
                    const VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: _kLine,
                    ),
                    Expanded(
                      child: _ring(
                        value: waterFraction.toDouble(),
                        color: _kWater,
                        center: water > 0
                            ? Text(
                                '${(waterFraction * 100).round()}%',
                                style: _ringNumber,
                              )
                            : AppGlyph(
                                PhosphorIconsDuotone.drop,
                                size: NxIconSize.md,
                                color: _kWater,
                              ),
                        label: L.t('Water', 'الماء'),
                        sub: '${grouped(water)} / ${grouped(waterGoal)} '
                            '${L.t('ml', 'مل')}',
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const WaterDetailScreen(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, thickness: 1, color: _kLine),
            // This week, day by day. It used to repeat the calories and
            // steps the rings above already show.
            _WeekStrip(onTap: () => toTab(1)),
          ],
        ),
      ),
    );
  }

  TextStyle get _ringNumber => NxType.body.copyWith(
    color: _kInk,
    fontWeight: NxType.strong,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  Widget _ring({
    required double value,
    required Color color,
    required Widget center,
    required String label,
    required String sub,
    required VoidCallback onTap,
  }) {
    return Pressable(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 20.w,
            height: 20.w,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Bevel's lifted disc under the ring.
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: _kCardShadow,
                  ),
                ),
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: value,
                    strokeWidth: 2.2.w,
                    backgroundColor: _kFill,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                    strokeCap: StrokeCap.round,
                  ),
                ),
                center,
              ],
            ),
          ),
          SizedBox(height: NxSpace.xs),
          Text(
            label,
            style: NxType.caption.copyWith(
              color: _kInk,
              fontWeight: NxType.emphasis,
            ),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // Numbers read left to right even in Arabic: «1,100 / 2,400».
            textDirection: TextDirection.ltr,
            style: _label.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// The picture at the top of a meal card.
///
/// Three sources, in order of how much they actually know about the meal:
///
///   1. the emoji the COACH chose — real data, for plans whose free-text names
///      no photograph could be matched to;
///   2. the photo mapped from a TEMPLATE meal name (the closed set of seven);
///   3. a neutral tinted panel, when the asset is missing.
///
/// Step 3 is why the card is shippable before the photography exists: a missing
/// file degrades to a tinted block with a fork glyph, not Flutter's grey broken
/// image box.
class _MealVisual extends StatelessWidget {
  const _MealVisual({required this.meal});

  final DashMeal meal;

  @override
  Widget build(BuildContext context) {
    if (meal.icon.isNotEmpty && meal.icon != '🍽️') {
      return _panel(child: Text(meal.icon, style: TextStyle(fontSize: 30.sp)));
    }

    return Image.asset(
      'assets/images/meals/${mealImageFor(meal.name)}.webp',
      fit: BoxFit.cover,
      // Decoded at roughly the on-screen width rather than full size.
      cacheWidth: 500,
      errorBuilder: (c, e, st) => _panel(
        child: AppGlyph(
          PhosphorIconsDuotone.forkKnife,
          size: 26.sp,
          color: _kAccent.withValues(alpha: 0.55),
        ),
      ),
    );
  }

  Widget _panel({required Widget child}) {
    return Container(
      color: _kAccent.withValues(alpha: 0.10),
      alignment: Alignment.center,
      child: child,
    );
  }
}
