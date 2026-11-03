import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../providers/exercise_prefs_provider.dart';

/// "Exercises I took out of my plan": every exercise that left the app's
/// plan (pain, not at the gym, removed by hand) and every sore area being
/// rested — each with a button to bring it back.
class ExcludedExercisesSheet extends ConsumerWidget {
  const ExcludedExercisesSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        builder: (_) => const ExcludedExercisesSheet(),
      );

  String _reasonLabel(ExcludedExercise e) {
    switch (e.reason) {
      case ExcludeReason.pain:
        final r = painRegionById(e.region);
        return r == null
            ? L.t('Pain', 'ألم')
            : L.t('Pain · ${r.en}', 'ألم · ${r.ar}');
      case ExcludeReason.missing:
        return L.t('Not at my gym', 'مش موجود بالنادي');
      case ExcludeReason.hard:
        return L.t('Too hard', 'صعب عليّ');
      case ExcludeReason.dislike:
        return L.t("Didn't like it", 'ما حبيته');
      default:
        return L.t('Removed by you', 'شلته إنت');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
    final prefs =
        ref.watch(exercisePrefsProvider).asData?.value ?? ExercisePrefs.empty;
    final repo = ref.read(exercisePrefsRepositoryProvider);
    final now = DateTime.now();
    final regions = [
      for (final e in prefs.avoidUntil.entries)
        if (e.value.isAfter(now) && painRegionById(e.key) != null)
          (region: painRegionById(e.key)!, until: e.value),
    ];
    final excluded = prefs.excluded.values.toList()
      ..sort((a, b) => (b.at ?? now).compareTo(a.at ?? now));
    final dateFmt = DateFormat('d/M');

    Widget restoreButton(VoidCallback onTap) => TextButton(
          onPressed: uid == null ? null : onTap,
          style: TextButton.styleFrom(
            foregroundColor: Ax.blueText,
            textStyle: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800),
          ),
          child: Text(L.t('Bring back', 'رجّعه')),
        );

    Widget row({
      required DuoIcon icon,
      required Color tint,
      required String title,
      required String sub,
      required VoidCallback onRestore,
    }) =>
        Container(
          margin: EdgeInsets.only(bottom: 1.h),
          padding: EdgeInsets.symmetric(horizontal: 3.6.w, vertical: 1.2.h),
          decoration: BoxDecoration(
            color: Ax.ground,
            borderRadius: BorderRadius.circular(3.6.w),
          ),
          child: Row(
            children: [
              AppGlyph(icon, size: 17.sp, color: tint),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.ink,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      sub,
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w600,
                        color: Ax.muted,
                      ),
                    ),
                  ],
                ),
              ),
              restoreButton(onRestore),
            ],
          ),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: 80.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              L.t('Taken out of my plan', 'تمارين شلتها من خطتي'),
              style: TextStyle(
                fontSize: 18.sp,
                fontWeight: FontWeight.w900,
                color: Ax.ink,
              ),
            ),
            SizedBox(height: 0.6.h),
            Text(
              L.t(
                'Your plan skips these and uses the next best exercise. Bring one back any time.',
                'خطتك ما بتحطهم، وبتحط بدالهم أقرب تمرين. بترجّع أي واحد وقت ما بدك.',
              ),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
                color: Ax.muted,
                height: 1.4,
              ),
            ),
            SizedBox(height: 2.h),
            if (regions.isEmpty && excluded.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 3.h),
                child: Text(
                  L.t(
                    'Nothing here. When an exercise hurts or isn\'t at your gym, it leaves your plan and shows up here.',
                    'ما في إشي. لما تمرين يوجعك أو ما يكون موجود بالنادي، بيطلع من خطتك وبيبين هون.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w600,
                    color: Ax.muted,
                    height: 1.5,
                  ),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final r in regions)
                      row(
                        icon: PhosphorIconsDuotone.bandaids,
                        tint: Ax.danger,
                        title: L.t('Resting: ${r.region.en}',
                            'راحة: ${r.region.ar}'),
                        sub: L.t('Its exercises are out until ${dateFmt.format(r.until)}',
                            'تماريّنها برّا الخطة لحد ${dateFmt.format(r.until)}'),
                        onRestore: () =>
                            repo.clearRegion(uid!, r.region.id),
                      ),
                    for (final e in excluded)
                      row(
                        icon: e.reason == ExcludeReason.missing
                            ? PhosphorIconsDuotone.storefront
                            : e.reason == ExcludeReason.pain
                                ? PhosphorIconsDuotone.bandaids
                                : PhosphorIconsDuotone.minusCircle,
                        tint: e.reason == ExcludeReason.pain
                            ? Ax.danger
                            : Ax.muted,
                        title: cleanExerciseName(e.name),
                        sub: _reasonLabel(e),
                        onRestore: () => repo.restore(uid!, e.name),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
