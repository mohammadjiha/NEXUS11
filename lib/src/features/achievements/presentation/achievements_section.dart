import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/design/nexus_tokens.dart';
import '../../../core/widgets/pressable.dart';
import '../../auth/data/auth_repository.dart';
import '../../buddy/data/buddy_repository.dart';
import '../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../smart_workout/providers/exercise_media_provider.dart';
import '../models/achievement.dart';
import 'achievement_art.dart';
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
    buddyGoal:
        buddy != null &&
            buddy.active &&
            !buddy.once &&
            buddy.togetherThisWeek(now) >= buddy.target
        ? buddy.target
        : 0,
  );
}

/// The profile's achievements summary: a count, «عرض», and the first few
/// badges as overlapping 3D renders. «عرض» opens the full list in a sheet,
/// where each one still makes a share card.
class AchievementsSummaryCard extends ConsumerWidget {
  const AchievementsSummaryCard({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = _earned(context, ref);
    if (list.isEmpty) return const SizedBox.shrink();
    final shown = list.take(4).toList();
    final bubble = 14.w;
    // Each circle tucks under the next by a quarter of its width.
    final step = bubble * 0.72;

    return Pressable(
      onTap: () => openAchievementsSheet(context),
      child: Container(
        margin: margin,
        padding: EdgeInsets.all(NxSpace.md),
        decoration: BoxDecoration(
          color: Hp.surface,
          borderRadius: NxRadius.lgAll,
          border: Border.all(color: Hp.line),
          boxShadow: Hp.cardShadow,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(L.t('My achievements', 'إنجازاتي'), style: Hp.title),
                  SizedBox(height: NxSpace.xxs),
                  Text(
                    L.isAr
                        ? '${list.length} ${list.length == 1 ? 'مفتوح' : 'مفتوحة'}'
                        : '${list.length} unlocked',
                    style: Hp.caption,
                  ),
                  SizedBox(height: NxSpace.sm),
                  Row(
                    children: [
                      Text(
                        L.t('View all', 'عرض الكل'),
                        style: Hp.body.copyWith(
                          fontWeight: NxType.emphasis,
                          color: Hp.orangeText,
                        ),
                      ),
                      SizedBox(width: NxSpace.xs),
                      AppGlyph(
                        PhosphorIconsDuotone.arrowRight,
                        matchTextDirection: true,
                        size: NxIconSize.sm,
                        color: Hp.orangeText,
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
                  for (var i = shown.length - 1; i >= 0; i--)
                    PositionedDirectional(
                      end: step * i,
                      child: Container(
                        width: bubble,
                        height: bubble,
                        padding: EdgeInsets.all(bubble * 0.14),
                        decoration: BoxDecoration(
                          color: achievementArt(shown[i]).soft,
                          shape: BoxShape.circle,
                          border: Border.all(color: Hp.surface, width: 3),
                        ),
                        child: AchievementArtImage(shown[i], size: bubble),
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

/// Opens «إنجازاتي» as a sheet that fits its content, up to most of the
/// screen.
Future<void> openAchievementsSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: const AchievementsSection(sheet: true),
      ),
    );

/// «إنجازاتي»: what the player has reached, each one a tap away from a
/// share card. Hidden until there is at least one.
class AchievementsSection extends ConsumerWidget {
  const AchievementsSection({super.key, this.margin, this.sheet = false});

  final EdgeInsetsGeometry? margin;

  /// Drawn as a bottom sheet: a grab handle and top corners only.
  final bool sheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = _earned(context, ref);
    if (list.isEmpty) return const SizedBox.shrink();
    final radius = Radius.circular(7.w);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: Hp.ground,
        borderRadius: sheet
            ? BorderRadius.vertical(top: radius)
            : BorderRadius.all(radius),
        border: sheet ? null : Border.all(color: Hp.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sheet)
            Center(
              child: Container(
                margin: EdgeInsets.only(top: 1.2.h),
                width: 11.w,
                height: 5,
                decoration: BoxDecoration(
                  color: Hp.faint,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 1.6.h),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            L.t('My achievements', 'إنجازاتي'),
                            style: TextStyle(
                              fontSize: 18.sp,
                              fontWeight: FontWeight.w700,
                              color: Hp.ink,
                            ),
                          ),
                          SizedBox(width: 2.w),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.4.w,
                              vertical: 0.3.h,
                            ),
                            decoration: BoxDecoration(
                              color: Hp.orangeBg,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '${list.length}',
                              style: TextStyle(
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w700,
                                color: Hp.orangeText,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 0.4.h),
                      Text(
                        L.t(
                          'Tap one to make a card and share it.',
                          'اكبس على إنجاز وسوّي منه بطاقة تشاركها.',
                        ),
                        style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: GridView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 3.h),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 3.w,
                crossAxisSpacing: 3.w,
                mainAxisExtent: 19.h,
              ),
              itemCount: list.length,
              itemBuilder: (c, i) => _AchievementTile(
                achievement: list[i],
                onTap: () => openAchievementCard(context, list[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One achievement in the grid: its 3D render on a soft glow of its
/// colour, the kind as a tag, and a short title.
class _AchievementTile extends StatelessWidget {
  const _AchievementTile({required this.achievement, required this.onTap});

  final Achievement achievement;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = achievement;
    final art = achievementArt(a);
    final r = BorderRadius.circular(5.w);
    return Pressable(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: r,
          color: Hp.surface,
          border: Border.all(color: Hp.line),
          boxShadow: Hp.cardShadow,
        ),
        child: ClipRRect(
          borderRadius: r,
          child: Stack(
            children: [
              // A wash of the achievement's colour behind the render.
              PositionedDirectional(
                top: -8.w,
                start: -8.w,
                child: Container(
                  width: 34.w,
                  height: 34.w,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [art.soft, art.soft.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(3.4.w),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AchievementArtImage(a, size: 16.w),
                        const Spacer(),
                        Container(
                          width: 8.w,
                          height: 8.w,
                          decoration: const BoxDecoration(
                            color: Hp.fill,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.ios_share_rounded,
                            size: 4.2.w,
                            color: Hp.ink,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 2.2.w,
                        vertical: 0.25.h,
                      ),
                      decoration: BoxDecoration(
                        color: art.soft,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        a.tag(ar: L.isAr),
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                          color: Color.lerp(art.accent, Hp.ink, 0.35),
                        ),
                      ),
                    ),
                    SizedBox(height: 0.7.h),
                    Text(
                      a.title(ar: L.isAr),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w700,
                        color: Hp.ink,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
