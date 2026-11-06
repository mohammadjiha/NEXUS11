part of '../community_screen.dart';

extension _Leaderboard on CommunityScreen {
  Widget _buildLeaderboard(
    BuildContext context,
    WidgetRef ref,
    String gymId,
    UserModel? userModel,
  ) {
    // Local state: 0 = Overall, 1 = Strength
    final isStrength = ref.watch(_leaderboardModeProvider);
    final leaderboardAsync = isStrength
        ? ref.watch(strengthLeaderboardStreamProvider(gymId))
        : ref.watch(leaderboardStreamProvider(gymId));

    return Column(
      children: [
        // ── Toggle ────────────────────────────────────────────────────────
        Container(
          color: Colors.white,
          padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.2.h),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => ref.read(_leaderboardModeProvider.notifier).toggle(false),
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.h),
                    decoration: BoxDecoration(
                      color: !isStrength
                          ? Hp.ink
                          : Hp.fill,
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Text(
                      L.t('Global Rank', 'الرانك العام'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: !isStrength ? Colors.white : _kOffLabel,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: GestureDetector(
                  onTap: () => ref.read(_leaderboardModeProvider.notifier).toggle(true),
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.h),
                    decoration: BoxDecoration(
                      color: isStrength
                          ? Hp.ink
                          : Hp.fill,
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Text(
                      L.t('Strength Rank', 'رانك القوة'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: isStrength ? Colors.white : _kOffLabel,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // ── List ──────────────────────────────────────────────────────────
        Expanded(
          child: leaderboardAsync.when(
            loading: () => const SkeletonListPage(count: 5),
            error: (e, st) => Center(
              child: Text(
                'error_loading_rankings'.tr(context),
                style: TextStyle(fontSize: 14.sp, color: Hp.muted),
              ),
            ),
            data: (users) {
              if (users.isEmpty) {
                return Center(
                  child: Text(
                    'no_players_yet'.tr(context),
                    style: TextStyle(fontSize: 14.sp, color: Hp.muted),
                  ),
                );
              }
              return ListView.builder(
                padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 12.h),
                itemCount: users.length,
                itemBuilder: (context, index) {
                  final user   = users[index];
                  final name   = _displayUserName(user, context);
                  final score  = isStrength ? user.strengthPoints : user.trophies;
                  final badge  = _trophyLevelBadge(user.trophyLevel);
                  final isCurrentUser = user.uid == userModel?.uid;

                  // Gold, silver and bronze stay as literals on purpose: they
                  // are medal colours, not theme colours. Replacing them with
                  // brand orange would make the top three indistinguishable
                  // from each other.
                  Color rankColor;
                  String rankPrefix = '#${index + 1}';
                  if (index == 0) {
                    rankColor = const Color(0xFFD4A017); // gold
                    rankPrefix = '1';
                  } else if (index == 1) {
                    rankColor = const Color(0xFF9A9AA0); // silver
                    rankPrefix = '2';
                  } else if (index == 2) {
                    rankColor = const Color(0xFFB07040); // bronze
                    rankPrefix = '3';
                  } else {
                    rankColor = Hp.ink;
                  }

                  final card = Container(
                    margin: EdgeInsets.only(bottom: 1.5.h),
                    padding: EdgeInsets.all(4.w),
                    decoration: BoxDecoration(
                      color: isCurrentUser ? Hp.orange.withValues(alpha: 0.10) : Colors.white,
                      borderRadius: BorderRadius.circular(3.w),
                      border: Border.all(
                        color: isCurrentUser
                            ? Hp.orange
                            : Hp.line,
                        width: isCurrentUser ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 8.w,
                          child: Text(
                            rankPrefix,
                            style: TextStyle(
                              fontSize: index < 3 ? 18.sp : 14.sp,
                              fontWeight: FontWeight.w900,
                              color: rankColor,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        SizedBox(width: 3.w),
                        UserAvatar(
                          size: 10.w,
                          photoUrl: user.photoUrl,
                          avatarId: user.avatarId,
                          // name[0] on an empty name threw here too.
                          initials: name.trim().isEmpty
                              ? ''
                              : String.fromCharCode(
                                  name.trim().runes.first,
                                ).toUpperCase(),
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: isCurrentUser
                                      ? FontWeight.w900
                                      : FontWeight.w700,
                                  color: Hp.ink,
                                ),
                              ),
                              if (badge.isNotEmpty)
                                Padding(
                                  padding: EdgeInsetsDirectional.only(start: 1.w),
                                  child: AppGlyph.emoji(badge, size: 14.sp),
                                ),
                            ],
                          ),
                        ),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 3.w,
                            vertical: 0.8.h,
                          ),
                          decoration: BoxDecoration(
                            color: isStrength
                                ? Hp.orange.withValues(alpha: 0.1)
                                : Hp.orange.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4.w),
                          ),
                          // Baseline, not centre: Tajawal's tall ascent lifts
                          // the digits, so a centred icon sat visibly lower.
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '$score',
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w900,
                                  color: isStrength
                                      ? Hp.orangeText
                                      : Hp.orangeText,
                                ),
                              ),
                              SizedBox(width: 1.w),
                              AppGlyph(
                                isStrength
                                    ? PhosphorIconsDuotone.barbell
                                    : PhosphorIconsDuotone.trophy,
                                size: 13.sp,
                                color: isStrength
                                    ? Hp.orangeText
                                    : Hp.orangeText,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );

                  // Their public profile.
                  //
                  // `index + 1` and not a stored rank: the rank is a property
                  // of THIS list, and switching to the strength board reorders
                  // everyone. The sheet is told what it is showing, and does
                  // not go looking.
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => PlayerProfileSheet.show(
                      context,
                      user.uid,
                      rank: index + 1,
                    ),
                    child: card,
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  String _displayUserName(UserModel user, BuildContext context) {
    final fullName = [
      user.firstName,
      user.lastName,
    ].where((part) => part != null && part.trim().isNotEmpty).join(' ');

    if (fullName.trim().isNotEmpty) return fullName.trim();
    if (user.email.trim().isNotEmpty) return user.email.trim();
    return 'player_capital'.tr(context);
  }
}
