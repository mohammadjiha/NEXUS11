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

part 'bmi_detail_screen/band_legend.dart';
part 'bmi_detail_screen/number_sheet_state.dart';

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
