import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../../wearables/providers/wearables_provider.dart';
import '../../providers/dashboard_providers.dart';
import '../widgets/metric_detail_scaffold.dart';
import 'macro_detail_screen.dart';
import 'player_dashboard_screen.dart' show nutritionTodayProvider;

/// Calories eaten, over time.
///
/// The reference screen says "Burn 250 calorie left", which mixes intake with
/// expenditure. Both numbers exist here — intake from nutrition_history,
/// expenditure from the watch's ACTIVE_ENERGY_BURNED — so the caption states
/// which is which instead of blurring them into one figure.
class CalorieDetailScreen extends ConsumerStatefulWidget {
  const CalorieDetailScreen({super.key});

  @override
  ConsumerState<CalorieDetailScreen> createState() =>
      _CalorieDetailScreenState();
}

class _CalorieDetailScreenState extends ConsumerState<CalorieDetailScreen> {
  KcalRange _range = KcalRange.week;

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(nutritionTodayProvider);
    final series = ref.watch(kcalSeriesProvider(_range));
    final burned = ref.watch(activeEnergyProvider).asData?.value ?? 0;

    final consumed = today['cKcal'] ?? 0;
    final target = today['tKcal'] ?? 0;
    final kcalUnit = 'kcal_upper'.tr(context).toLowerCase();

    final String caption;
    if (target <= 0) {
      caption = L.t(
        'No calorie target set yet.',
        'لا يوجد هدف سعرات محدّد بعد.',
      );
    } else if (consumed > target) {
      caption = L.t(
        '${consumed - target} over your target.',
        'تجاوزتَ هدفك بـ ${consumed - target} سعرة.',
      );
    } else {
      caption = L.t(
        '${target - consumed} left for today.',
        'بقي لك ${target - consumed} سعرة اليوم.',
      );
    }

    return MetricDetailScaffold(
      title: L.t('Calorie', 'السعرات'),
      icon: Icons.local_fire_department_rounded,
      iconColor: kBrandOrange,
      value: NumberFormat('#,##0').format(consumed),
      unit: kcalUnit,
      caption: caption,
      children: [
        // ── Chart ────────────────────────────────────────────────────────────
        if (series.isEmpty)
          MetricEmptyState(
            icon: Icons.restaurant_menu_rounded,
            title: L.t('Nothing logged yet', 'لم تُسجَّل وجبات بعد'),
            body: L.t(
              'Tick meals off in your nutrition plan and this chart fills in.',
              'علّم وجباتك في خطة التغذية وسيمتلئ هذا الرسم.',
            ),
          )
        else
          Container(
            padding: EdgeInsets.fromLTRB(3.w, 3.h, 3.w, 2.h),
            decoration: BoxDecoration(
              color: kMdFill,
              borderRadius: BorderRadius.circular(5.w),
            ),
            child: SizedBox(
              height: 22.h,
              width: double.infinity,
              child: CustomPaint(
                painter: _CalorieAreaPainter(
                  values: series.points,
                  color: kBrandOrange,
                ),
              ),
            ),
          ),
        SizedBox(height: 2.h),

        MetricRangeTabs(
          selected: _range,
          onChanged: (r) => setState(() => _range = r),
        ),
        SizedBox(height: 3.h),

        // ── Totals ───────────────────────────────────────────────────────────
        _row(
          label: L.t('Eaten in this range', 'المستهلك في هذه المدة'),
          value: '${NumberFormat('#,##0').format(series.total)} $kcalUnit',
        ),
        _row(
          label: L.t("Today's target", 'هدف اليوم'),
          value: target > 0
              ? '${NumberFormat('#,##0').format(target)} $kcalUnit'
              : '--',
        ),
        _row(
          label: L.t('Burned today', 'المحروق اليوم'),
          // 0 here means "no watch connected", not "you burned nothing" — the
          // app cannot measure expenditure without one, so it says so.
          value: burned > 0
              ? '${NumberFormat('#,##0').format(burned)} $kcalUnit'
              : L.t('No device', 'لا يوجد جهاز'),
          dim: burned <= 0,
        ),

        SizedBox(height: 1.h),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const MacroDetailScreen()),
          ),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
            decoration: BoxDecoration(
              color: kMdFill,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Row(
              children: [
                Icon(Icons.pie_chart_rounded, size: 16.sp, color: kBrandOrange),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(
                    L.t('Macro breakdown', 'توزيع الماكروز'),
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                      color: kMdInk,
                    ),
                  ),
                ),
                Icon(
                  // Mirrors itself under an RTL Directionality.
                  Icons.arrow_forward_ios_rounded,
                  size: 12.sp,
                  color: kMdMuted,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _row({
    required String label,
    required String value,
    bool dim = false,
  }) {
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
              color: dim ? kMdMuted : kMdInk,
            ),
          ),
        ],
      ),
    );
  }
}

/// Filled line chart with a callout on the highest day.
class _CalorieAreaPainter extends CustomPainter {
  _CalorieAreaPainter({required this.values, required this.color});

  final List<int> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxValue = values.reduce((a, b) => a > b ? a : b).toDouble();
    if (maxValue <= 0) return;

    // Room at the top for the peak callout bubble.
    const topPad = 26.0;
    final plotHeight = size.height - topPad;

    if (values.length == 1) {
      canvas.drawCircle(
        Offset(size.width / 2, topPad + plotHeight / 2),
        4,
        Paint()..color = color,
      );
      return;
    }

    final dx = size.width / (values.length - 1);
    double yFor(int v) => topPad + plotHeight * (1 - v / maxValue) * 0.92 + 4;

    final line = Path()..moveTo(0, yFor(values.first));
    for (var i = 1; i < values.length; i++) {
      line.lineTo(dx * i, yFor(values[i]));
    }

    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.32),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // ── Peak callout ─────────────────────────────────────────────────────────
    var peak = 0;
    for (var i = 1; i < values.length; i++) {
      if (values[i] > values[peak]) peak = i;
    }
    final peakPoint = Offset(dx * peak, yFor(values[peak]));

    canvas.drawCircle(peakPoint, 5, Paint()..color = Colors.white);
    canvas.drawCircle(peakPoint, 3.4, Paint()..color = color);

    final tp = TextPainter(
      text: TextSpan(
        text: NumberFormat('#,##0').format(values[peak]),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final bubble = Rect.fromCenter(
      center: Offset(peakPoint.dx, peakPoint.dy - 18),
      width: tp.width + 16,
      height: tp.height + 10,
    );
    // Keep the bubble inside the canvas when the peak is at either edge.
    final shift = bubble.left < 0
        ? -bubble.left
        : (bubble.right > size.width ? size.width - bubble.right : 0.0);
    final placed = bubble.shift(Offset(shift, 0));

    canvas.drawRRect(
      RRect.fromRectAndRadius(placed, const Radius.circular(8)),
      Paint()..color = color,
    );
    tp.paint(
      canvas,
      Offset(placed.center.dx - tp.width / 2, placed.center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _CalorieAreaPainter old) {
    if (old.color != color || old.values.length != values.length) return true;
    for (var i = 0; i < values.length; i++) {
      if (old.values[i] != values[i]) return true;
    }
    return false;
  }
}
