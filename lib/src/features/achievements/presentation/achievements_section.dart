import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../auth/data/auth_repository.dart';
import '../../buddy/data/buddy_repository.dart';
import '../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../smart_workout/providers/exercise_media_provider.dart';
import '../models/achievement.dart';
import 'achievement_card_screen.dart';

/// «إنجازاتي» on the profile: what the player has reached, each one a tap
/// away from a share card. Hidden until there is at least one.
class AchievementsSection extends ConsumerWidget {
  const AchievementsSection({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    if (me == null) return const SizedBox.shrink();
    final lang = Localizations.localeOf(context).languageCode;
    final buddy = ref.watch(myBuddyProvider);
    final now = DateTime.now();
    final list = earnedAchievements(
      sessions: me.totalSessionsCompleted,
      longestStreak: me.longestStreak,
      trophyLevel: me.trophyLevel,
      records: me.personalRecords ?? const {},
      exerciseLabel: (n) =>
          ref.read(exerciseByNameProvider(n))?.localizedName(lang) ??
          cleanExerciseName(n),
      buddyGoal: buddy != null &&
              buddy.active &&
              !buddy.once &&
              buddy.togetherThisWeek(now) >= buddy.target
          ? buddy.target
          : 0,
    );
    if (list.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: margin,
      padding: EdgeInsets.fromLTRB(4.w, 1.6.h, 4.w, 1.2.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Ax.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(L.t('My achievements', 'إنجازاتي'),
              style: TextStyle(
                  fontSize: 16.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
          SizedBox(height: 0.3.h),
          Text(
            L.t('Tap one to make a card to share.',
                'اكبس على إنجاز لتعمل بطاقة وتشاركها.'),
            style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
          ),
          SizedBox(height: 1.h),
          SizedBox(
            height: 13.h,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: list.length,
              separatorBuilder: (_, _) => SizedBox(width: 2.5.w),
              itemBuilder: (c, i) {
                final a = list[i];
                return InkWell(
                  borderRadius: BorderRadius.circular(3.5.w),
                  onTap: () => openAchievementCard(context, a),
                  child: Container(
                    width: 34.w,
                    padding: EdgeInsets.all(3.w),
                    decoration: BoxDecoration(
                      color: Ax.ink,
                      borderRadius: BorderRadius.circular(3.5.w),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(a.emoji, style: TextStyle(fontSize: 19.sp)),
                        const Spacer(),
                        Text(
                          a.headline(ar: L.isAr),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              height: 1.3),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
