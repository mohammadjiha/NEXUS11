import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../../core/widgets/ad_banner_widget.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../app_tour/tour_practice.dart';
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
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'community_screen/challenges.dart';
part 'community_screen/comments_sheet.dart';
part 'community_screen/community_actions.dart';
part 'community_screen/header_and_feed.dart';
part 'community_screen/leaderboard.dart';
part 'community_screen/post_card.dart';
part 'community_screen/post_details.dart';
part 'community_screen/post_sheets.dart';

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
                      MaterialPageRoute<void>(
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
}
