part of '../community_screen.dart';

extension _HeaderAndFeed on CommunityScreen {
  /// Community | Resources.
  ///
  /// A sliding pill rather than two tabs, so it reads as one control with two
  /// states — the four feed tabs underneath already use the underline style,
  /// and repeating it here would have made seven things that all look like
  /// tabs of the same rank.
  Widget _buildSectionSwitch(
    WidgetRef ref,
    BuildContext context,
    bool showResources,
  ) {
    Widget half(String label, bool isResources) {
      final on = showResources == isResources;
      return Expanded(
        child: Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            ref.read(communitySectionProvider.notifier).show(isResources);
          },
          child: AnimatedContainer(
            duration: NxMotion.fast,
            padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
            decoration: BoxDecoration(
              color: on ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(99),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: NxType.body.copyWith(
                fontWeight: NxType.strong,
                // White-on-navy for the off half is 7.8:1 — clearly a
                // control, still clearly not the chosen one.
                color: on ? Hp.ink : Hp.onHeroMuted,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 0),
      padding: EdgeInsets.all(1.w),
      decoration: BoxDecoration(
        color: Hp.heroRaised,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        children: [
          half('nav_community'.tr(context), false),
          half(L.t('Resources', 'المكتبة'), true),
        ],
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, NxSpace.sm, 5.w, NxSpace.md),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'nav_community'.tr(context),
              style: NxType.display.copyWith(
                color: Colors.white,
                fontSize: 24.sp,
              ),
            ),
          ),
          Container(
            width: 12.w,
            height: 12.w,
            decoration: const BoxDecoration(
              color: Hp.heroRaised,
              shape: BoxShape.circle,
            ),
            child: AppGlyph(
              PhosphorIconsDuotone.usersThree,
              color: Hp.orange,
              size: NxIconSize.md,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabs(WidgetRef ref, BuildContext context) {
    final currentTab = ref.watch(communityTabProvider);
    return Builder(
      builder: (context) {
        final tabs = [
          'tab_all'.tr(context),
          'tab_following'.tr(context),
          'tab_challenges'.tr(context),
          'tab_rankings'.tr(context),
        ];
        return Container(
          padding: EdgeInsets.only(bottom: NxSpace.xs),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: 5.w),
            child: Row(
              children: List.generate(tabs.length, (index) {
                final isSelected = currentTab == index;
                return Pressable(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref.read(communityTabProvider.notifier).setTab(index);
                  },
                  child: AnimatedContainer(
                    duration: NxMotion.fast,
                    margin: EdgeInsetsDirectional.only(end: 2.w),
                    padding: EdgeInsets.symmetric(
                      vertical: 1.h,
                      horizontal: 4.w,
                    ),
                    decoration: BoxDecoration(
                      // Pills, not underlines. The Community|Resources switch
                      // above is already a pill pair; two underlined tab rows
                      // and a pill row stacked together read as three
                      // different navigation systems on one screen.
                      // Navy for the chosen filter: indigo is kept for the
                      // one thing you press to ADD (the + button), and an
                      // indigo filter pill beside it read as a second action.
                      color: isSelected ? Hp.ink : Colors.white,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: isSelected ? Hp.ink : Hp.line,
                      ),
                    ),
                    child: Text(
                      tabs[index],
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        // White on navy for the chosen pill (13:1).
                        color: isSelected ? Colors.white : _kOffLabel,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFeed(BuildContext context, WidgetRef ref) {
    final tabIndex = ref.watch(communityTabProvider);
    final userModel = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = userModel?.gymId?.trim();

    if (gymId == null || gymId.isEmpty) {
      return Center(
        child: Text(
          'join_gym_community'.tr(context),
          style: TextStyle(fontSize: 14.sp, color: Hp.muted),
        ),
      );
    }

    if (tabIndex == 2) {
      return _buildChallenges(context, ref, gymId, userModel);
    }

    if (tabIndex == 3) {
      return _buildLeaderboard(context, ref, gymId, userModel);
    }

    if (tabIndex != 0) {
      return Center(
        child: Text(
          'feature_coming_soon'.tr(context),
          style: TextStyle(fontSize: 14.sp, color: Hp.muted),
        ),
      );
    }

    final postsAsync = ref.watch(postsStreamProvider(gymId));
    final challengesAsync = ref.watch(challengesStreamProvider(gymId));

    return postsAsync.when(
      loading: () => const SkeletonListPage(count: 5),
      error: (e, st) =>
          Center(child: Text("${'error_loading_posts'.tr(context)}$e")),
      data: (posts) {
        // Community moderation (App Store 1.2): hide posts from users this
        // person has blocked.
        final blocked = userModel?.blockedUsers ?? const <String>[];
        if (blocked.isNotEmpty) {
          posts = posts.where((p) => !blocked.contains(p.userId)).toList();
        }
        Challenge? activeChallenge;
        final challenges = challengesAsync.asData?.value ?? const <Challenge>[];
        for (final challenge in challenges) {
          if (challenge.status == 'active') {
            activeChallenge = challenge;
            break;
          }
        }
        return CustomScrollView(
          slivers: [
            // «رفيق الالتزام»: start one, or this week's two counts.
            SliverToBoxAdapter(
              child: BuddyCard(margin: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0)),
            ),
            if (activeChallenge != null)
              SliverPadding(
                padding: EdgeInsets.only(top: 2.h, bottom: 2.h),
                sliver: SliverToBoxAdapter(
                  child: _buildFirebaseChallengeBanner(
                    activeChallenge,
                    context,
                  ),
                ),
              ),
            if (posts.isEmpty)
              SliverFillRemaining(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppGlyph(
                        PhosphorIconsDuotone.chats,
                        size: 40.sp,
                        color: Hp.line,
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        'no_posts_yet'.tr(context),
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w700,
                          color: Hp.ink,
                        ),
                      ),
                      SizedBox(height: 1.h),
                      Text(
                        'be_first_share'.tr(context),
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: Hp.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final post = posts[index];
                  final isAdIndex = index > 0 && index % 4 == 0;
                  final postWidget = _buildPostCard(
                    context,
                    ref,
                    post,
                    userModel?.uid ?? '',
                  );

                  // Show ad if it's an ad index and the user is NOT premium (active subscription)
                  final isPremium = userModel?.subscriptionEnd != null && 
                                    userModel!.subscriptionEnd!.isAfter(DateTime.now());
                  
                  if (isAdIndex && !isPremium) {
                     return Column(
                       children: [
                         postWidget,
                         SizedBox(height: 1.h),
                         const AdBannerWidget(),
                         SizedBox(height: 1.h),
                       ],
                     );
                  }
                  
                  return postWidget;
                }, childCount: posts.length),
              ),
            SliverPadding(padding: EdgeInsets.only(bottom: 12.h)),
          ],
        );
      },
    );
  }
}
