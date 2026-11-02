import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../providers/intro_week_provider.dart';

/// «أسبوع التعرّف» on the workout tab while it runs: what it is, and how far
/// along. Gone by itself once the first week is done (intro_week.dart).
///
/// [embedded]: a note inside the «خطتك» card rather than a card between
/// cards.
class IntroWeekCard extends ConsumerWidget {
  const IntroWeekCard({super.key, this.embedded = false});

  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final intro = ref.watch(introWeekProvider);
    if (!intro.active) return const SizedBox.shrink();
    return Container(
      margin: embedded ? null : EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.6.h),
      padding: EdgeInsets.all(embedded ? 3.4.w : 4.w),
      decoration: BoxDecoration(
        color: Ax.blueBg,
        borderRadius: BorderRadius.circular(embedded ? 3.5.w : 4.w),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppGlyph(PhosphorIconsDuotone.compass, color: Ax.blueText, size: 20.sp),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.t('Intro week · ${intro.done} of ${intro.total}',
                      'أسبوع التعرّف · ${intro.done} من ${intro.total}'),
                  style: TextStyle(
                    fontSize: embedded ? 14.sp : 15.sp,
                    fontWeight: FontWeight.w900,
                    color: embedded ? Ax.blueText : Ax.ink,
                  ),
                ),
                SizedBox(height: 0.4.h),
                Text(
                  L.t(
                    'Easy weights to start — no max testing. After each set, log your reps and how many you had left. From next week your weights come from what you actually did.',
                    'أوزان مريحة للبداية — بدون اختبار أقصى وزن. بعد كل جولة سجّل التكرارات وكم تكرار كان ضايلك. من الأسبوع الجاي أوزانك بتنحسب من أدائك الحقيقي.',
                  ),
                  style: TextStyle(
                    fontSize: embedded ? 12.5.sp : 13.5.sp,
                    color: Ax.inkSoft,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
