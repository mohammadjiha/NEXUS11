import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../auth/data/auth_repository.dart';
import '../data/buddy_repository.dart';

/// «رفيق الالتزام» in one line, on the community and profile screens: an
/// invitation to start, an invite waiting, or this week's two counts. Players
/// only — opens the buddy screen.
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
      line = L.t('Invite a player you know — cheer each other on',
          'ادعُ لاعب بتعرفه — وشجّعوا بعض');
    } else if (p.pending) {
      final other = p.nameOf(p.otherOf(me));
      title = L.t('Workout buddy', 'رفيق الالتزام');
      line = p.invitedBy == me
          ? L.t('Waiting for $other', 'بانتظار موافقة $other')
          : L.t('$other invited you — tap to answer',
              '$other دعاك — اكبس لترد');
    } else {
      final other = p.otherOf(me);
      title = L.t('With ${p.nameOf(other)}', 'مع ${p.nameOf(other)}');
      final theirs = (p.hideProgress[other] ?? false)
          ? (p.doneToday(other, now) ? '💪' : '—')
          : '${p.progressOf(other, now)}/${p.target}';
      line = L.t(
        'You ${p.progressOf(me, now)}/${p.target} · ${p.nameOf(other)} $theirs',
        'إنت ${p.progressOf(me, now)}/${p.target} · ${p.nameOf(other)} $theirs',
      );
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
            border: Border.all(color: Ax.line),
          ),
          child: Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(
                  color: Ax.orangeBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: Icon(Icons.handshake_rounded,
                    color: Ax.orangeText, size: 17.sp),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 14.5.sp,
                            fontWeight: FontWeight.w900,
                            color: Ax.ink)),
                    SizedBox(height: 0.2.h),
                    Text(line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w600,
                            color: Ax.muted)),
                  ],
                ),
              ),
              Icon(Icons.chevron_left_rounded, color: Ax.faint, size: 18.sp),
            ],
          ),
        ),
      ),
    );
  }
}
