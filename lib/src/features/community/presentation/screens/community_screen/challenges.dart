part of '../community_screen.dart';

extension _Challenges on CommunityScreen {
  Widget _buildFirebaseChallengeBanner(
    Challenge challenge,
    BuildContext context,
  ) {
    final daysLeft = challenge.endDate
        ?.difference(DateTime.now())
        .inDays
        .clamp(0, 999);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: Hp.ink,
        borderRadius: BorderRadius.circular(4.5.w),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 2.w,
                height: 2.w,
                decoration: const BoxDecoration(
                  color: Hp.danger,
                  shape: BoxShape.circle,
                ),
              ),
              SizedBox(width: 2.w),
              Text(
                daysLeft == null
                    ? 'active_challenge_upper'.tr(context)
                    : "${'active_challenge_upper'.tr(context)} · $daysLeft ${'days_left_upper'.tr(context)}",
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white.withValues(alpha: 0.6),
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          Text(
            challenge.title,
            style: TextStyle(
              fontSize: 19.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 0.5.h),
          Text(
            challenge.description,
            style: TextStyle(
              fontSize: 12.5.sp,
              color: Colors.white.withValues(alpha: 0.6),
              height: 1.4,
            ),
          ),
          SizedBox(height: 2.h),
          Container(
            height: 1.h,
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 0.45,
              child: Container(
                decoration: BoxDecoration(
                  color: Hp.good,
                  borderRadius: BorderRadius.circular(2.w),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChallenges(
    BuildContext context,
    WidgetRef ref,
    String gymId,
    UserModel? userModel,
  ) {
    final challengesAsync = ref.watch(challengesStreamProvider(gymId));

    return challengesAsync.when(
      loading: () => const SkeletonListPage(count: 5),
      error: (e, st) =>
          Center(child: Text("${'error_loading_challenges'.tr(context)}$e")),
      data: (challenges) {
        if (challenges.isEmpty) {
          return Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8.w),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppGlyph(
                    PhosphorIconsDuotone.trophy,
                    size: 42.sp,
                    color: Hp.line,
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    'no_challenges_yet'.tr(context),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 1.h),
                  Text(
                    _canCreateChallenge(userModel?.role)
                        ? 'use_add_to_create_challenge'.tr(context)
                        : 'gym_team_can_add_challenges'.tr(context),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return ListView.separated(
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 12.h),
          itemCount: challenges.length,
          separatorBuilder: (context, separatorIndex) =>
              SizedBox(height: 1.5.h),
          itemBuilder: (context, index) {
            final challenge = challenges[index];
            return Container(
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(3.w),
                border: Border.all(color: Hp.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AppGlyph(
                        PhosphorIconsDuotone.trophy,
                        size: 18.sp,
                        color: Hp.orangeText,
                      ),
                      SizedBox(width: 2.w),
                      Expanded(
                        child: Text(
                          challenge.title,
                          style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w900,
                            color: Hp.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 1.h),
                  Text(
                    challenge.description,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      height: 1.4,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 1.5.h),
                  Text(
                    "${'by_prefix'.tr(context)}${challenge.createdByName} · ${_ago(challenge.createdAt)}",
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Hp.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  String _trophyLevelBadge(String level) {
    switch (level) {
      case 'bronze':  return '🥉';
      case 'silver':  return '🥈';
      case 'gold':    return '🥇';
      case 'diamond': return '💎';
      default:        return '';
    }
  }
}
