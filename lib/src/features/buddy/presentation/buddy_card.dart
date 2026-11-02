import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../auth/data/auth_repository.dart';
import '../data/buddy_repository.dart';
import '../models/buddy_pair.dart';

/// «رفيق الالتزام» in one line, on the community and profile screens: an
/// invitation to start, an invite waiting, what needs an answer, the next
/// session, or this week's sessions together. Players only — opens the buddy
/// screen.
class BuddyCard extends ConsumerWidget {
  const BuddyCard({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    if (user == null || user.role != 'player' || (user.gymId ?? '').isEmpty) {
      return const SizedBox.shrink();
    }
    final me = user.uid;
    final p = ref.watch(myBuddyProvider);
    final now = DateTime.now();
    final String title;
    final String line;
    if (p == null || p.status == 'ended') {
      title = L.t('Workout buddy', 'رفيق الالتزام');
      line = L.t(
        'Invite a player you know — cheer each other on',
        'ادعُ لاعب بتعرفه — وشجّعوا بعض',
      );
    } else if (p.pending) {
      final other = p.nameOf(p.otherOf(me));
      title = L.t('Workout buddy', 'رفيق الالتزام');
      line = p.invitedBy == me
          ? L.t('Waiting for $other', 'بانتظار موافقة $other')
          : L.t(
              '$other invited you — tap to answer',
              '$other دعاك — اكبس لترد',
            );
    } else {
      final other = p.otherOf(me);
      title = L.t('With ${p.nameOf(other)}', 'مع ${p.nameOf(other)}');
      final next = p.nextSession(now);
      if (p.checkInOpen && p.checkInVotes[me] == null) {
        line = L.t(
          'A private question for you — tap',
          'في سؤال خاص إلك — اكبس',
        );
      } else if (p.toConfirm(me, now) != null) {
        line = L.t('How did it go? Tap to say', 'كيف كان التمرين؟ اكبس وأكّد');
      } else if (p.plan != null && !p.agreed && p.plan!.by != me) {
        line = L.t(
          '${p.nameOf(other)} suggested a time — tap',
          '${p.nameOf(other)} اقترح موعد — اكبس',
        );
      } else if (next != null && !p.paused(now)) {
        final day = buddyDayKey(next) == buddyDayKey(now)
            ? L.t('Today', 'اليوم')
            : buddyDayLabel(buddyDayName(next));
        line = L.t(
          'Next: $day · ${buddyTimeLabel(p.plan!.time)}',
          'الموعد الجاي: $day · ${buddyTimeLabel(p.plan!.time)}',
        );
      } else if (p.once) {
        line = L.t(
          'One workout together — pick your day',
          'تمرين مشترك — اختاروا اليوم',
        );
      } else {
        line = L.t(
          'Together this week: ${p.togetherThisWeek(now)} of ${p.target}',
          'سوا هالأسبوع: ${p.togetherThisWeek(now)} من ${p.target}',
        );
      }
    }
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(4.w),
        onTap: () => context.push('/buddy'),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4.w),
            border: Border.all(color: Hp.line),
          ),
          child: Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(
                  color: Hp.orangeBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.handshake,
                  color: Hp.orangeText,
                  size: 17.sp,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.2.h),
                    Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.muted,
                      ),
                    ),
                  ],
                ),
              ),
              AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true, color: Hp.faint, size: 18.sp),
            ],
          ),
        ),
      ),
    );
  }
}
