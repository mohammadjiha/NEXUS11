import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../services/exercise_alternatives.dart';

/// What the player said in «هذا التمرين ما بناسبني».
class NotForMeChoice {
  const NotForMeChoice(this.reason, {this.region = ''});
  final NotForMe reason;

  /// For [NotForMe.pain]: the sore area (a [PainRegion] id), or '' when it
  /// is somewhere else.
  final String region;

  bool get permanent => reason != NotForMe.today;
}

/// Asks WHY before offering a replacement — the reason decides what comes
/// first (easier, a different movement…) and what the app remembers.
///
/// [allowToday] — the "just today" option; not offered in the plan preview,
/// where there is no "today". [coachPlan] — a coach's plan: nothing is
/// removed from it, the coach is told the reason instead.
Future<NotForMeChoice?> askNotForMe(
  BuildContext context, {
  required String exerciseLabel,
  bool allowToday = true,
  bool coachPlan = false,
}) {
  return showModalBottomSheet<NotForMeChoice>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
    ),
    builder: (_) => _NotForMeSheet(
      exerciseLabel: exerciseLabel,
      allowToday: allowToday,
      coachPlan: coachPlan,
    ),
  );
}

/// Remembers [choice] for the player's own plan: the exercise leaves it for
/// good (until they bring it back in Settings), and for pain the sore area is
/// rested for two weeks. "Just today" and a coach's plan change nothing here.
Future<void> rememberNotForMe(
  WidgetRef ref,
  String uid,
  String exerciseName,
  NotForMeChoice choice, {
  bool coachPlan = false,
}) async {
  final reason = excludeReasonFor(choice.reason);
  if (coachPlan || reason == null) return;
  final prefs = ref.read(exercisePrefsRepositoryProvider);
  await prefs.exclude(uid, exerciseName, reason: reason, region: choice.region);
  if (choice.reason == NotForMe.pain && choice.region.isNotEmpty) {
    await prefs.avoidRegion(uid, choice.region);
  }
}

/// The reason in words — for the coach's notice and the snackbar.
String notForMeLabel(NotForMe r) => switch (r) {
      NotForMe.today => L.t('Just today', 'بس اليوم'),
      NotForMe.missing => L.t("The equipment isn't here", 'الجهاز مش موجود'),
      NotForMe.pain => L.t('It hurts', 'الحركة بتوجعني'),
      NotForMe.hard => L.t('Too hard', 'صعب عليّ'),
      NotForMe.dislike => L.t("I don't like it", 'ما بحبه'),
    };

class _NotForMeSheet extends StatefulWidget {
  const _NotForMeSheet({
    required this.exerciseLabel,
    required this.allowToday,
    required this.coachPlan,
  });
  final String exerciseLabel;
  final bool allowToday;
  final bool coachPlan;

  @override
  State<_NotForMeSheet> createState() => _NotForMeSheetState();
}

class _NotForMeSheetState extends State<_NotForMeSheet> {
  /// Picked "it hurts": the sheet asks where before closing.
  bool _askingWhere = false;

  Widget _option(DuoIcon icon, NotForMe r, {String? hint}) => Padding(
        padding: EdgeInsets.only(bottom: 1.h),
        child: InkWell(
          borderRadius: BorderRadius.circular(3.5.w),
          onTap: () => r == NotForMe.pain
              ? setState(() => _askingWhere = true)
              : Navigator.pop(context, NotForMeChoice(r)),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(3.5.w),
            ),
            child: Row(
              children: [
                AppGlyph(icon, size: 19.sp, color: Hp.orangeText),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        notForMeLabel(r),
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                      if (hint != null)
                        Text(
                          hint,
                          style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final permanentNote = widget.coachPlan
        ? L.t('Your coach is told why.', 'مدربك رح يعرف السبب.')
        : L.t(
            'It leaves your plan for good, and a fitting one for the same muscle takes its place. You can bring it back in Settings.',
            'بيطلع من خطتك دايماً، وبيحلّ محلّه تمرين بناسبك لنفس العضلة. بترجّعه من الإعدادات.',
          );
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _askingWhere
                ? L.t('Where does it hurt?', 'وين بتوجعك؟')
                : L.t("This exercise doesn't suit me", 'هالتمرين ما بناسبني'),
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.4.h),
          Text(
            widget.exerciseLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5.sp, color: Hp.muted),
          ),
          SizedBox(height: 2.h),
          if (_askingWhere) ...[
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: [
                for (final r in kPainRegions)
                  ActionChip(
                    label: Text(L.isAr ? r.ar : r.en,
                        style: TextStyle(fontSize: 14.sp)),
                    onPressed: () => Navigator.pop(
                      context,
                      NotForMeChoice(NotForMe.pain, region: r.id),
                    ),
                  ),
                ActionChip(
                  label: Text(L.t('Somewhere else', 'مكان ثاني'),
                      style: TextStyle(fontSize: 14.sp)),
                  onPressed: () => Navigator.pop(
                    context,
                    const NotForMeChoice(NotForMe.pain),
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.6.h),
            Text(
              L.t(
                "The app doesn't diagnose pain. The movements that load this area rest for two weeks; if it keeps hurting, see a specialist.",
                'التطبيق ما بيشخّص الألم. الحركات اللي بتضغط على هالمنطقة بترتاح أسبوعين، وإذا ضل الوجع راجع مختص.',
              ),
              style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.45),
            ),
          ] else ...[
            if (widget.allowToday)
              _option(PhosphorIconsDuotone.calendarCheck, NotForMe.today,
                  hint: L.t('Your plan stays as it is', 'خطتك بتضل متل ما هي')),
            _option(PhosphorIconsDuotone.storefront, NotForMe.missing),
            _option(PhosphorIconsDuotone.bandaids, NotForMe.pain),
            _option(PhosphorIconsDuotone.trendDown, NotForMe.hard,
                hint: L.t('An easier one for the same muscle',
                    'تمرين أسهل لنفس العضلة')),
            _option(PhosphorIconsDuotone.thumbsDown, NotForMe.dislike),
            SizedBox(height: 0.6.h),
            Text(
              permanentNote,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }
}
