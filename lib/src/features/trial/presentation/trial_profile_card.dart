import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/trial_info.dart';

/// «تجربة NEXUS» on the profile: when it ends and what it includes.
/// Nothing for any account that is not on a trial.
class TrialProfileCard extends ConsumerWidget {
  const TrialProfileCard({super.key, this.margin});
  final EdgeInsetsGeometry? margin;

  static String _date(DateTime d) =>
      '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final t = (user?.isTrialAccount ?? false) ? user!.trial : null;
    if (t == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final left = t.daysLeft(now);
    final end = t.endsAt;
    final line = switch ((t.status, end)) {
      (TrialStatus.active, final DateTime e) =>
        L.t("Trial ends ${_date(e)}${left != null ? ' · $left days left' : ''}", 'تنتهي التجربة ${_date(e)}${left != null ? ' · باقي $left يوم' : ''}'),
      (TrialStatus.approved, _) => L.t('The trial (${t.days} days) starts from your first sign-in', 'تبدأ مدة التجربة (${t.days} يوم) من أول دخول'),
      _ => TrialStatus.label(t.status),
    };
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        margin: margin,
        padding: EdgeInsets.all(4.w),
        decoration: Hp.card,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            AppGlyph(PhosphorIconsDuotone.hourglassHigh, color: Hp.orangeText, size: 18.sp),
            SizedBox(width: 2.w),
            Text(L.t('NEXUS trial', 'تجربة NEXUS'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
          ]),
          SizedBox(height: 1.h),
          Text(line, style: TextStyle(fontSize: 14.sp, color: Hp.inkSoft)),
          if (t.features.isNotEmpty) ...[
            SizedBox(height: 1.h),
            Wrap(spacing: 1.5.w, runSpacing: 0.8.h, children: [
              for (final f in t.features)
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.4.h),
                  decoration: BoxDecoration(
                    color: Hp.orangeBg,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(TrialFeature.labels[f] ?? f,
                      style: TextStyle(
                          fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.orangeText)),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}
