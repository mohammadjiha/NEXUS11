import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/design/nexus_tokens.dart';
import '../../../core/widgets/pressable.dart';
import '../../auth/data/auth_repository.dart';
import '../../buddy/data/buddy_repository.dart';
import '../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../smart_workout/providers/exercise_media_provider.dart';
import '../models/achievement.dart';
import 'achievement_card_screen.dart';

/// What the signed-in player has reached. Empty until they are loaded.
List<Achievement> _earned(BuildContext context, WidgetRef ref) {
  final me = ref.watch(currentUserModelProvider).asData?.value;
  if (me == null) return const [];
  final lang = Localizations.localeOf(context).languageCode;
  final buddy = ref.watch(myBuddyProvider);
  final now = DateTime.now();
  return earnedAchievements(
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
}

/// The profile's achievements summary: a count, «عرض», and the first few
/// badges as overlapping circles. «عرض» opens the full list in a sheet,
/// where each one still makes a share card.
class AchievementsSummaryCard extends ConsumerWidget {
  const AchievementsSummaryCard({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  static const _tints = [Ax.orangeBg, Ax.blueBg, Ax.goodBg, Ax.dangerBg];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = _earned(context, ref);
    if (list.isEmpty) return const SizedBox.shrink();
    final shown = list.take(4).toList();
    final bubble = 15.w;
    // Each circle tucks under the next by a quarter of its width.
    final step = bubble * 0.72;

    return Pressable(
      onTap: () => _openAll(context),
      child: Container(
        margin: margin,
        padding: EdgeInsets.all(NxSpace.md),
        decoration: BoxDecoration(
          color: Ax.surface,
          borderRadius: NxRadius.lgAll,
          border: Border.all(color: Ax.line, width: 1.5),
          boxShadow: const [
            BoxShadow(color: Ax.line, offset: Offset(0, 3)),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L.t('My achievements', 'إنجازاتي'),
                    style: Ax.title,
                  ),
                  SizedBox(height: NxSpace.xxs),
                  Text(
                    L.isAr
                        ? '${list.length} ${list.length == 1 ? 'مفتوح' : 'مفتوحة'}'
                        : '${list.length} unlocked',
                    style: Ax.caption,
                  ),
                  SizedBox(height: NxSpace.sm),
                  Row(
                    children: [
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: NxIconSize.sm,
                        color: Ax.ink,
                      ),
                      SizedBox(width: NxSpace.xs),
                      Text(
                        L.t('View', 'عرض'),
                        style: Ax.body.copyWith(fontWeight: NxType.emphasis),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(
              width: bubble + step * (shown.length - 1),
              height: bubble,
              child: Stack(
                children: [
                  for (var i = 0; i < shown.length; i++)
                    PositionedDirectional(
                      end: step * i,
                      child: Container(
                        width: bubble,
                        height: bubble,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _tints[i % _tints.length],
                          shape: BoxShape.circle,
                          border: Border.all(color: Ax.surface, width: 3),
                        ),
                        child: Text(
                          shown[i].emoji,
                          style: TextStyle(fontSize: 19.sp),
                        ),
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

  void _openAll(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Padding(
        padding: EdgeInsets.all(NxSpace.md),
        child: const AchievementsSection(),
      ),
    );
  }
}

/// «إنجازاتي» on the profile: what the player has reached, each one a tap
/// away from a share card. Hidden until there is at least one.
class AchievementsSection extends ConsumerWidget {
  const AchievementsSection({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = _earned(context, ref);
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
