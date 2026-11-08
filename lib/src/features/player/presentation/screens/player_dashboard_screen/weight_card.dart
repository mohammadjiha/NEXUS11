part of '../player_dashboard_screen.dart';

/// Body weight, laid out like Bevel's «Today's stress»: a dot and a title,
/// three figures between hairlines, and a tick dial with the number in it.
///
/// Reads the same BodyMetrics fields the old weight card did and opens the
/// same profile screen.
class _WeightCard extends StatelessWidget {
  const _WeightCard({required this.metrics, required this.kgUnit});

  final BodyMetrics metrics;
  final String kgUnit;

  @override
  Widget build(BuildContext context) {
    final hasWeight = metrics.weight > 0;
    final hasDelta = hasWeight && metrics.previousWeight > 0;
    final delta = hasDelta ? metrics.weight - metrics.previousWeight : 0.0;
    final hasChange = hasWeight && metrics.initialWeight > 0;
    final change = hasChange ? metrics.weight - metrics.initialWeight : 0.0;

    String signed(double v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)}';
    // Down is the usual goal, but not everyone's: colour says direction
    // only, blue for down and orange for up, never red or green.
    Color tone(double v) => v == 0 ? _kInk : (v < 0 ? _kBlueText : _kAccentInk);

    return Pressable(
      scale: 0.98,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
      ),
      child: Container(
        padding: EdgeInsets.all(NxSpace.md),
        decoration: _softCard,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 2.4.w,
                        height: 2.4.w,
                        decoration: const BoxDecoration(
                          color: _kBlue,
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: NxSpace.xs),
                      Expanded(
                        child: Text(
                          'dash_body_weight'.tr(context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NxType.heading.copyWith(color: _kInk),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    hasWeight
                        ? 'dash_updated'.tr(context)
                        : L.t('Add your weight', 'سجّل وزنك'),
                    style: _label.copyWith(
                      color: hasWeight ? _kMuted : _kBlueText,
                      fontWeight: hasWeight ? null : NxType.emphasis,
                    ),
                  ),
                  SizedBox(height: NxSpace.md),
                  IntrinsicHeight(
                    child: Row(
                      children: [
                        _figure(
                          hasWeight ? metrics.weight.toStringAsFixed(1) : '—',
                          L.t('Now', 'الحالي'),
                          _kInk,
                        ),
                        const VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: _kLine,
                        ),
                        _figure(
                          hasDelta ? signed(delta) : '—',
                          L.t('Last change', 'آخر تغيير'),
                          tone(delta),
                        ),
                        const VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: _kLine,
                        ),
                        _figure(
                          hasChange ? signed(change) : '—',
                          L.t('Since start', 'من البداية'),
                          tone(change),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: NxSpace.sm),
            SizedBox(
              width: 24.w,
              height: 24.w,
              child: CustomPaint(
                // No goal weight is stored, so the dial is not filled to a
                // value: the ticks are a frame for the number, in body blue.
                painter: const _TickDialPainter(
                  fraction: 1,
                  color: _kBlue,
                  faded: true,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        hasWeight ? metrics.weight.toStringAsFixed(1) : '—',
                        style: _number.copyWith(fontSize: NxType.title.fontSize),
                      ),
                      Text(
                        kgUnit,
                        style: _unit.copyWith(color: _kBlueText),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _figure(String value, String label, Color color) => Expanded(
    child: Padding(
      padding: EdgeInsetsDirectional.only(start: NxSpace.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              textDirection: TextDirection.ltr,
              style: NxType.title.copyWith(
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _label),
        ],
      ),
    ),
  );
}
