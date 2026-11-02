import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/pressable.dart';
import '../../providers/dashboard_providers.dart';

// The player palette, under the names these screens already use.
const Color kMdInk = Ax.ink;
const Color kMdMuted = Ax.muted;
const Color kMdFill = Ax.fill;
const Color kMdLine = Ax.line;

/// Shared chrome for the four metric-detail screens (BMI, hydration, calories,
/// macros).
///
/// They differ only in what sits under the headline, so the back bar, the big
/// value and the caption live here once. The reference design puts a settings
/// gear opposite the back button on every one of these screens; there is
/// nothing for it to open, so it is left out rather than shipped as a button
/// that does nothing.
class MetricDetailScaffold extends StatelessWidget {
  const MetricDetailScaffold({
    super.key,
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.unit,
    required this.caption,
    required this.children,
  });

  final String title;
  final DuoIcon icon;
  final Color iconColor;

  /// The headline number, already formatted.
  final String value;
  final String unit;

  /// The sentence under the headline.
  final String caption;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
              child: Row(
                children: [
                  Pressable(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 11.w,
                      height: 11.w,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: Ax.cardShadow,
                      ),
                      // Mirrors itself under an RTL Directionality.
                      child: AppGlyph(
                        PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                        size: 15.sp,
                        color: kMdInk,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w900,
                        color: kMdInk,
                      ),
                    ),
                  ),
                  // Balances the back button so the title stays centred.
                  SizedBox(width: 11.w),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                // Not the PrimaryScrollController. These screens are
                // pushed on top of other scrollables that are still
                // mounted; sharing a controller hands the new page the
                // old page's scroll offset.
                primary: false,
                padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 4.h),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppGlyph(icon, size: 20.sp, color: iconColor),
                        SizedBox(width: 2.w),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text.rich(
                              TextSpan(
                                text: value,
                                style: TextStyle(
                                  fontSize: 34.sp,
                                  fontWeight: FontWeight.w900,
                                  color: kMdInk,
                                  letterSpacing: -1.5,
                                  height: 1,
                                ),
                                children: [
                                  TextSpan(
                                    text: ' $unit',
                                    style: TextStyle(
                                      fontSize: 17.sp,
                                      fontWeight: FontWeight.w700,
                                      color: kMdMuted,
                                      letterSpacing: 0,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 1.2.h),
                    Text(
                      caption,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w600,
                        color: kMdMuted,
                      ),
                    ),
                    SizedBox(height: 3.h),
                    ...children,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The 1d / 1w / 1m / All strip, shared by the calorie and BMI screens.
///
/// Pinned to LTR: the labels are a left-to-right time axis in Latin script, and
/// under the app's RTL Directionality the row came out reversed — "All" first,
/// "1d" last — which reads as a different control.
class MetricRangeTabs extends StatelessWidget {
  const MetricRangeTabs({
    super.key,
    required this.selected,
    required this.onChanged,
    // No 1d by default, for the same reason the dashboard dropped it: these
    // charts plot one point per day, so a single-day window is a lone dot.
    // A screen that genuinely wants it can still pass it in `ranges`.
    this.ranges = const [
      KcalRange.week,
      KcalRange.month,
      KcalRange.year,
      KcalRange.all,
    ],
  });

  final KcalRange selected;
  final ValueChanged<KcalRange> onChanged;
  final List<KcalRange> ranges;

  static const _labels = <KcalRange, String>{
    KcalRange.day: '1d',
    KcalRange.week: '1w',
    KcalRange.month: '1m',
    KcalRange.year: '1y',
    KcalRange.all: 'All',
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(1.2.w),
      decoration: BoxDecoration(
        color: kMdFill,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            for (final range in ranges)
              Expanded(
                child: Pressable(
                  onTap: () => onChanged(range),
                  // The same segmented control as the home screen: the
                  // chosen span is a white pill on the track. The solid
                  // black pill was the darkest thing on these pages.
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: EdgeInsets.symmetric(vertical: 1.1.h),
                    decoration: BoxDecoration(
                      color: selected == range ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(3.w),
                      boxShadow: selected == range ? Ax.cardShadow : const [],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _labels[range] ?? '',
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w800,
                        color: selected == range ? kMdInk : kMdMuted,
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

/// Empty state used whenever a screen has nothing to plot yet.
class MetricEmptyState extends StatelessWidget {
  const MetricEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  final DuoIcon icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(5.w),
      decoration: BoxDecoration(
        color: kMdFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Container(
            width: 16.w,
            height: 16.w,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: Ax.cardShadow,
            ),
            child: AppGlyph(icon, size: 22.sp, color: Ax.orangeText),
          ),
          SizedBox(height: 1.4.h),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w800,
              color: kMdInk,
            ),
          ),
          SizedBox(height: 0.8.h),
          Text(
            body,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w500,
              color: kMdMuted,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
