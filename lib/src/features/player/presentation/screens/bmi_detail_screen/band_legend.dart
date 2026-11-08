part of '../bmi_detail_screen.dart';

/// The four bands as named rows, each with its numeric range.
///
/// Replaces a row of three coloured dots. A dot and a word tell you a colour
/// means "normal"; they never tell you where normal ends, which is the only
/// thing somebody looking at their own number wants to know. And the dots
/// listed three bands while the bar drew four — obesity had a colour on the
/// scale and no name anywhere.
class _BandLegend extends StatelessWidget {
  const _BandLegend({required this.bmi});

  final double bmi;

  @override
  Widget build(BuildContext context) {
    final bands = <_Band>[
      _Band(BmiDetailScreen.underColor, L.t('Underweight', 'نقص وزن'),
          'under 18.5', 'أقل من 18.5', bmi > 0 && bmi < 18.5),
      _Band(BmiDetailScreen.normalColor, L.t('Normal', 'طبيعي'),
          '18.5 – 24.9', '18.5 – 24.9', bmi >= 18.5 && bmi < 25),
      _Band(BmiDetailScreen._over, L.t('Overweight', 'زيادة وزن'),
          '25 – 29.9', '25 – 29.9', bmi >= 25 && bmi < 30),
      _Band(BmiDetailScreen._obese, L.t('Obese', 'سمنة'),
          '30 and above', '30 فأعلى', bmi >= 30),
    ];

    return Column(
      children: [
        for (final band in bands)
          Container(
            margin: EdgeInsets.only(bottom: 0.8.h),
            padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.2.h),
            decoration: BoxDecoration(
              // Only the player's own band is filled. Filling all four would
              // be four highlights, which is none.
              color: band.isCurrent ? kMdFill : Colors.transparent,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Row(
              children: [
                Container(
                  width: 2.6.w,
                  height: 2.6.w,
                  decoration:
                      BoxDecoration(color: band.color, shape: BoxShape.circle),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(
                    band.label,
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight:
                          band.isCurrent ? FontWeight.w800 : FontWeight.w600,
                      color: band.isCurrent ? kMdInk : kMdMuted,
                    ),
                  ),
                ),
                if (band.isCurrent) ...[
                  Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 2.4.w, vertical: 0.3.h),
                    decoration: BoxDecoration(
                      color: Hp.ink,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      L.t('You', 'أنت'),
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                ],
                Directionality(
                  // Ranges read low → high in both languages.
                  textDirection: TextDirection.ltr,
                  child: Text(
                    L.isAr ? band.rangeAr : band.rangeEn,
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                      color: band.isCurrent ? kMdInk : kMdMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Band {
  const _Band(
    this.color,
    this.label,
    this.rangeEn,
    this.rangeAr,
    this.isCurrent,
  );

  final Color color;
  final String label;
  final String rangeEn;
  final String rangeAr;
  final bool isCurrent;
}

/// The WHO bands as one bar, with a marker at the player's position.
class _BandScale extends StatelessWidget {
  const _BandScale({required this.bmi});

  final double bmi;

  @override
  Widget build(BuildContext context) {
    // 15 to 35 covers every band worth drawing; beyond that the marker pins to
    // an end rather than running off the bar.
    const min = 15.0, max = 35.0;
    final position = bmi <= 0 ? null : ((bmi - min) / (max - min)).clamp(0.0, 1.0);

    return Column(
      children: [
        SizedBox(
          height: 3.h,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Align(
                    child: Directionality(
                      // The scale runs low → high left to right in both
                      // languages; mirroring it would put "overweight" on the
                      // side the eye reads as "less".
                      textDirection: TextDirection.ltr,
                      child: Row(
                        children: [
                          // Widths are the real band spans across 15–35.
                          _seg(3.5, BmiDetailScreen._under, isFirst: true),
                          _seg(6.5, BmiDetailScreen._normal),
                          _seg(5, BmiDetailScreen._over),
                          _seg(5, BmiDetailScreen._obese,
                              isLast: true),
                        ],
                      ),
                    ),
                  ),
                  if (position != null)
                    Positioned(
                      left: constraints.maxWidth * position - 1.5.w,
                      top: -0.6.h,
                      child: Container(
                        width: 3.w,
                        height: 3.w,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: kMdInk, width: 2.5),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        SizedBox(height: 1.h),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final tick in const ['15', '18.5', '25', '30', '35'])
                Text(
                  tick,
                  style: TextStyle(
                    fontSize: 10.sp,
                    fontWeight: FontWeight.w700,
                    color: kMdMuted,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _seg(
    double flex,
    Color color, {
    bool isFirst = false,
    bool isLast = false,
  }) {
    return Expanded(
      flex: (flex * 10).round(),
      child: Container(
        height: 1.4.h,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadiusDirectional.horizontal(
            start: Radius.circular(isFirst ? 99 : 0),
            end: Radius.circular(isLast ? 99 : 0),
          ),
        ),
      ),
    );
  }
}

/// Recorded days as a grid of colour-coded squares, newest last.
class _HistoryGrid extends StatelessWidget {
  const _HistoryGrid({required this.days});

  final List<MetricDay> days;

  @override
  Widget build(BuildContext context) {
    // Cap at the most recent 35 so the grid stays five rows of seven.
    final shown = days.length <= 35 ? days : days.sublist(days.length - 35);

    return Container(
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: kMdFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Wrap(
        spacing: 2.w,
        runSpacing: 2.w,
        alignment: WrapAlignment.center,
        children: [
          for (final day in shown)
            Tooltip(
              message: '${day.date.day}/${day.date.month} · '
                  '${day.weight.toStringAsFixed(1)}kg · '
                  '${day.bmi.toStringAsFixed(1)}',
              child: Container(
                width: 10.w,
                height: 10.w,
                decoration: BoxDecoration(
                  color: BmiDetailScreen.bandColor(day.band),
                  borderRadius: BorderRadius.circular(2.6.w),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${day.date.day}',
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w800,
                    // Navy on the orange day, white on the others.
                    color: day.band == BmiBand.over
                        ? Ax.onOrange
                        : Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Logging ──────────────────────────────────────────────────────────────────

/// "Log today's weight" — one field, one save.
///
/// Calls `updateWeight`, which already existed on BodyMetricsNotifier and which
/// nothing in the app had ever called. It writes body_composition AND appends
/// the dated document that metricHistoryProvider reads, so a single tap both
/// updates the number at the top of this page and adds a point to the grid.
class _LogWeightButton extends ConsumerWidget {
  const _LogWeightButton({required this.metrics});

  final BodyMetrics metrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GestureDetector(
      onTap: () => _showWeightSheet(context, ref, metrics),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: 1.9.h),
        decoration: BoxDecoration(
          color: Hp.orange,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppGlyph(PhosphorIconsDuotone.plus, color: Hp.onOrange, size: 18.sp),
            SizedBox(width: 2.5.w),
            Text(
              L.t("Log today's weight", 'سجّل وزن اليوم'),
              style: TextStyle(
                fontSize: 14.5.sp,
                fontWeight: FontWeight.w800,
                color: Hp.onOrange,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showWeightSheet(
  BuildContext context,
  WidgetRef ref,
  BodyMetrics metrics,
) {
  return _showNumberSheet(
    context: context,
    title: L.t("Today's weight", 'وزن اليوم'),
    // Only shown when it's missing: BMI cannot be computed without a height,
    // so the page would keep saying "--" no matter how many weights were
    // logged. Asking for it every time instead would be asking a question
    // whose answer never changes, which is how a field stops being read.
    note: metrics.height <= 0
        ? L.t(
            'Add your height from the row below so the index can be computed.',
            'أضف طولك من السطر أدناه ليُحسب المؤشر.',
          )
        : null,
    unit: 'kg',
    initial: metrics.weight > 0 ? metrics.weight.toStringAsFixed(1) : '',
    min: 20,
    max: 400,
    onSave: (value) =>
        ref.read(bodyMetricsProvider.notifier).updateWeight(value),
  );
}

Future<void> _showHeightSheet(
  BuildContext context,
  WidgetRef ref,
  BodyMetrics metrics,
) {
  return _showNumberSheet(
    context: context,
    title: L.t('Height', 'الطول'),
    unit: 'cm',
    initial: metrics.height > 0 ? metrics.height.toStringAsFixed(0) : '',
    min: 80,
    max: 260,
    decimals: false,
    // replaceEntireMetrics rather than updateProfileMetrics: the latter takes
    // all nine profile fields and would need every one of them restated here
    // just to move one. copyWith keeps the other eight exactly as they are.
    onSave: (value) => ref
        .read(bodyMetricsProvider.notifier)
        .replaceEntireMetrics(metrics.copyWith(height: value)),
  );
}

/// A bottom sheet holding exactly one number.
Future<void> _showNumberSheet({
  required BuildContext context,
  required String title,
  required String unit,
  required String initial,
  required double min,
  required double max,
  required Future<void> Function(double) onSave,
  String? note,
  bool decimals = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(7.w)),
    ),
    builder: (_) => _NumberSheet(
      title: title,
      unit: unit,
      initial: initial,
      min: min,
      max: max,
      onSave: onSave,
      note: note,
      decimals: decimals,
    ),
  );
}

/// A real StatefulWidget, not a StatefulBuilder with a controller created
/// outside it.
///
/// The first version built the TextEditingController in _showNumberSheet and
/// released it with `.whenComplete(controller.dispose)`. That future completes
/// the moment Navigator.pop is called — while the sheet is still animating out
/// and its TextField is still mounted and still listening. Tearing the
/// controller out from under a live field is what tripped
/// `'_dependents.isEmpty': is not true`.
///
/// Owning the controller here means Flutter decides when it dies: dispose()
/// runs after the field is gone, every time, with no ordering to reason about.
class _NumberSheet extends StatefulWidget {
  const _NumberSheet({
    required this.title,
    required this.unit,
    required this.initial,
    required this.min,
    required this.max,
    required this.onSave,
    this.note,
    this.decimals = true,
  });

  final String title;
  final String unit;
  final String initial;
  final double min;
  final double max;
  final Future<void> Function(double) onSave;
  final String? note;
  final bool decimals;

  @override
  State<_NumberSheet> createState() => _NumberSheetState();
}
