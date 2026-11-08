import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../providers/metric_history_provider.dart';
import '../widgets/metric_detail_scaffold.dart';

/// BMI, its category, and a calendar of past readings.
///
/// The calendar can only show days the app recorded. Weight used to live in a
/// single document that each save overwrote, so nothing before the release that
/// added metricHistory exists to plot — the grid starts empty and fills in one
/// weigh-in at a time. The empty state says that outright rather than leaving
/// the player to wonder whether it's broken.
class BmiDetailScreen extends ConsumerWidget {
  const BmiDetailScreen({super.key});

  // Four bands, four meanings: blue under, GREEN normal (it was black —
  // "healthy" in the colour of nothing), orange over, red obese (it was a
  // faded orange, one step from "over").
  static const _under = Ax.blue;
  static const _normal = Ax.good;
  static const _over = Ax.orange;
  static const _obese = Ax.danger;

  /// Exposed so _BandLegend can name the same colours the bar paints — one
  /// source, so the dot beside "Normal" can never drift from the segment.
  static const underColor = _under;
  static const normalColor = _normal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(bodyMetricsProvider).value ?? const BodyMetrics();
    final history = ref.watch(metricHistoryProvider).asData?.value ?? const [];
    final bmi = metrics.bmi;

    return MetricDetailScaffold(
      title: L.t('BMI Index', 'مؤشر الكتلة'),
      icon: PhosphorIconsDuotone.scales,
      iconColor: Hp.orangeText,
      value: bmi > 0 ? bmi.toStringAsFixed(1) : '--',
      // BMI has no unit; the "pt" that was here read as "points".
      unit: '',
      caption: _verdict(bmi),
      children: [
        // ── Scale ────────────────────────────────────────────────────────────
        _BandScale(bmi: bmi),
        SizedBox(height: 2.4.h),

        // What the number is, before anything is asked of it.
        //
        // The page opened on a bare "21.8 pt" and a coloured bar. "pt" is not
        // a unit of anything — BMI is dimensionless — and nothing said what
        // was being measured or against what. A number nobody can interpret
        // is decoration.
        _explainer(context),
        SizedBox(height: 2.h),

        // The four bands, named, with their ranges, and the player's own one
        // marked. This replaces three legend dots that carried a colour and a
        // word but never a number — and that omitted obesity entirely, even
        // though the bar drew it.
        _BandLegend(bmi: bmi),
        SizedBox(height: 2.h),

        // The healthy weight range for THIS player's height.
        //
        // "You are in a healthy range" is a verdict; this is the arithmetic
        // behind it, in the unit they actually weigh themselves in. Only shown
        // when a height exists, because without one there is nothing to
        // compute from.
        if (metrics.height > 0) ...[
          _healthyWeightCard(metrics.height, metrics.weight),
          SizedBox(height: 2.h),
        ],

        SizedBox(height: 1.h),

        // ── Calendar ─────────────────────────────────────────────────────────
        if (history.isEmpty)
          MetricEmptyState(
            icon: PhosphorIconsDuotone.calendar,
            title: L.t('No history yet', 'لا سجلّ بعد'),
            body: L.t(
              'Every time your weight is updated, that day is added here. Your '
                  'history starts from your next weigh-in.',
              'في كل مرة يُحدَّث وزنك يُضاف ذلك اليوم هنا. يبدأ سجلّك من القياس القادم.',
            ),
          )
        else
          _HistoryGrid(days: history),

        SizedBox(height: 3.h),
        // Logging lives HERE, on the page that shows what logging produces.
        //
        // The only way to record a weight used to be the "Edit profile" sheet
        // in Settings — six fields (height, age, goal, gender, level) to write
        // one number. That is why the history below is empty: the cost of
        // adding a point was out of all proportion to the point.
        _LogWeightButton(metrics: metrics),
        SizedBox(height: 3.h),
        _row(L.t('Weight', 'الوزن'),
            metrics.weight > 0 ? '${metrics.weight.toStringAsFixed(1)} kg' : '--'),
        _row(
          L.t('Height', 'الطول'),
          metrics.height > 0 ? '${metrics.height.toStringAsFixed(0)} cm' : '--',
          // Height is a correction, not a daily question — so it is editable
          // from its own row rather than being asked for at every weigh-in.
          onEdit: () => _showHeightSheet(context, ref, metrics),
        ),
        _row(L.t('Recorded days', 'الأيام المسجّلة'), '${history.length}'),
      ],
    );
  }

  static Color bandColor(BmiBand band) => switch (band) {
    BmiBand.under => _under,
    BmiBand.normal => _normal,
    BmiBand.over => _over,
    BmiBand.unknown => kMdLine,
  };

  static String _verdict(double bmi) {
    if (bmi <= 0) {
      return L.t(
        'Add your height and weight to see this.',
        'أضف طولك ووزنك ليظهر هذا.',
      );
    }
    if (bmi < 18.5) return L.t('You are underweight.', 'وزنك أقل من الطبيعي.');
    if (bmi < 25) return L.t('You are in a healthy range.', 'وزنك ضمن المدى الصحي.');
    if (bmi < 30) return L.t('You are slightly overweight.', 'وزنك زائد قليلاً.');
    return L.t('You are overweight.', 'وزنك زائد.');
  }

  /// Two sentences: what the number is, and what it is not.
  ///
  /// The second half matters more here than in a general health app. This is a
  /// GYM app — a player carrying real muscle can read "overweight" while being
  /// nothing of the sort, because BMI only knows total mass and height. Saying
  /// so is not a disclaimer; it is the difference between a useful number and
  /// a discouraging one.
  static Widget _explainer(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: kMdFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppGlyph(PhosphorIconsDuotone.info, size: 16.sp, color: kMdInk),
              SizedBox(width: 2.w),
              Text(
                L.t('What is this number?', 'ما هو هذا الرقم؟'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: kMdInk,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.2.h),
          Text(
            L.t(
              'Body Mass Index — your weight divided by your height squared. '
                  'It places your weight against your height on a standard '
                  'scale, which is what the bar above shows.',
              'مؤشر كتلة الجسم — وزنك مقسوماً على مربّع طولك. بيقيس وزنك '
                  'نسبةً لطولك على مقياس موحّد، وهو المقياس المرسوم فوق.',
            ),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w500,
              color: kMdMuted,
              height: 1.6,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            L.t(
              'It does not tell muscle from fat. If you train with weights, '
                  'expect it to read higher than your build suggests.',
              'لا يفرّق بين العضل والدهن. إذا كنت تتمرّن بالأثقال، توقّع أن '
                  'يقرأ أعلى مما يوحي به شكل جسمك.',
            ),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w600,
              color: kMdInk,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }

  /// The weight range that would put this player in the healthy band.
  ///
  /// Inverts the BMI formula at 18.5 and 24.9 for their own height, so the
  /// verdict at the top of the page stops being an opinion and becomes two
  /// numbers on the scale they already stand on.
  static Widget _healthyWeightCard(double heightCm, double weightKg) {
    final m = heightCm / 100;
    final low = 18.5 * m * m;
    final high = 24.9 * m * m;
    final inRange = weightKg >= low && weightKg <= high;
    final delta = weightKg < low ? low - weightKg : weightKg - high;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: kMdFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L.t('Healthy range for your height',
                'المدى الصحي لطولك'),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w600,
              color: kMdMuted,
            ),
          ),
          SizedBox(height: 0.6.h),
          Directionality(
            // A range reads low → high in both languages.
            textDirection: TextDirection.ltr,
            child: Text(
              '${low.toStringAsFixed(1)} – ${high.toStringAsFixed(1)} kg',
              style: TextStyle(
                fontSize: 19.sp,
                fontWeight: FontWeight.w800,
                color: kMdInk,
                letterSpacing: -0.4,
              ),
              strutStyle: StrutStyle(
                fontSize: 19.sp,
                height: 1.2,
                forceStrutHeight: true,
              ),
            ),
          ),
          if (weightKg > 0) ...[
            SizedBox(height: 0.8.h),
            Text(
              inRange
                  ? L.t('Your weight is inside this range.',
                      'وزنك داخل هذا المدى.')
                  : weightKg < low
                      ? L.t(
                          '${delta.toStringAsFixed(1)} kg below the range.',
                          'أقل من المدى بـ${delta.toStringAsFixed(1)} كغم.')
                      : L.t(
                          '${delta.toStringAsFixed(1)} kg above the range.',
                          'أعلى من المدى بـ${delta.toStringAsFixed(1)} كغم.'),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: inRange ? Hp.goodText : Hp.warn,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Widget _row(String label, String value, {VoidCallback? onEdit}) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.6.h),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w600,
                color: kMdMuted,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w800,
              color: kMdInk,
            ),
          ),
          if (onEdit != null) ...[
            SizedBox(width: 2.w),
            GestureDetector(
              onTap: onEdit,
              behavior: HitTestBehavior.opaque,
              child: AppGlyph(
                PhosphorIconsDuotone.pencilSimple,
                size: 14.sp,
                color: Hp.orangeText,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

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

class _NumberSheetState extends State<_NumberSheet> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);
  String _error = '';
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final parsed = double.tryParse(_controller.text.trim());
    if (parsed == null || parsed < widget.min || parsed > widget.max) {
      setState(() => _error = L.t(
            'Enter a value between ${widget.min.toStringAsFixed(0)} and '
                '${widget.max.toStringAsFixed(0)}.',
            'أدخل قيمة بين ${widget.min.toStringAsFixed(0)} و'
                '${widget.max.toStringAsFixed(0)}.',
          ));
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      await widget.onSave(parsed);
      if (mounted) Navigator.pop(context);
    } catch (caught) {
      logIgnoredError(caught, 'player.bmi_detail_screen');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            L.t('Could not save. Try again.', 'تعذّر الحفظ. حاول مرة أخرى.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 5.5.w,
        right: 5.5.w,
        top: 2.h,
        // Lifts the sheet clear of the keyboard, which otherwise covers the
        // save button on every phone.
        bottom: MediaQuery.of(context).viewInsets.bottom + 3.h,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 11.w,
              height: 0.55.h,
              decoration: BoxDecoration(
                color: kMdLine,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          SizedBox(height: 3.h),
          Text(
            widget.title,
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.w800,
              color: kMdInk,
              letterSpacing: -0.3,
            ),
          ),
          if (widget.note != null) ...[
            SizedBox(height: 0.8.h),
            Text(
              widget.note!,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w500,
                color: kMdMuted,
                height: 1.5,
              ),
            ),
          ],
          SizedBox(height: 2.5.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            decoration: BoxDecoration(
              color: kMdFill,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: widget.decimals,
                    ),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _save(),
                    cursorColor: Hp.orange,
                    style: TextStyle(
                      fontSize: 22.sp,
                      fontWeight: FontWeight.w800,
                      color: kMdInk,
                    ),
                    decoration: InputDecoration(
                      // AppTheme's global inputDecorationTheme fills every
                      // field white; that would paint over the container's
                      // own fill.
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: '0',
                      hintStyle: TextStyle(
                        fontSize: 22.sp,
                        fontWeight: FontWeight.w800,
                        color: kMdLine,
                      ),
                      contentPadding: EdgeInsets.symmetric(vertical: 1.8.h),
                    ),
                  ),
                ),
                Text(
                  widget.unit,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: kMdMuted,
                  ),
                ),
              ],
            ),
          ),
          if (_error.isNotEmpty) ...[
            SizedBox(height: 1.2.h),
            Text(
              _error,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
                color: Hp.danger,
              ),
            ),
          ],
          SizedBox(height: 3.h),
          GestureDetector(
            onTap: _saving ? null : _save,
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: 1.9.h),
              decoration: BoxDecoration(
                color: _saving ? kMdLine : Hp.orange,
                borderRadius: BorderRadius.circular(99),
              ),
              alignment: Alignment.center,
              child: _saving
                  ? SizedBox(
                      width: 5.w,
                      height: 5.w,
                      child: const CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Hp.onOrange,
                      ),
                    )
                  : Text(
                      L.t('Save', 'حفظ'),
                      style: TextStyle(
                        fontSize: 14.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.onOrange,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
