part of '../player_dashboard_screen.dart';

/// Today's steps as Bevel's energy bar: an icon, a run of ticks filled to
/// the goal, and the figure. Live, from stepsProvider; opens the steps
/// screen.
class _StepsBarCard extends ConsumerWidget {
  const _StepsBarCard();

  static const int _ticks = 32;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = ref.watch(stepsProvider).asData?.value ?? 0;
    final goal = ref.watch(stepGoalProvider);
    final progress = goal > 0 ? (steps / goal).clamp(0.0, 1.0) : 0.0;
    final lit = (progress * _ticks).round();
    final reached = steps >= goal;

    return Semantics(
      button: true,
      label: L.t(
        'Steps today ${_groupedInt(steps)} of ${_groupedInt(goal)}',
        'خطوات اليوم ${_groupedInt(steps)} من ${_groupedInt(goal)}',
      ),
      child: Pressable(
        scale: 0.98,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const StepsDetailScreen()),
        ),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: NxSpace.md,
            vertical: NxSpace.sm,
          ),
          decoration: _softCard,
          child: Row(
            children: [
              AppIcon(AppIcons.steps, size: NxIconSize.lg, tintable: false),
              SizedBox(width: NxSpace.sm),
              Expanded(
                child: SizedBox(
                  height: 2.6.h,
                  child: Row(
                    children: [
                      for (int i = 0; i < _ticks; i++)
                        Expanded(
                          child: Container(
                            margin: EdgeInsets.symmetric(horizontal: 0.25.w),
                            decoration: BoxDecoration(
                              color: i < lit
                                  ? (reached ? _kOnline : _kBlue)
                                  : _kLine,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: NxSpace.sm),
              Text(
                _groupedInt(steps),
                style: NxType.heading.copyWith(
                  color: _kInk,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One tile of the «health monitor» grid: label and icon, the figure and
/// its unit (or «ما في بيانات»), a status line, and a vertical gauge at the
/// end that fills only when there is a goal to fill toward.
class _MonitorTile extends StatelessWidget {
  const _MonitorTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.status,
    required this.color,
    required this.onTap,
    this.unit,
    this.statusColor,
    this.fill,
    this.image,
  });

  final DuoIcon icon;

  /// A photoreal icon from assets/icons, drawn instead of [icon] when given.
  final String? image;
  final String label;
  final String? value;
  final String? unit;
  final String status;
  final Color? statusColor;
  final double? fill;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasValue = value != null;
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Container(
        height: 15.h.clamp(118.0, 150.0).toDouble(),
        padding: EdgeInsets.all(NxSpace.sm + NxSpace.xxs),
        decoration: _softCard,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (image != null)
                        // Faded, like the glyph, until there is a reading.
                        Opacity(
                          opacity: hasValue ? 1 : 0.55,
                          child: AppIcon(image!, size: NxIconSize.lg, tintable: false),
                        )
                      else
                        AppGlyph(
                          icon,
                          size: NxIconSize.sm,
                          color: hasValue
                              ? color
                              : _kMuted.withValues(alpha: 0.5),
                        ),
                      SizedBox(width: NxSpace.xxs),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NxType.body.copyWith(
                            color: _kMuted,
                            fontWeight: NxType.emphasis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  if (hasValue)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text.rich(
                        TextSpan(
                          text: value,
                          style: _number,
                          children: [
                            if (unit != null)
                              TextSpan(text: ' $unit', style: _unit),
                          ],
                        ),
                        maxLines: 1,
                      ),
                    )
                  else
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        L.t('No data', 'ما في بيانات'),
                        maxLines: 1,
                        style: NxType.title.copyWith(
                          color: _kMuted.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                  SizedBox(height: NxSpace.xxs),
                  Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _label.copyWith(
                      color: hasValue ? (statusColor ?? _kMuted) : _kMuted,
                      fontWeight: statusColor != null && hasValue
                          ? NxType.emphasis
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: NxSpace.xs),
            // The gauge: a soft capsule, filled from the bottom.
            Container(
              width: 3.4.w,
              padding: EdgeInsets.all(0.6.w),
              decoration: BoxDecoration(
                color: _kFill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: LayoutBuilder(
                builder: (context, c) => Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    height: c.maxHeight * (fill ?? 0),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
