import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../../../core/design/app_glyph.dart';
import '../../../app_tour/tour_practice.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../../core/widgets/ad_banner_widget.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../buddy/presentation/buddy_card.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../resources/presentation/screens/resources_admin_screen.dart';
import '../../../resources/presentation/screens/resources_tab.dart';
import '../../../user/models/user_model.dart';
import '../../data/repositories/community_repository.dart';
import '../../domain/models/challenge_model.dart';
import '../../domain/models/comment_model.dart';
import '../../domain/models/post_model.dart';
import '../widgets/player_profile_sheet.dart';
import 'create_post_screen.dart';

/// Text on the UNSELECTED half of a switch, chip or toggle on this screen.
///
/// Hp.muted is the caption colour — it measures 4.66:1 on
/// Hp.fill, which is right for a label you read past and wrong for
/// one you are being asked to choose. This is 10.42:1 on the same fill, and
/// still plainly the quieter of the two states.
const _kOffLabel = Hp.inkSoft;

/// "3 months ago" in the reader's language. timeago ships Arabic but does
/// not load it until asked; unregistered, every Arabic screen printed
/// English ("months ago 3", reversed by the bidi algorithm to boot).
bool _agoReady = false;
String _ago(DateTime d) {
  if (!_agoReady) {
    timeago.setLocaleMessages('ar', timeago.ArMessages());
    _agoReady = true;
  }
  return timeago.format(d, locale: L.isAr ? 'ar' : 'en');
}

// Leaderboard mode: false = Overall, true = Strength
/// Which half of this screen is showing: the gym's feed, or the global
/// Resources library.
///
/// A separate notifier from [communityTabProvider], which indexes the four
/// FEED tabs (All / Following / Challenges / Rankings). Folding Resources into
/// that index would have made every `currentTab == 2` check in this file mean
/// something different.
class CommunitySectionNotifier extends Notifier<bool> {
  @override
  bool build() => false; // false = community, true = resources

  void show(bool resources) => state = resources;
}

final communitySectionProvider =
    NotifierProvider<CommunitySectionNotifier, bool>(
  CommunitySectionNotifier.new,
);

class _LeaderboardModeNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void toggle(bool value) => state = value;
}

final _leaderboardModeProvider = NotifierProvider<_LeaderboardModeNotifier, bool>(
  _LeaderboardModeNotifier.new,
);

// Basic state for the tabs
class CommunityTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setTab(int index) => state = index;
}

final communityTabProvider = NotifierProvider<CommunityTabNotifier, int>(
  CommunityTabNotifier.new,
);

class CommunityScreen extends ConsumerWidget {
  const CommunityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentTab = ref.watch(communityTabProvider);
    final showResources = ref.watch(communitySectionProvider);
    final userModel = ref.watch(currentUserModelProvider).asData?.value;
    final canCreateChallenge = _canCreateChallenge(userModel?.role);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Navy header under the status bar: light icons.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            // One navy header holding the title AND the Community | Library
            // switch — the same hero the other tabs open with. The switch
            // used to sit on the white page directly under a title that
            // said the same word ("المجتمع") as its first half.
            Container(
              width: double.infinity,
              padding: EdgeInsets.only(
                top: MediaQuery.paddingOf(context).top,
                bottom: NxSpace.md,
              ),
              decoration: BoxDecoration(
                color: Hp.hero,
                borderRadius: BorderRadiusDirectional.only(
                  bottomStart: Radius.circular(7.w),
                  bottomEnd: Radius.circular(7.w),
                ),
                boxShadow: Hp.heroShadow,
              ),
              child: Column(
                children: [
                  _buildTopBar(context),
                  KeyedSubtree(
                    key: tourSectionKeys[TourPractice.cSwitch],
                    child: _buildSectionSwitch(ref, context, showResources),
                  ),
                ],
              ),
            ),
            SizedBox(height: NxSpace.sm),
            // The feed's four tabs belong to the feed. Showing them above the
            // Resources library would offer "Challenges" and "Rankings"
            // filters over content that has neither.
            if (!showResources)
              KeyedSubtree(
                key: tourSectionKeys[TourPractice.cTabs],
                child: _buildTabs(ref, context),
              ),
            Expanded(
              child: showResources
                  ? const ResourcesTab()
                  : _buildFeed(context, ref),
            ),
          ],
        ),
      ),
      // On Resources the button belongs to the super admin — it opens the
      // library manager. Everyone else gets no button there, because only
      // isSuperAdmin() can write to `resources` and offering a control that
      // is certain to be refused is worse than offering none.
      floatingActionButton: showResources
          ? (AppRole.isSuperAdmin(userModel?.role)
              ? Padding(
                  padding: EdgeInsets.only(bottom: 9.h),
                  child: FloatingActionButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ResourcesAdminScreen(),
                      ),
                    ),
                    backgroundColor: Hp.orange,
                    elevation: 0,
                    child: AppGlyph(
                      PhosphorIconsDuotone.notePencil,
                      color: Hp.onOrange,
                      size: 24.sp,
                    ),
                  ),
                )
              : null)
          : Padding(
        padding: EdgeInsets.only(bottom: 9.h),
        child: FloatingActionButton(
          key: tourSectionKeys[TourPractice.cAdd],
          onPressed: () {
            if (currentTab == 2) {
              if (!canCreateChallenge) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('only_gym_owners_add_challenges'.tr(context)),
                  ),
                );
                return;
              }
              _showCreateChallengeBottomSheet(context, ref);
              return;
            }
            _showCreatePostBottomSheet(context, ref);
          },
          backgroundColor: Hp.orange,
          elevation: 0,
          // White on indigo (6.3:1).
          child: AppGlyph(PhosphorIconsDuotone.plus, color: Hp.onOrange, size: 22.sp),
        ),
      ),
    ),
    );
  }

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

  Widget _buildIconButton(DuoIcon icon) {
    return Container(
      width: 10.w,
      height: 10.w,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Hp.line),
      ),
      child: AppGlyph(icon, size: 16.sp, color: Hp.ink),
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

  Widget buildActiveChallengeBanner() {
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
                'ACTIVE CHALLENGE · 3 DAYS LEFT',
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
            '30-Day Squat Challenge',
            style: TextStyle(
              fontSize: 19.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
          ),
          SizedBox(height: 0.5.h),
          Text(
            'Complete 100 squats every day. 847 members competing. Iron Peak Gym leads!',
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
              widthFactor: 0.73,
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

  Widget _buildPostCard(
    BuildContext context,
    WidgetRef ref,
    Post post,
    String currentUserId,
  ) {
    final isLiked = post.likedBy.contains(currentUserId);

    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.6.h),
      decoration: BoxDecoration(
        // White card on the ice ground, with the shared soft shadow — the
        // grey block on a white page looked like a disabled field.
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
            child: Row(
              children: [
                // UserAvatar, not a bare CircleAvatar: post.userAvatar may
                // now hold an ASSET path (a chosen avatar) as well as a URL,
                // and NetworkImage cannot load the first. It also handles the
                // initials fallback, including the empty/whitespace-name case
                // that used to throw a RangeError here.
                UserAvatar(
                  size: 12.w,
                  imageRef: post.userAvatar,
                  initials: post.userName.trim().isEmpty
                      ? ''
                      : String.fromCharCode(post.userName.trim().runes.first),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post.userName,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                      Text(
                        "${post.gymName != null ? '${post.gymName} · ' : ''}${_ago(post.createdAt)}",
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: Hp.muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (post.userId == currentUserId)
                  PopupMenuButton<String>(
                    icon: AppGlyph(
                      PhosphorIconsDuotone.dotsThree,
                      color: Hp.muted,
                      size: 18.sp,
                    ),
                    onSelected: (value) {
                      if (value == 'edit') {
                        _showEditPostBottomSheet(context, ref, post);
                      } else if (value == 'delete') {
                        _confirmDeletePost(context, ref, post);
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text('edit_post'.tr(context)),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          L.t('Delete post', 'حذف المنشور'),
                          style: const TextStyle(color: Hp.danger),
                        ),
                      ),
                    ],
                  )
                else
                  PopupMenuButton<String>(
                    icon: AppGlyph(
                      PhosphorIconsDuotone.dotsThree,
                      color: Hp.muted,
                      size: 18.sp,
                    ),
                    onSelected: (value) {
                      if (value == 'report') {
                        _confirmReport(
                          context,
                          ref,
                          targetType: 'post',
                          targetId: post.id,
                          reportedUserId: post.userId,
                          reportedUserName: post.userName,
                          contentSnapshot: post.content,
                        );
                      } else if (value == 'block') {
                        _confirmBlockUser(
                          context,
                          ref,
                          blockedUid: post.userId,
                          blockedName: post.userName,
                        );
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'report',
                        child: Text(L.t('Report post', 'الإبلاغ عن المنشور')),
                      ),
                      PopupMenuItem(
                        value: 'block',
                        child: Text(
                          L.t('Block user', 'حظر المستخدم'),
                          style: const TextStyle(color: Hp.danger),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          // Badges: pinned, private, category.
          //
          // "Only you" is for the author — nobody else can read the card at
          // all, since the rules deny it — and it explains why no one is
          // replying to it.
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 0.8.h),
            child: Wrap(
              spacing: 1.5.w,
              runSpacing: 0.6.h,
              children: [
                if (post.isPinned)
                  _postBadge(PhosphorIconsDuotone.pushPin, L.t('Pinned', 'مثبّت')),
                if (post.isPrivate)
                  _postBadge(PhosphorIconsDuotone.lock, L.t('Only you', 'أنت فقط')),
                _postBadge(null, _postCategoryLabel(post.category)),
              ],
            ),
          ),

          // Caption
          if (post.content.isNotEmpty)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
              child: Text(
                post.content,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                  color: Hp.ink,
                  height: 1.5,
                ),
              ),
            ),

          if (post.isPoll) _buildPoll(context, ref, post, currentUserId),

          SizedBox(height: 1.h),

          // Image (if any)
          if (post.imageUrl != null && post.imageUrl!.isNotEmpty)
            Container(
              width: double.infinity,
              height: 35.h,
              decoration: BoxDecoration(
                color: Hp.line,
                image: DecorationImage(
                  // Was a bare NetworkImage: no disk cache, and no decode cap
                  // either — a 4000px phone photo was decoded at full size
                  // into a 35%-height slot, for every post in the feed.
                  image: netImage(post.imageUrl!, cacheWidth: 1080),
                  fit: BoxFit.cover,
                ),
              ),
            ),

          // Workout Summary Box (if applicable)
          if (post.isWorkout) _buildWorkoutSummaryBox(post, context),

          // Actions Row
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
            child: Row(
              children: [
                _buildActionButton(
                  icon: isLiked
                      ? PhosphorIconsDuotone.heart
                      : PhosphorIconsDuotone.heart,
                  color: isLiked
                      ? Hp.danger
                      : Hp.ink,
                  count: post.likesCount.toString(),
                  onTap: () {
                    if (currentUserId.isEmpty) return;
                    // Fire-and-forget: the local cache updates on this frame,
                    // so the heart fills immediately. Errors are swallowed
                    // because the cache rolls the like back on its own if the
                    // server rejects the write — showing an error dialog for a
                    // like would be more disruptive than the failure itself.
                    unawaited(
                      ref
                          .read(communityRepositoryProvider)
                          .toggleLike(
                            post.id,
                            currentUserId,
                            isCurrentlyLiked: isLiked,
                          )
                          .catchError((_) {}),
                    );
                  },
                ),
                SizedBox(width: 4.w),
                _buildActionButton(
                  icon: PhosphorIconsDuotone.chatCircle,
                  count: post.commentsCount.toString(),
                  onTap: () {
                    _showCommentsBottomSheet(context, ref, post);
                  },
                ),
                // Share + bookmark removed (they were dead no-op buttons).
              ],
            ),
          ),
          // (The 1.5px rule that closed every card is gone: inside a
          // rounded card it drew a grey band along the bottom edge.)
        ],
      ),
    );
  }

  /// A small white pill on the card fill.
  ///
  /// [icon] null for the category, which needs no glyph — the word is the
  /// whole content, and an icon per category would be ten more decisions.
  Widget _postBadge(DuoIcon? icon, String label) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.4.h),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AppGlyph(icon, size: 11.sp, color: Hp.orangeText),
            SizedBox(width: 1.2.w),
          ],
          Text(
            label,
            // 12.5, up from 10.5 — the smallest text on the screen was the
            // category, which is exactly what someone scanning a feed reads.
            style: NxType.caption.copyWith(
              fontWeight: NxType.strong,
              color: icon != null ? Hp.orangeText : Hp.muted,
            ),
          ),
        ],
      ),
    );
  }

  String _postCategoryLabel(PostCategory c) => switch (c) {
    PostCategory.general => L.t('General', 'عام'),
    PostCategory.fitness => L.t('Fitness', 'لياقة'),
    PostCategory.healthcare => L.t('Healthcare', 'صحة'),
    PostCategory.weightLoss => L.t('Weight loss', 'خسارة وزن'),
    PostCategory.recipe => L.t('Recipe', 'وصفة'),
    PostCategory.nutrition => L.t('Nutrition', 'تغذية'),
    PostCategory.diet => L.t('Diet', 'حِمية'),
    PostCategory.meditation => L.t('Meditation', 'تأمّل'),
    PostCategory.supplement => L.t('Supplement', 'مكمّلات'),
    PostCategory.aiMl => L.t('AI', 'ذكاء اصطناعي'),
  };

  /// A poll's options, as bars that fill with the share of the vote.
  ///
  /// Results are visible before voting rather than after. Hiding them is the
  /// usual choice — it stops the leader pulling more votes — but it also means
  /// a member who has already voted from another device sees an empty poll and
  /// votes again. Showing them keeps the card honest at the cost of some
  /// bandwagoning, which is the better trade for a gym of a few dozen people.
  Widget _buildPoll(
    BuildContext context,
    WidgetRef ref,
    Post post,
    String currentUserId,
  ) {
    final myChoice = post.pollChoiceOf(currentUserId);
    final total = post.pollTotalVotes;

    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
      child: Column(
        children: [
          ...List.generate(post.pollOptions.length, (i) {
            final votes = post.pollVotesFor(i);
            // Guard the divide: a poll with no votes yet would be 0/0.
            final share = total == 0 ? 0.0 : votes / total;
            final mine = myChoice == i;

            return Padding(
              padding: EdgeInsets.only(bottom: 1.h),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: currentUserId.isEmpty
                    ? null
                    : () => ref.read(communityRepositoryProvider).votePoll(
                          postId: post.id,
                          uid: currentUserId,
                          optionIndex: i,
                        ),
                child: Stack(
                  children: [
                    // The filled portion, drawn UNDER the label so the text
                    // stays legible whatever the share.
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3.w),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FractionallySizedBox(
                            widthFactor: share.clamp(0.0, 1.0),
                            child: ColoredBox(
                              color: Hp.orange.withValues(
                                alpha: mine ? 0.30 : 0.14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 3.5.w,
                        vertical: 1.3.h,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.0),
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(
                          color: mine ? Hp.orange : Hp.line,
                          width: 1.6,
                        ),
                      ),
                      child: Row(
                        children: [
                          if (mine) ...[
                            AppGlyph(
                              PhosphorIconsDuotone.checkCircle,
                              size: 16.sp,
                              color: Hp.orangeText,
                            ),
                            SizedBox(width: 1.5.w),
                          ],
                          Expanded(
                            child: Text(
                              post.pollOptions[i],
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.ink,
                              ),
                            ),
                          ),
                          SizedBox(width: 2.w),
                          Text(
                            '${(share * 100).round()}%',
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w900,
                              color: mine ? Hp.orangeText : Hp.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              total == 1
                  ? L.t('1 vote', 'صوت واحد')
                  : L.t('$total votes', '$total أصوات'),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: Hp.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkoutSummaryBox(Post post, BuildContext context) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(3.w),
            decoration: BoxDecoration(
              color: Hp.ink,
              borderRadius: BorderRadius.vertical(top: Radius.circular(3.w)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'completed_workout_upper'.tr(context),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: Colors.white.withValues(alpha: 0.6),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      post.workoutTitle ?? 'workout_capital'.tr(context),
                      style: TextStyle(
                        fontSize: 16.sp,
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                if (post.formScore != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${post.formScore}',
                        style: TextStyle(
                          fontSize: 19.sp,
                          color: Hp.good,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        'form_score_upper'.tr(context),
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: Colors.white.withValues(alpha: 0.6),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.all(3.w),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildWorkoutStat(
                  '${post.durationMin ?? 0}m',
                  'duration_upper'.tr(context),
                ),
                _buildWorkoutStat(
                  '${post.setsCount ?? 0}',
                  'sets_upper'.tr(context),
                ),
                _buildWorkoutStat(
                  '${post.volume ?? 0}',
                  'volume_upper'.tr(context),
                ),
                _buildWorkoutStat(
                  '${post.calories ?? 0}',
                  'calories_upper'.tr(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkoutStat(String val, String label) {
    return Column(
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
          ),
        ),
        SizedBox(height: 0.3.h),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w700,
            color: Hp.muted,
          ),
        ),
      ],
    );
  }

  Widget _buildActionButton({
    required DuoIcon icon,
    required String count,
    required VoidCallback onTap,
    Color color = Hp.ink,
  }) {
    return Pressable(
      onTap: onTap,
      child: Row(
        children: [
          AppGlyph(icon, size: 20.sp, color: color),
          if (count.isNotEmpty) ...[
            SizedBox(width: 1.5.w),
            Text(
              count,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Report content (App Store Guideline 1.2). Presents a reason picker and
  /// files an immutable report for gym staff / super-admin to review.


  /// Block a user (App Store Guideline 1.2). Confirms, then adds them to the
  /// current user's block list so their content disappears from the feed.


  Future<void> _confirmDeletePost(
    BuildContext context,
    WidgetRef ref,
    Post post,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(L.t('Delete post?', 'حذف المنشور؟'),
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
        content: Text(
          L.t('This will permanently remove your post and its comments.',
              'سيُحذف منشورك وتعليقاته نهائيًا.'),
          style: TextStyle(fontSize: 14.sp, color: Hp.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr(context),
                style: const TextStyle(color: Hp.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('delete'.tr(context),
                style: const TextStyle(
                    color: Hp.danger, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(communityRepositoryProvider).deletePost(post.id);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('${'error_prefix'.tr(context)}$e')));
    }
  }





  void _showEditPostBottomSheet(
    BuildContext context,
    WidgetRef ref,
    Post post,
  ) {
    final contentController = TextEditingController(text: post.content);
    String error = '';

    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).viewPadding.bottom + 2.h,
                left: 5.w,
                right: 5.w,
                top: 3.h,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'edit_post'.tr(context),
                        style: TextStyle(
                          fontSize: 19.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        icon: AppGlyph(PhosphorIconsDuotone.x, size: 20.sp),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  SizedBox(height: 2.h),
                  TextField(
                    controller: contentController,
                    maxLines: 5,
                    style: TextStyle(fontSize: 14.sp),
                    decoration: InputDecoration(
                      hintText: 'whats_on_your_mind'.tr(context),
                      hintStyle: TextStyle(
                        color: Hp.faint,
                        fontSize: 14.sp,
                      ),
                      border: InputBorder.none,
                    ),
                  ),
                  if (error.isNotEmpty) ...[
                    SizedBox(height: 1.h),
                    Text(
                      error,
                      style: TextStyle(
                        color: Hp.danger,
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  SizedBox(height: 2.h),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: ElevatedButton(
                      onPressed: () async {
                        final content = contentController.text.trim();
                        if (content.isEmpty) {
                          setState(
                            () => error = 'post_cannot_be_empty'.tr(context),
                          );
                          return;
                        }

                        Navigator.pop(ctx);

                        try {
                          await ref
                              .read(communityRepositoryProvider)
                              .updatePostContent(post.id, content);
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  "${'failed_to_edit_post'.tr(context)}$e",
                                ),
                              ),
                            );
                          }
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.ink,
                        padding: EdgeInsets.symmetric(
                          horizontal: 6.w,
                          vertical: 1.5.h,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                      ),
                      child: Text(
                        'save_capital'.tr(context),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 4.h),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showCommentsBottomSheet(
    BuildContext context,
    WidgetRef ref,
    Post post,
  ) {
    showModalBottomSheet(
      useSafeArea: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => _CommentsSheet(post: post),
    );
  }

  void _showCreatePostBottomSheet(BuildContext context, WidgetRef ref) {
    final authUser = ref.read(authStateProvider).asData?.value;
    final userModel = ref.read(currentUserModelProvider).asData?.value;
    final gymId = userModel?.gymId?.trim();

    if (authUser == null ||
        userModel == null ||
        gymId == null ||
        gymId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('join_gym_before_posting'.tr(context))),
      );
      return;
    }

    // A full screen, not a sheet: two steps, a photo picker, a poll editor and
    // two toggles do not fit above a keyboard.
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CreatePostScreen(
          gymId: gymId,
          user: userModel,
          authorUid: authUser.uid,
          authorName: _displayName(userModel),
        ),
      ),
    );
  }

  void _showCreateChallengeBottomSheet(BuildContext context, WidgetRef ref) {
    final authUser = ref.read(authStateProvider).asData?.value;
    final userModel = ref.read(currentUserModelProvider).asData?.value;
    final gymId = userModel?.gymId?.trim();

    if (authUser == null ||
        userModel == null ||
        gymId == null ||
        gymId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('join_gym_before_challenges'.tr(context))),
      );
      return;
    }
    if (!_canCreateChallenge(userModel.role)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('only_gym_owners_add_challenges'.tr(context))),
      );
      return;
    }

    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    String error = '';

    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).viewPadding.bottom + 2.h,
                left: 5.w,
                right: 5.w,
                top: 3.h,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'create_challenge'.tr(context),
                        style: TextStyle(
                          fontSize: 19.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        icon: AppGlyph(PhosphorIconsDuotone.x, size: 20.sp),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  SizedBox(height: 2.h),
                  TextField(
                    controller: titleController,
                    style: TextStyle(fontSize: 14.sp),
                    decoration: InputDecoration(
                      hintText: 'challenge_title'.tr(context),
                      hintStyle: TextStyle(
                        color: Hp.faint,
                        fontSize: 14.sp,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  SizedBox(height: 1.5.h),
                  TextField(
                    controller: descriptionController,
                    maxLines: 4,
                    style: TextStyle(fontSize: 14.sp),
                    decoration: InputDecoration(
                      hintText: 'challenge_details'.tr(context),
                      hintStyle: TextStyle(
                        color: Hp.faint,
                        fontSize: 14.sp,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (error.isNotEmpty) ...[
                    SizedBox(height: 1.h),
                    Text(
                      error,
                      style: TextStyle(
                        color: Hp.danger,
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  SizedBox(height: 2.h),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: ElevatedButton(
                      onPressed: () async {
                        final title = titleController.text.trim();
                        final description = descriptionController.text.trim();
                        if (title.isEmpty || description.isEmpty) {
                          setState(() {
                            error = 'fill_challenge_details'.tr(context);
                          });
                          return;
                        }

                        final now = DateTime.now();
                        final challenge = Challenge(
                          id: now.millisecondsSinceEpoch.toString(),
                          gymId: gymId,
                          createdByUid: authUser.uid,
                          createdByName: _displayName(userModel),
                          createdByRole: userModel.role,
                          title: title,
                          description: description,
                          createdAt: now,
                          startDate: now,
                          endDate: now.add(const Duration(days: 7)),
                        );

                        Navigator.pop(ctx);

                        try {
                          await ref
                              .read(communityRepositoryProvider)
                              .createChallenge(challenge);
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  "${'failed_to_create_challenge'.tr(context)}$e",
                                ),
                              ),
                            );
                          }
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.ink,
                        padding: EdgeInsets.symmetric(
                          horizontal: 6.w,
                          vertical: 1.5.h,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                      ),
                      child: Text(
                        'create_capital'.tr(context),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 4.h),
                ],
              ),
            );
          },
        );
      },
    );
  }

  bool _canCreateChallenge(String? role) {
    final normalized = role?.trim().toLowerCase();
    return normalized == 'owner' ||
        normalized == 'admin' ||
        normalized == 'coach' ||
        normalized == 'superadmin';
  }


}


/// The create-post sheet.
///
/// Stateful, unlike the one it replaces: that one was a plain builder holding
/// a TextEditingController that nothing ever disposed, and it could not show
/// a picked image because a builder has no state to put it in.
///

// ── Shared community actions ─────────────────────────────────────────────────
//
// Moved off the screen's State and up to the top level.
//
// They were private methods on the screen's State, which made them unreachable
// from _CommentsSheet — the comments sheet is its own widget now (see the note
// on that class), and Dart gives no way to call another class's private
// instance methods.
//
// Nothing was lost in the move: each already took `context` and `ref` as
// explicit parameters and touched no field of the class it lived on. They were
// static helpers wearing an instance method's clothes, and both the screen and
// the sheet call them exactly as before.

Future<void> _confirmReport(
  BuildContext context,
  WidgetRef ref, {
  required String targetType,
  required String targetId,
  String? postId,
  required String reportedUserId,
  String? reportedUserName,
  String? contentSnapshot,
}) async {
  final me = ref.read(currentUserModelProvider).asData?.value;
  final gymId = me?.gymId?.trim() ?? '';
  if (me == null || gymId.isEmpty) return;

  final reasons = <String, String>{
    'spam': L.t('Spam or misleading', 'محتوى مزعج أو مضلّل'),
    'harassment': L.t('Harassment or bullying', 'تنمّر أو مضايقة'),
    'inappropriate':
        L.t('Inappropriate or offensive', 'محتوى غير لائق أو مسيء'),
    'violence': L.t('Violence or dangerous', 'عنف أو محتوى خطير'),
    'other': L.t('Something else', 'سبب آخر'),
  };

  final chosen = await showModalBottomSheet<String>(
    useSafeArea: true,
    context: context,
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 0.5.h),
              child: Text(
                L.t('Report', 'الإبلاغ'),
                style:
                    TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.h),
              child: Text(
                L.t('Why are you reporting this?',
                    'ليش تبلّغ عن هذا المحتوى؟'),
                style: TextStyle(
                    fontSize: 12.5.sp, color: Hp.muted),
              ),
            ),
            ...reasons.entries.map(
              (e) => ListTile(
                title: Text(e.value, style: TextStyle(fontSize: 14.sp)),
                onTap: () => Navigator.pop(ctx, e.key),
              ),
            ),
            SizedBox(height: 1.h),
          ],
        ),
      );
    },
  );
  if (chosen == null) return;

  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(communityRepositoryProvider).reportContent(
          reporterId: me.uid,
          gymId: gymId,
          targetType: targetType,
          targetId: targetId,
          postId: postId,
          reportedUserId: reportedUserId,
          reportedUserName: reportedUserName,
          contentSnapshot: contentSnapshot,
          reason: chosen,
        );
    messenger.showSnackBar(SnackBar(
      content: Text(L.t(
          'Thanks for reporting. Our team will review this within 24 hours.',
          'شكرًا لإبلاغك. سيراجع فريقنا هذا خلال 24 ساعة.')),
    ));
  } catch (_) {
    messenger.showSnackBar(SnackBar(
      content: Text(L.t('Could not send report. Try again.',
          'تعذّر إرسال البلاغ. حاول مرة أخرى.')),
    ));
  }
}

Future<void> _confirmBlockUser(
  BuildContext context,
  WidgetRef ref, {
  required String blockedUid,
  String? blockedName,
}) async {
  final me = ref.read(currentUserModelProvider).asData?.value;
  if (me == null || blockedUid.isEmpty || blockedUid == me.uid) return;

  final name = (blockedName == null || blockedName.trim().isEmpty)
      ? L.t('this user', 'هذا المستخدم')
      : blockedName;

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
      title: Text(L.t('Block $name?', 'حظر $name؟'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
      content: Text(
        L.t("You won't see their posts or comments anymore.",
            'لن ترى منشوراته أو تعليقاته بعد الآن.'),
        style: TextStyle(fontSize: 14.sp, color: Hp.muted),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text('cancel'.tr(context),
              style: const TextStyle(color: Hp.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(L.t('Block', 'حظر'),
              style: const TextStyle(
                  color: Hp.danger, fontWeight: FontWeight.w700)),
        ),
      ],
    ),
  );
  if (ok != true) return;

  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref
        .read(communityRepositoryProvider)
        .blockUser(me.uid, blockedUid);
    messenger.showSnackBar(SnackBar(
      content: Text(L.t('User blocked.', 'تم حظر المستخدم.')),
    ));
  } catch (_) {
    messenger.showSnackBar(SnackBar(
      content: Text(L.t('Could not block. Try again.',
          'تعذّر الحظر. حاول مرة أخرى.')),
    ));
  }
}

Future<void> _confirmDeleteComment(
  BuildContext context,
  WidgetRef ref,
  Post post,
  Comment comment,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
      title: Text(L.t('Delete comment?', 'حذف التعليق؟'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text('cancel'.tr(context),
              style: const TextStyle(color: Hp.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text('delete'.tr(context),
              style: const TextStyle(
                  color: Hp.danger, fontWeight: FontWeight.w700)),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref
        .read(communityRepositoryProvider)
        .deleteComment(post.id, comment.id);
  } catch (e) {
    messenger.showSnackBar(
        SnackBar(content: Text('${'error_prefix'.tr(context)}$e')));
  }
}

void _showEditCommentSheet(
  BuildContext context,
  WidgetRef ref,
  Post post,
  Comment comment,
) {
  final ctrl = TextEditingController(text: comment.content);
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
      title: Text(L.t('Edit comment', 'تعديل التعليق'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        minLines: 1,
        maxLines: 4,
        style: TextStyle(fontSize: 14.sp),
        decoration: InputDecoration(
          filled: true,
          fillColor: Hp.fill,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.w),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text('cancel'.tr(context),
              style: const TextStyle(color: Hp.muted)),
        ),
        TextButton(
          onPressed: () async {
            final text = ctrl.text.trim();
            Navigator.pop(ctx);
            if (text.isEmpty || text == comment.content) return;
            try {
              await ref
                  .read(communityRepositoryProvider)
                  .updateCommentContent(post.id, comment.id, text);
            } catch (e, st) {
              reportSilentError(e, st, 'community.editComment');
            }
          },
          child: Text('save'.tr(context),
              style: const TextStyle(
                  color: Hp.ink, fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
}

String _displayName(UserModel user) {
  final name = [user.firstName, user.lastName]
      .where((part) => part != null && part.trim().isNotEmpty)
      .map((part) => part!.trim())
      .join(' ');
  if (name.isNotEmpty) return name;
  if (user.email.trim().isNotEmpty) return user.email.split('@').first;
  return 'Player';
}

/// Opens [postId] with its comments — where a "new comment" or "new like"
/// notification leads, the way Facebook opens the post itself rather than
/// the feed. A post deleted since then says so instead of opening nothing.
Future<void> openPostComments(BuildContext context, String postId) async {
  DocumentSnapshot<Map<String, dynamic>>? snap;
  try {
    snap = await FirebaseFirestore.instance
        .collection('communityPosts')
        .doc(postId)
        .get();
  } catch (e, st) {
    reportSilentError(e, st, 'community.openPost');
  }
  if (!context.mounted) return;
  if (snap == null || !snap.exists) {
    AppSnackbar.auto(
      context,
      L.t('This post is no longer here.', 'هالمنشور ما عاد موجود.'),
    );
    return;
  }
  final post = Post.fromFirestore(snap);
  await showModalBottomSheet<void>(
    useSafeArea: true,
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
    ),
    builder: (ctx) => _CommentsSheet(post: post),
  );
}

/// The comments sheet, as a widget that OWNS its controllers.
///
/// WHY THIS IS NOT A CLOSURE ANY MORE
/// ──────────────────────────────────
/// It used to be built inline, with the controllers created beside
/// showModalBottomSheet and torn down in `.whenComplete`:
///
///     ).whenComplete(() {
///       scrollController.dispose();
///       commentController.dispose();
///     });
///
/// whenComplete fires the moment Navigator.pop is called — NOT when the
/// closing animation ends. The sheet is still on screen and the TextField is
/// still mounted and still listening, so disposing its controller there pulls
/// the ground out from under a live widget:
///
///     'package:flutter/src/widgets/framework.dart':
///     Failed assertion: '_dependents.isEmpty': is not true
///
/// The TextField then reports an infinite height mid-layout, which is the
/// "RenderFlex overflowed by Infinity pixels" that follows. It only appeared
/// when the sheet was flicked down FAST: wait for the animation and the widget
/// is already gone before the dispose lands, so the race never opens.
///
/// A State's dispose() runs after the element is unmounted, which is the one
/// moment that is always safe. Same fix as the weight-logging sheet.
///
/// ConsumerStatefulWidget rather than StatefulWidget: the tree below hands
/// `ref` to the shared action helpers, and a plain State has none.
class _CommentsSheet extends ConsumerStatefulWidget {
  const _CommentsSheet({required this.post});

  final Post post;

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  final commentController = TextEditingController();
  final scrollController = ScrollController();

  /// Pagination: start with 15 comments, load 15 more on scroll-to-bottom.
  static const pageSize = 15;
  final limitN = ValueNotifier<int>(pageSize);

  /// How many are currently loaded — set by the builder below.
  int lastCount = 0;

  @override
  void initState() {
    super.initState();
    scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!scrollController.hasClients) return;
    final pos = scrollController.position;
    // Near the bottom AND the last batch filled the limit (so there may be
    // more) → request the next page.
    if (pos.pixels >= pos.maxScrollExtent - 200 && lastCount >= limitN.value) {
      limitN.value += pageSize;
    }
  }

  @override
  void dispose() {
    // Removed before disposing: the listener was attached to a local variable
    // with nothing ever detaching it, and its lifetime is now the State's.
    scrollController.removeListener(_onScroll);
    scrollController.dispose();
    limitN.dispose();
    commentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    return ValueListenableBuilder<int>(
      valueListenable: limitN,
      builder: (ctx, limit, _) => Consumer(
      builder: (context, sheetRef, _) {
        final commentsAsync = sheetRef.watch(
          commentsStreamProvider((postId: post.id, limit: limit)),
        );

        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).viewPadding.bottom + 2.h,
          ),
          child: SizedBox(
            height: 72.h,
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(5.w, 2.h, 3.w, 1.h),
                  child: Row(
                    children: [
                      Text('comments_capital'.tr(context), style: Hp.title),
                      const Spacer(),
                      Pressable(
                        onTap: () => Navigator.pop(ctx),
                        child: Container(
                          width: 10.w,
                          height: 10.w,
                          decoration: const BoxDecoration(
                            color: Hp.fill,
                            shape: BoxShape.circle,
                          ),
                          child: AppGlyph(
                            PhosphorIconsDuotone.x,
                            size: NxIconSize.sm,
                            color: Hp.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Hp.line),
                Expanded(
                  child: commentsAsync.when(
                    loading: () => const SkeletonListPage(count: 5),
                    error: (e, st) => Center(
                      child: Text(
                        "${'error_loading_comments'.tr(context)}$e",
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: Hp.muted,
                        ),
                      ),
                    ),
                    data: (comments) {
                      lastCount = comments.length;
                      final myUid = sheetRef
                          .read(authStateProvider)
                          .asData
                          ?.value
                          ?.uid;
                      // Hide comments from blocked users (App Store 1.2).
                      final blocked = sheetRef
                              .read(currentUserModelProvider)
                              .asData
                              ?.value
                              ?.blockedUsers ??
                          const <String>[];
                      if (blocked.isNotEmpty) {
                        comments = comments
                            .where((c) => !blocked.contains(c.userId))
                            .toList();
                      }
                      if (comments.isEmpty) {
                        return Center(
                          child: Text(
                            'no_comments_yet_capital'.tr(context),
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: Hp.muted,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        );
                      }

                      // Full batch → there may be more to page in.
                      final hasMore = comments.length >= limit;
                      return ListView.separated(
                        controller: scrollController,
                        padding: EdgeInsets.symmetric(
                          horizontal: 5.w,
                          vertical: 2.h,
                        ),
                        itemCount: comments.length + (hasMore ? 1 : 0),
                        separatorBuilder: (context, index) =>
                            SizedBox(height: 1.5.h),
                        itemBuilder: (context, index) {
                          if (index >= comments.length) {
                            return Padding(
                              padding: EdgeInsets.symmetric(vertical: 2.h),
                              child: const Center(
                                child: SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Hp.muted,
                                  ),
                                ),
                              ),
                            );
                          }
                          final comment = comments[index];
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              UserAvatar(
                                size: 9.w,
                                imageRef: comment.userAvatar,
                                initials: comment.userName.trim().isEmpty
                                    ? ''
                                    : String.fromCharCode(
                                        comment.userName.trim().runes.first,
                                      ),
                              ),
                              SizedBox(width: 2.w),
                              // A bubble, the shape every messaging app gives a
                              // reply. Bare text beside an avatar read as a
                              // line of a list, not as something someone SAID.
                              Expanded(
                                child: Container(
                                  padding: EdgeInsets.fromLTRB(
                                    NxSpace.sm,
                                    NxSpace.xs,
                                    NxSpace.sm,
                                    NxSpace.xs,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Hp.fill,
                                    borderRadius: BorderRadiusDirectional.only(
                                      topEnd: Radius.circular(NxRadius.lg),
                                      bottomStart: Radius.circular(NxRadius.lg),
                                      bottomEnd: Radius.circular(NxRadius.lg),
                                      topStart: const Radius.circular(4),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              comment.userName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: NxType.body.copyWith(
                                                fontWeight: NxType.strong,
                                                color: Hp.ink,
                                                height: 1.3,
                                              ),
                                            ),
                                          ),
                                          SizedBox(width: NxSpace.xs),
                                          Text(
                                            _ago(comment.createdAt),
                                            style: Hp.caption,
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: NxSpace.xxs * 0.5),
                                      Text(comment.content, style: Hp.body),
                                    ],
                                  ),
                                ),
                              ),
                              // Owner-only edit/delete for this comment.
                              if (comment.userId == myUid)
                                PopupMenuButton<String>(
                                  padding: EdgeInsets.zero,
                                  icon: AppGlyph(PhosphorIconsDuotone.dotsThree,
                                      size: 16.sp,
                                      color: Hp.muted),
                                  onSelected: (v) {
                                    if (v == 'edit') {
                                      _showEditCommentSheet(
                                          context, ref, post, comment);
                                    } else if (v == 'delete') {
                                      _confirmDeleteComment(
                                          context, ref, post, comment);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Text(L.t('Edit', 'تعديل')),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text(
                                        L.t('Delete', 'حذف'),
                                        style: const TextStyle(
                                            color: Hp.danger),
                                      ),
                                    ),
                                  ],
                                )
                              // Non-owner: report the comment or block
                              // its author (App Store 1.2).
                              else
                                PopupMenuButton<String>(
                                  padding: EdgeInsets.zero,
                                  icon: AppGlyph(PhosphorIconsDuotone.dotsThree,
                                      size: 16.sp,
                                      color: Hp.muted),
                                  onSelected: (v) {
                                    if (v == 'report') {
                                      _confirmReport(
                                        context,
                                        ref,
                                        targetType: 'comment',
                                        targetId: comment.id,
                                        postId: post.id,
                                        reportedUserId: comment.userId,
                                        reportedUserName: comment.userName,
                                        contentSnapshot: comment.content,
                                      );
                                    } else if (v == 'block') {
                                      _confirmBlockUser(
                                        context,
                                        ref,
                                        blockedUid: comment.userId,
                                        blockedName: comment.userName,
                                      );
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: 'report',
                                      child: Text(L.t(
                                          'Report', 'إبلاغ')),
                                    ),
                                    PopupMenuItem(
                                      value: 'block',
                                      child: Text(
                                        L.t('Block user', 'حظر المستخدم'),
                                        style: const TextStyle(
                                            color: Hp.danger),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
                const Divider(height: 1, color: Hp.line),
                Padding(
                  padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 2.h),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: commentController,
                          minLines: 1,
                          maxLines: 3,
                          style: TextStyle(fontSize: 14.sp),
                          decoration: InputDecoration(
                            hintText: 'write_a_comment'.tr(context),
                            hintStyle: TextStyle(
                              color: Hp.faint,
                              fontSize: 14.sp,
                            ),
                            filled: true,
                            fillColor: Hp.fill,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(5.w),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 4.w,
                              vertical: 1.3.h,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 2.w),
                      IconButton(
                        onPressed: () async {
                          final content = commentController.text.trim();
                          if (content.isEmpty) return;

                          final authUser = sheetRef
                              .read(authStateProvider)
                              .asData
                              ?.value;
                          final userModel = sheetRef
                              .read(currentUserModelProvider)
                              .asData
                              ?.value;
                          if (authUser == null || userModel == null) {
                            return;
                          }

                          final now = DateTime.now();
                          final comment = Comment(
                            id: now.millisecondsSinceEpoch.toString(),
                            gymId: post.gymId,
                            postId: post.id,
                            userId: authUser.uid,
                            userName: _displayName(userModel),
                            // The ref, so a chosen avatar travels with the
                            // comment the same way it does with a post.
                            userAvatar: avatarRef(
                              photoUrl: userModel.photoUrl,
                              avatarId: userModel.avatarId,
                            ),
                            content: content,
                            createdAt: now,
                          );

                          commentController.clear();

                          try {
                            await sheetRef
                                .read(communityRepositoryProvider)
                                .addComment(post.id, comment);
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    "${'failed_to_comment'.tr(context)}$e",
                                  ),
                                ),
                              );
                            }
                          }
                        },
                        // The send button looks like the one action it is:
                        // an indigo disc, white glyph (mirrors in Arabic).
                        icon: Container(
                          width: 11.w,
                          height: 11.w,
                          decoration: const BoxDecoration(
                            color: Hp.orange,
                            shape: BoxShape.circle,
                          ),
                          child: AppGlyph(
                            PhosphorIconsDuotone.paperPlaneRight, matchTextDirection: true,
                            size: NxIconSize.sm,
                            color: Hp.onOrange,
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
      },
      ),
    );
  }
}
