import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../providers/exercise_prefs_provider.dart';

/// For the gym's staff: exercises members reported as "not at this gym".
/// At [kMissingVotesToHide] reports an exercise leaves every plan the app
/// makes in the gym; "It's here" clears the reports and brings it back.
class GymMissingExercisesTile extends ConsumerWidget {
  const GymMissingExercisesTile({super.key, required this.gymId});

  final String gymId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(gymMissingExercisesProvider).asData?.value ??
        const <MissingExercise>[];
    final hidden = list.where((m) => m.hidden).length;
    return InkWell(
      borderRadius: BorderRadius.circular(4.w),
      onTap: () => _showSheet(context),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.storefront,
                color: Ax.orangeText,
                size: 16.sp,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L.t('Exercises not at the gym', 'تمارين مش موجودة بالنادي'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.ink,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    list.isEmpty
                        ? L.t('No reports from members',
                            'ما في بلاغات من اللاعبين')
                        : L.t(
                            '${list.length} reported · $hidden hidden from plans',
                            '${list.length} بلاغ · $hidden مخفي من الخطط'),
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: Ax.muted,
                    ),
                  ),
                ],
              ),
            ),
            AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true, color: Ax.faint, size: 18.sp),
          ],
        ),
      ),
    );
  }

  void _showSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) => _MissingSheet(gymId: gymId),
    );
  }
}

class _MissingSheet extends ConsumerWidget {
  const _MissingSheet({required this.gymId});

  final String gymId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(gymMissingExercisesProvider).asData?.value ??
        const <MissingExercise>[];
    final repo = ref.read(gymMissingRepositoryProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: 80.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              L.t('Not at the gym', 'مش موجود بالنادي'),
              style: TextStyle(
                fontSize: 18.sp,
                fontWeight: FontWeight.w900,
                color: Ax.ink,
              ),
            ),
            SizedBox(height: 0.6.h),
            Text(
              L.t(
                'Members report these while training. At $kMissingVotesToHide reports, the app stops putting it in plans here. If you have the equipment, tap "It\'s here".',
                'اللاعبين بيبلّغوا عنهم وهني بيتمرنوا. لما يوصل $kMissingVotesToHide بلاغات، التطبيق بيبطّل يحطه بالخطط بالنادي. إذا الجهاز موجود، اكبس «موجود».',
              ),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
                color: Ax.muted,
                height: 1.4,
              ),
            ),
            SizedBox(height: 2.h),
            if (list.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 3.h),
                child: Text(
                  L.t('No reports yet.', 'ما في بلاغات لهلأ.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.sp, color: Ax.muted),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final m in list)
                      Container(
                        margin: EdgeInsets.only(bottom: 1.h),
                        padding: EdgeInsets.symmetric(
                          horizontal: 3.6.w,
                          vertical: 1.2.h,
                        ),
                        decoration: BoxDecoration(
                          color: Ax.ground,
                          borderRadius: BorderRadius.circular(3.6.w),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    cleanExerciseName(m.name),
                                    style: TextStyle(
                                      fontSize: 14.sp,
                                      fontWeight: FontWeight.w800,
                                      color: Ax.ink,
                                    ),
                                  ),
                                  SizedBox(height: 0.3.h),
                                  Text(
                                    m.hidden
                                        ? L.t(
                                            '${m.votes} reports · hidden from plans',
                                            '${m.votes} بلاغ · مخفي من الخطط')
                                        : L.t(
                                            '${m.votes} of $kMissingVotesToHide reports',
                                            '${m.votes} من $kMissingVotesToHide بلاغات'),
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w700,
                                      color: m.hidden ? Ax.danger : Ax.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: () => repo.clear(gymId, m.slug),
                              style: TextButton.styleFrom(
                                foregroundColor: Ax.goodText,
                                textStyle: TextStyle(
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              child: Text(L.t("It's here", 'موجود')),
                            ),
                          ],
                        ),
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

/// The list of exercises members reported missing, for hosts that present
/// it their own way (the desktop admin program shows it in a side panel).
Widget gymMissingExercisesSheet(String gymId) => _MissingSheet(gymId: gymId);
