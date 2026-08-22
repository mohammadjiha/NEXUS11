import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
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

  static const _under = Color(0xFF2563EB);
  static const _normal = Color(0xFF141416);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(bodyMetricsProvider).value ?? BodyMetrics();
    final history = ref.watch(metricHistoryProvider).asData?.value ?? const [];
    final bmi = metrics.bmi;

    return MetricDetailScaffold(
      title: L.t('BMI Index', 'مؤشر الكتلة'),
      icon: Icons.monitor_weight_rounded,
      iconColor: kBrandOrange,
      value: bmi > 0 ? bmi.toStringAsFixed(1) : '--',
      unit: 'pt',
      caption: _verdict(bmi),
      children: [
        // ── Scale ────────────────────────────────────────────────────────────
        _BandScale(bmi: bmi),
        SizedBox(height: 3.h),

        // ── Calendar ─────────────────────────────────────────────────────────
        if (history.isEmpty)
          MetricEmptyState(
            icon: Icons.calendar_month_rounded,
            title: L.t('No history yet', 'لا سجلّ بعد'),
            body: L.t(
              'Every time your weight is updated, that day is added here. Your '
                  'history starts from your next weigh-in.',
              'في كل مرة يُحدَّث وزنك يُضاف ذلك اليوم هنا. يبدأ سجلّك من القياس القادم.',
            ),
          )
        else ...[
          _HistoryGrid(days: history),
          SizedBox(height: 2.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _legend(_under, L.t('Underweight', 'نقص وزن')),
              SizedBox(width: 4.w),
              _legend(_normal, L.t('Normal', 'طبيعي')),
              SizedBox(width: 4.w),
              _legend(kBrandOrange, L.t('Overweight', 'زيادة وزن')),
            ],
          ),
        ],

        SizedBox(height: 3.h),
        _row(L.t('Weight', 'الوزن'),
            metrics.weight > 0 ? '${metrics.weight.toStringAsFixed(1)} kg' : '--'),
        _row(L.t('Height', 'الطول'),
            metrics.height > 0 ? '${metrics.height.toStringAsFixed(0)} cm' : '--'),
        _row(L.t('Recorded days', 'الأيام المسجّلة'), '${history.length}'),
      ],
    );
  }

  static Color bandColor(BmiBand band) => switch (band) {
    BmiBand.under => _under,
    BmiBand.normal => _normal,
    BmiBand.over => kBrandOrange,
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

  static Widget _legend(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 2.2.w,
          height: 2.2.w,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        SizedBox(width: 1.4.w),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5.sp,
            fontWeight: FontWeight.w700,
            color: kMdMuted,
          ),
        ),
      ],
    );
  }

  static Widget _row(String label, String value) {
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
        ],
      ),
    );
  }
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
                    alignment: Alignment.center,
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
                          _seg(5, kBrandOrange),
                          _seg(5, kBrandOrange.withValues(alpha: 0.55),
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
                    fontSize: 10.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
