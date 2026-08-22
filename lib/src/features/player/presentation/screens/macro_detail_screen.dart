import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../providers/dashboard_providers.dart';
import '../widgets/metric_detail_scaffold.dart';

/// Macro split over a range, from the grams daily_meal_plan_screen already
/// records per day.
///
/// The reference legend reads Fat / Protein / Carbs / **Macro**, which is a
/// category error — fat, protein and carbs ARE the macros, so the fourth bar
/// has nothing distinct to measure. This shows the three real ones.
class MacroDetailScreen extends ConsumerStatefulWidget {
  const MacroDetailScreen({super.key});

  @override
  ConsumerState<MacroDetailScreen> createState() => _MacroDetailScreenState();
}

class _MacroDetailScreenState extends ConsumerState<MacroDetailScreen> {
  KcalRange _range = KcalRange.month;

  static const _fatColor = Color(0xFF141416);
  static const _carbColor = Color(0xFF2563EB);

  @override
  Widget build(BuildContext context) {
    final totals = ref.watch(macroTotalsProvider(_range));
    final gUnit = L.t('g', 'غ');

    final bars = <_Bar>[
      _Bar(
        label: L.t('Fat', 'دهون'),
        grams: totals.fat,
        share: totals.share(totals.fat),
        color: _fatColor,
        icon: Icons.opacity_rounded,
      ),
      _Bar(
        label: L.t('Protein', 'بروتين'),
        grams: totals.protein,
        share: totals.share(totals.protein),
        color: kBrandOrange,
        icon: Icons.egg_alt_rounded,
      ),
      _Bar(
        label: L.t('Carbs', 'كربوهيدرات'),
        grams: totals.carbs,
        share: totals.share(totals.carbs),
        color: _carbColor,
        icon: Icons.bakery_dining_rounded,
      ),
    ];

    return MetricDetailScaffold(
      title: L.t('Macro Stats', 'الماكروز'),
      icon: Icons.pie_chart_rounded,
      iconColor: kBrandOrange,
      value: '${totals.total}',
      unit: gUnit,
      caption: totals.isEmpty
          ? L.t('Nothing logged in this range.', 'لا تسجيل في هذه المدة.')
          : L.t(
              'Across ${totals.days} logged day(s).',
              'خلال ${totals.days} يوماً مسجّلاً.',
            ),
      children: [
        MetricRangeTabs(
          selected: _range,
          onChanged: (r) => setState(() => _range = r),
          ranges: const [
            KcalRange.week,
            KcalRange.month,
            KcalRange.year,
            KcalRange.all,
          ],
        ),
        SizedBox(height: 3.h),

        if (totals.isEmpty)
          MetricEmptyState(
            icon: Icons.restaurant_menu_rounded,
            title: L.t('No macros yet', 'لا ماكروز بعد'),
            body: L.t(
              'Macros are recorded when you tick meals off your plan.',
              'تُسجَّل الماكروز عندما تعلّم وجباتك في خطتك.',
            ),
          )
        else ...[
          // ── Bars ───────────────────────────────────────────────────────────
          SizedBox(
            height: 26.h,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < bars.length; i++) ...[
                  if (i > 0) SizedBox(width: 3.w),
                  Expanded(child: _BarColumn(bar: bars[i])),
                ],
              ],
            ),
          ),
          SizedBox(height: 3.h),

          // ── Legend ─────────────────────────────────────────────────────────
          for (final bar in bars)
            Padding(
              padding: EdgeInsets.only(bottom: 1.6.h),
              child: Row(
                children: [
                  Container(
                    width: 2.6.w,
                    height: 2.6.w,
                    decoration: BoxDecoration(
                      color: bar.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  SizedBox(width: 2.6.w),
                  Expanded(
                    child: Text(
                      bar.label,
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w700,
                        color: kMdInk,
                      ),
                    ),
                  ),
                  Text(
                    '${bar.grams}$gUnit',
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                      color: kMdInk,
                    ),
                  ),
                ],
              ),
            ),

          SizedBox(height: 1.h),
          Text(
            // Without this the 9-vs-4 kcal/g difference silently misleads:
            // a fat bar half the height of the carb bar is still the larger
            // share of the day's energy.
            L.t(
              'Shares are by weight. Fat carries 9 kcal per gram against 4 for '
                  'protein and carbs, so its share of your calories is larger '
                  'than it looks here.',
              'النسب بالوزن. الدهون ٩ سعرات لكل غرام مقابل ٤ للبروتين '
                  'والكربوهيدرات، فحصّتها من سعراتك أكبر مما تبدو هنا.',
            ),
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: FontWeight.w500,
              color: kMdMuted,
              height: 1.6,
            ),
          ),
        ],
      ],
    );
  }
}

class _Bar {
  const _Bar({
    required this.label,
    required this.grams,
    required this.share,
    required this.color,
    required this.icon,
  });

  final String label;
  final int grams;
  final double share;
  final Color color;
  final IconData icon;
}

/// One column: a full-height track with the coloured bar sitting at its bottom.
class _BarColumn extends StatelessWidget {
  const _BarColumn({required this.bar});

  final _Bar bar;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: kMdFill,
        borderRadius: BorderRadius.circular(4.w),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          FractionallySizedBox(
            widthFactor: 1,
            // Floor of 0.18 so a small share still has room for its label and
            // icon; the percentage printed inside carries the exact value.
            heightFactor: bar.share <= 0
                ? 0.18
                : (bar.share).clamp(0.18, 1.0),
            child: Container(
              decoration: BoxDecoration(
                color: bar.color,
                borderRadius: BorderRadius.circular(4.w),
              ),
              padding: EdgeInsets.symmetric(vertical: 1.4.h),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(bar.icon, size: 17.sp, color: Colors.white),
                  Text(
                    '${(bar.share * 100).round()}%',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
