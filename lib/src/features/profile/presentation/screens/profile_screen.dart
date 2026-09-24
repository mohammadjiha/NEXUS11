import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../data/avatar_catalog.dart';
import '../../data/profile_photo_service.dart';
import '../../providers/body_metrics_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/inbody_ai_service.dart';
import 'avatar_picker_screen.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The header is dark and runs under the status bar, so its icons flip
      // to white. Scoped here so the rest of the app keeps dark ones.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
      backgroundColor: Colors.white,
      // No SafeArea at the top: the dark panel absorbs the inset itself, the
      // way the workout and hub headers do. SafeArea would have reserved a
      // white strip above it.
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _buildHeroSection(context, ref),
                    SizedBox(height: 1.5.h),
                    _buildSegmentTabs(ref),
                    SizedBox(height: 1.5.h),
                    _buildTabContent(context, ref),
                    SizedBox(height: 12.h), // padding for bottom nav
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  /// The row that sits ON the dark header panel.
  ///
  /// Title on the START edge beside the back button, not centred: the
  /// reference puts it there, and it leaves the settings button alone on the
  /// far side instead of squeezing a centred title between two controls.
  Widget _buildTopBar(BuildContext context) {
    return Row(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            }
          },
          child: Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              // Translucent white on the dark panel, so one widget works
              // whatever the panel's exact shade.
              color: Colors.white.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              // Carries matchTextDirection and flips in Arabic. The old
              // arrow_back_ios_new_rounded does NOT.
              Icons.arrow_back_rounded,
              size: 15.sp,
              color: Colors.white,
            ),
          ),
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: Text(
            'nav_profile'.tr(context),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -0.4,
            ),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => context.push('/profile_settings'),
          child: Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.tune_rounded,
              size: 15.sp,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeroSection(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(profileUserProvider);

    return userAsync.when(
      // This sits inside Column > SingleChildScrollView (build(), above), so
      // height here is unbounded. SkeletonListPage measures that itself and
      // shrink-wraps — see the note on its build(). It used to throw and take
      // the whole Scaffold's layout down with it.
      loading: () => const SkeletonListPage(count: 5),
      error: (e, st) =>
          Center(child: Text('${'error_loading_profile'.tr(context)}: $e')),
      data: (user) {
        return Container(
          color: Colors.white,
          padding: EdgeInsets.only(bottom: 2.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Cover Image
              // One dark panel holding the header row, with rounded bottom
              // corners — the avatar straddles its lower edge.
              //
              // The bar and the cover used to be two separate widgets: a
              // white row, then a black strip under it. Merging them is what
              // the reference shows, and it removes a seam that existed for
              // no reason.
              //
              // The old cover was a gradient from #1C1C1E to #2C2C2E and back
              // — stops 16 units apart, which is not a visible gradient. Flat
              // ink says the same thing honestly.
              Container(
                width: double.infinity,
                padding: EdgeInsetsDirectional.only(
                  start: 4.8.w,
                  end: 4.8.w,
                  top: MediaQuery.paddingOf(context).top + 1.5.h,
                  // Deep enough that the avatar can sit half on the panel and
                  // half on the white below it.
                  bottom: 6.h,
                ),
                decoration: BoxDecoration(
                  color: NexusPalette.ink,
                  borderRadius: BorderRadiusDirectional.only(
                    bottomStart: Radius.circular(7.w),
                    bottomEnd: Radius.circular(7.w),
                  ).resolve(Directionality.of(context)),
                ),
                child: _buildTopBar(context),
              ),
              // Avatar and Info
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.8.w),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Transform.translate(
                      // Half the frame's height, so it straddles the panel's
                      // bottom edge instead of hanging below it.
                      offset: Offset(0, -5.h),
                      child: _avatarFrame(context, ref, user),
                    ),
                    Transform.translate(
                      offset: Offset(0, -3.5.h),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user['name'] as String,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 24.sp,
                              fontWeight: FontWeight.w900,
                              color: NexusPalette.ink,
                              letterSpacing: -0.8,
                              height: 1.2,
                            ),
                          ),
                          SizedBox(height: 0.2.h),
                          Text(
                            '${user['handle']} · ${user['gym']}',
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: NexusPalette.muted,
                            ),
                          ),
                          SizedBox(height: 1.h),
                          Text(
                            user['bio'] as String,
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: NexusPalette.ink,
                              height: 1.4,
                            ),
                          ),
                          SizedBox(height: 1.5.h),
                          Wrap(
                            spacing: 2.w,
                            runSpacing: 1.h,
                            children: (user['tags'] as List)
                                .cast<Map<String, Object>>()
                                .map<Widget>((tag) {
                                  return Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 3.w,
                                      vertical: 0.5.h,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Color(tag['bg'] as int),
                                      borderRadius: BorderRadius.circular(3.w),
                                    ),
                                    child: Text(
                                      tag['name'] as String,
                                      style: TextStyle(
                                        fontSize: 13.sp,
                                        fontWeight: FontWeight.w700,
                                        color: Color(tag['color'] as int),
                                      ),
                                    ),
                                  );
                                })
                                .toList(),
                          ),
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton(
                                  onPressed: () =>
                                      context.push('/profile_settings'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: kBrandOrange,
                                    padding: EdgeInsets.symmetric(
                                      vertical: 1.8.h,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    elevation: 0,
                                  ),
                                  child: Text(
                                    'edit_profile'.tr(context),
                                    style: TextStyle(
                                      fontSize: 16.sp,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(width: 2.w),
                              if (user['role'] == 'coach' ||
                                  user['role'] == 'admin' ||
                                  user['role'] == 'owner' ||
                                  user['role'] == 'gym_admin')
                                GestureDetector(
                                  onTap: () =>
                                      context.push('/members_management'),
                                  child: Container(
                                    width: 12.w,
                                    height: 12.w,
                                    decoration: BoxDecoration(
                                      color: NexusPalette.fill,
                                      borderRadius: BorderRadius.circular(3.w),
                                    ),
                                    child: Icon(
                                      Icons.people_alt_rounded,
                                      color: kBrandOrange,
                                      size: 19.sp,
                                    ),
                                  ),
                                ),
                              if (user['role'] == 'coach' ||
                                  user['role'] == 'admin' ||
                                  user['role'] == 'owner' ||
                                  user['role'] == 'gym_admin')
                                SizedBox(width: 2.w),
                              GestureDetector(
                                onTap: () => context.push('/profile_settings'),
                                child: _buildIconButton(
                                  Icons.settings_outlined,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Stats Row
              Container(
                decoration: const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: NexusPalette.line),
                    bottom: BorderSide(color: NexusPalette.line),
                  ),
                ),
                child: Row(
                  children: [
                    _buildStatItem(
                        user['workouts'] as String, L.t('Workouts', 'تمارين')),
                    _buildDivider(),
                    _buildStatItem(
                        user['streak'] as String, L.t('Streak', 'تتابع')),
                    _buildDivider(),
                    _buildStatItem(
                      user['progress'] as String,
                      L.t('Progress', 'تقدّم'),
                      valColor: NexusPalette.good,
                    ),
                    _buildDivider(),
                    _buildStatItem(user['thisWeek'] as String,
                        L.t('This Week', 'هذا الأسبوع')),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _handleRenewTap(BuildContext context, Map<String, dynamic> user) {
    final coachUid = (user['assignedCoachUid'] as String?)?.trim();
    final playerUid = (user['uid'] as String?)?.trim();
    final gymId = (user['gymId'] as String?)?.trim();

    if (coachUid != null &&
        coachUid.isNotEmpty &&
        playerUid != null &&
        playerUid.isNotEmpty) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => HumanCoachChatScreen(
            chatId: '${playerUid}_$coachUid',
            participantName:
                (user['assignedCoachName'] as String?)?.trim().isNotEmpty ??
                    false
                ? (user['assignedCoachName'] as String).trim()
                : 'dash_assigned_coach'.tr(context),
          ),
        ),
      );
      return;
    }

    if (gymId != null && gymId.isNotEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('renew_contact_gym'.tr(context))));
      return;
    }

    context.push('/payment');
  }

  /// The avatar, set in a white squircle that cuts into the dark header.
  ///
  /// The frame is a rounded SQUARE, not a ring — that's what makes the shape
  /// read as a notch carved out of the panel rather than as a circle with a
  /// thick white outline. It's also why the avatar can't just carry a
  /// `borderWidth`: a circular border of any thickness is still a circle.
  ///
  /// The photo is a SQUIRCLE too, not a circle.
  ///
  /// That's what closes the gap. A circle inside a rounded square leaves four
  /// crescents of white at the corners that no amount of scaling removes —
  /// growing the circle to cover them makes it overflow the flat edges first.
  /// Matching the two shapes means the photo tracks the frame all the way
  /// round, and the white becomes an even border instead of four gaps.
  ///
  /// The corner radius is 34% of the side. Much lower and it looks like a
  /// square with rounded corners; at 50% it becomes a circle and the effect
  /// disappears entirely.
  Widget _avatarFrame(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> user,
  ) {
    final frame = 24.w;
    // A thin, even orange border — the same width on the flats AND in the
    // corners, which only works because both shapes are squircles.
    final inset = 1.2.w;
    final inner = frame - inset * 2;

    return SizedBox(
      width: frame,
      height: frame,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // The border itself, drawn as a filled shape rather than a
          // Border.all: a border is painted INSIDE the box, so the photo
          // stacked on top would cover it. A filled squircle with the photo
          // inset on top leaves exactly `inset` of orange showing all round.
          Container(
            width: frame,
            height: frame,
            decoration: BoxDecoration(
              color: kBrandOrange,
              borderRadius: BorderRadius.circular(frame * 0.34),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Tapping the avatar opens the picker. Before, the only way to
            // change it was Settings -> Profile photo, and nothing on the
            // avatar said so.
            onTap: () => _openAvatarPicker(context, ref, user),
            child: ClipRRect(
              // Clipped to the frame's own curve, inset by the border. Using
              // UserAvatar's circle here is what left the corner gaps.
              borderRadius: BorderRadius.circular(
                frame * 0.34 - inset,
              ),
              child: SizedBox(
                width: inner,
                height: inner,
                child: UserAvatar(
                  // Square, not round: the ClipRRect above supplies the shape,
                  // and a circle inside it would clip twice and shrink again.
                  size: inner,
                  shape: BoxShape.rectangle,
                  photoUrl: user['photoUrl'] as String?,
                  avatarId: user['avatarId'] as String?,
                  initials: user['initials'] as String,
                ),
              ),
            ),
          ),

          // Edit badge, hanging off the frame's bottom-start corner.
          //
          // IgnorePointer: the badge sits INSIDE the tap target, so without it
          // a tap that lands on the badge would miss the GestureDetector
          // behind it and do nothing.
          PositionedDirectional(
            bottom: -1.2.w,
            start: -1.2.w,
            child: IgnorePointer(
              child: Container(
                width: 8.w,
                height: 8.w,
                decoration: BoxDecoration(
                  color: kBrandOrange,
                  shape: BoxShape.circle,
                  // White. Ink was tried and read as a black outline against
                  // the orange frame — see the reference, where the badge has
                  // a white ring.
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.edit_rounded,
                  color: Colors.white,
                  size: 12.sp,
                ),
              ),
            ),
          ),

          // Online dot, on the opposite corner so the two never collide.
          PositionedDirectional(
            bottom: 0.4.w,
            end: 0.4.w,
            child: IgnorePointer(
              child: Container(
                width: 4.5.w,
                height: 4.5.w,
                decoration: BoxDecoration(
                  color: NexusPalette.good,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens the avatar picker, and refreshes the profile when it saves.
  ///
  /// The picker writes `avatarId` itself; this only has to invalidate the
  /// aggregate provider so the header redraws.
  Future<void> _openAvatarPicker(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> user,
  ) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AvatarPickerScreen(
          currentAvatarId: user['avatarId'] as String?,
          hasPhoto: ((user['photoUrl'] as String?) ?? '').isNotEmpty,
          onUpload: () async {
            final ok = await pickCropAndUploadProfilePhoto(context, ref);
            // Close the picker on success — the uploaded photo outranks any
            // avatar, so there is nothing left to choose here.
            if (ok && context.mounted) Navigator.pop(context, true);
          },
        ),
      ),
    );
    if (saved ?? false) ref.invalidate(profileUserProvider);
  }

  Widget _buildIconButton(IconData icon) {
    return Container(
      width: 11.w,
      height: 11.w,
      decoration: const BoxDecoration(
        color: NexusPalette.fill,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: NexusPalette.ink, size: 16.sp),
    );
  }

  Widget _buildStatItem(String val, String lbl, {Color? valColor}) {
    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.5.h, horizontal: 1.w),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                val,
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: valColor ?? NexusPalette.ink,
                ),
              ),
            ),
            SizedBox(height: 0.3.h),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                lbl.toUpperCase(),
                style: TextStyle(
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w700,
                  color: NexusPalette.muted,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDivider() {
    return Container(width: 1, height: 5.h, color: NexusPalette.fill);
  }

  Widget _buildSegmentTabs(WidgetRef ref) {
    final currentTab = ref.watch(profileTabProvider);
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(0.5.w),
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        children: [
          _buildTabItem(ref, L.t('Overview', 'نظرة عامة'), ProfileTab.overview,
              currentTab),
          _buildTabItem(
              ref, L.t('Stats', 'إحصائيات'), ProfileTab.stats, currentTab),
          _buildTabItem(
              ref, L.t('Records', 'أرقام قياسية'), ProfileTab.records, currentTab),
        ],
      ),
    );
  }

  Widget _buildTabItem(
    WidgetRef ref,
    String label,
    ProfileTab tab,
    ProfileTab currentTab,
  ) {
    final isSelected = currentTab == tab;
    return Expanded(
      child: GestureDetector(
        onTap: () => ref.read(profileTabProvider.notifier).setTab(tab),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(vertical: 1.2.h),
          decoration: BoxDecoration(
            // Orange pill, no shadow. The white-on-grey pill was the only
            // raised surface left on a page of flat cards.
            color: isSelected ? kBrandOrange : Colors.transparent,
            borderRadius: BorderRadius.circular(99),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w900,
              color: isSelected ? Colors.white : NexusPalette.muted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabContent(BuildContext context, WidgetRef ref) {
    final currentTab = ref.watch(profileTabProvider);
    switch (currentTab) {
      case ProfileTab.overview:
        return _buildOverviewTab(context, ref);
      case ProfileTab.stats:
        return _buildStatsTab(context, ref);
      case ProfileTab.records:
        return const _RecordsTab();
    }
  }

  Widget _buildOverviewTab(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(profileMetricsUiProvider);
    return Column(
      children: [
        _buildSection(
          title: 'body_metrics'.tr(context),
          actionText: 'update'.tr(context),
          onActionTap: () => _showUpdateMetricsBottomSheet(context, ref),
          child: Column(
            children: [
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  childAspectRatio: 1.2,
                ),
                itemCount: metrics.length,
                itemBuilder: (ctx, idx) {
                  final m = metrics[idx];
                  final isRightEdge = (idx + 1) % 3 == 0;
                  final isBottomEdge = idx >= metrics.length - 3;
                  return Container(
                    decoration: BoxDecoration(
                      border: Border(
                        right: isRightEdge
                            ? BorderSide.none
                            : const BorderSide(color: NexusPalette.line),
                        bottom: isBottomEdge
                            ? BorderSide.none
                            : const BorderSide(color: NexusPalette.line),
                      ),
                    ),
                    padding: EdgeInsets.all(2.5.w),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        RichText(
                          text: TextSpan(
                            children: [
                              TextSpan(
                                text: m['val'] as String,
                                style: TextStyle(
                                  fontSize: 20.sp,
                                  fontWeight: FontWeight.w800,
                                  color: NexusPalette.ink,
                                ),
                              ),
                              TextSpan(
                                text: m['unit'] as String,
                                style: TextStyle(
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w600,
                                  color: NexusPalette.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 0.3.h),
                        Text(
                          m['label'] as String,
                          style: TextStyle(
                            fontSize: 13.sp,
                            color: NexusPalette.muted,
                          ),
                        ),
                        SizedBox(height: 0.5.h),
                        Text(
                          m['trend'] as String,
                          style: TextStyle(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w800,
                            color: m['isNeutral'] as bool
                                ? NexusPalette.muted
                                : (m['isUp'] as bool
                                      ? NexusPalette.good
                                      : NexusPalette.bad),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPhotoCard(String month, String change, Color bg) {
    return Container(
      width: 20.w,
      height: 26.w,
      margin: EdgeInsetsDirectional.only(end: 2.w),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Stack(
        children: [
          Align(
            child: Icon(
              Icons.person,
              color: Colors.white.withValues(alpha: 0.15),
              size: 18.w,
            ),
          ),
          PositionedDirectional(
            bottom: 0,
            start: 0,
            end: 0,
            child: Container(
              padding: EdgeInsets.all(1.5.w),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.7),
                    Colors.transparent,
                  ],
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    month,
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                  Text(
                    change,
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w800,
                      color: NexusPalette.good,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddPhotoCard() {
    return Container(
      width: 20.w,
      height: 26.w,
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: NexusPalette.line,
        ), // Dashboard dash pattern requires custom painter
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: EdgeInsets.all(1.5.w),
            decoration: BoxDecoration(
              color: NexusPalette.line,
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: Icon(
              Icons.add_rounded,
              color: NexusPalette.muted,
              size: 16.sp,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            'Add Photo',
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: NexusPalette.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBadgeCard(
    String emoji,
    String title,
    Color bg, {
    bool locked = false,
  }) {
    return Container(
      width: 18.w,
      margin: EdgeInsetsDirectional.only(end: 2.w),
      child: Opacity(
        opacity: locked ? 0.4 : 1.0,
        child: Column(
          children: [
            Container(
              width: 14.w,
              height: 14.w,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(4.w),
              ),
              alignment: Alignment.center,
              child: Text(emoji, style: TextStyle(fontSize: 22.sp)),
            ),
            SizedBox(height: 1.h),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w800,
                color: NexusPalette.ink,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsTab(BuildContext context, WidgetRef ref) {
    final freq = ref.watch(muscleFreqProvider);
    final volume = ref.watch(monthlyVolumeProvider);
    final activity = ref.watch(weeklyActivityProvider);

    return Column(
      children: [
        _buildSection(
          // No actionText. It used to read "Current Week" in the accent
          // colour, which looks like a control — but _buildSection only wires
          // onActionTap where it is passed, and this call never passed one.
          // It was a dead button, and a dead button is worse than no button.
          title: 'weekly_activity'.tr(context),
          child: Padding(
            padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildActivityBar(
                  'S',
                  activity[5],
                  NexusPalette.ink,
                  isToday: DateTime.now().weekday == 6,
                ),
                _buildActivityBar(
                  'S',
                  activity[6],
                  NexusPalette.ink,
                  isToday: DateTime.now().weekday == 7,
                ),
                _buildActivityBar(
                  'M',
                  activity[0],
                  NexusPalette.ink,
                  isToday: DateTime.now().weekday == 1,
                ),
                _buildActivityBar(
                  'T',
                  activity[1],
                  NexusPalette.ink,
                  isToday: DateTime.now().weekday == 2,
                ),
                _buildActivityBar(
                  'W',
                  activity[2],
                  NexusPalette.ink,
                  isToday: DateTime.now().weekday == 3,
                ),
                _buildActivityBar(
                  'T',
                  activity[3],
                  NexusPalette.ink,
                  isToday: DateTime.now().weekday == 4,
                ),
                _buildActivityBar(
                  'F',
                  activity[4],
                  NexusPalette.ink,
                  isToday: DateTime.now().weekday == 5,
                ),
              ],
            ),
          ),
        ),
        _buildSection(
          title: 'last_30_days_volume'.tr(context),
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.2,
            children: [
              _buildVolGridItem(
                volume['sessions'] as String,
                'sessions'.tr(context),
                '',
              ),
              _buildVolGridItem(
                volume['totalSets'] as String,
                'total_sets'.tr(context),
                '',
              ),
              _buildVolGridItem(
                volume['gymTime'] as String,
                'gym_time'.tr(context),
                '',
              ),
            ],
          ),
        ),
        _buildSection(
          title: 'muscle_frequency'.tr(context),
          actionText: 'last_7_days'.tr(context),
          child: Padding(
            padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
            child: freq.isEmpty
                ? Center(
                    child: Padding(
                      padding: EdgeInsets.all(4.w),
                      child: Text(
                        'no_data_yet'.tr(context),
                        style: const TextStyle(color: NexusPalette.muted),
                      ),
                    ),
                  )
                : Builder(
                    builder: (context) {
                      final maxSets = freq.fold<int>(
                        18,
                        (max, m) =>
                            (m['sets'] as int) > max ? (m['sets'] as int) : max,
                      );
                      return Column(
                        children: freq.map((m) {
                          final double percent = ((m['sets'] as int) / maxSets)
                              .clamp(0.0, 1.0);
                          return Padding(
                            padding: EdgeInsets.only(bottom: 1.h),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 20.w,
                                  child: Text(
                                    m['name'] as String,
                                    style: TextStyle(
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w700,
                                      color: NexusPalette.ink,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    height: 0.8.h,
                                    decoration: BoxDecoration(
                                      color: NexusPalette.fill,
                                      borderRadius: BorderRadius.circular(1.w),
                                    ),
                                    alignment: AlignmentDirectional.centerStart,
                                    child: FractionallySizedBox(
                                      widthFactor: percent,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: Color(m['color'] as int),
                                          borderRadius: BorderRadius.circular(
                                            1.w,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(width: 3.w),
                                SizedBox(
                                  width: 8.w,
                                  child: Text(
                                    '${m['sets']}',
                                    textAlign: TextAlign.end,
                                    style: TextStyle(
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w800,
                                      color: NexusPalette.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildVolGridItem(
    String val,
    String lbl,
    String trend, {
    bool neutral = false,
    double? valSize,
  }) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          right: BorderSide(color: NexusPalette.line),
          bottom: BorderSide(color: NexusPalette.line),
        ),
      ),
      padding: EdgeInsets.all(2.5.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            val,
            style: TextStyle(
              fontSize: valSize ?? 20.sp,
              fontWeight: FontWeight.w800,
              color: NexusPalette.ink,
            ),
          ),
          SizedBox(height: 0.3.h),
          Text(
            lbl,
            style: TextStyle(fontSize: 13.sp, color: NexusPalette.muted),
          ),
          SizedBox(height: 0.5.h),
          Text(
            trend,
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w800,
              color: neutral
                  ? NexusPalette.muted
                  : NexusPalette.good,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActivityBar(
    String day,
    int val,
    Color color, {
    bool isToday = false,
  }) {
    const maxVal = 20; // assumed max sets per day for scaling
    final heightFactor = (val / maxVal).clamp(0.0, 1.0);
    return Expanded(
      child: Column(
        children: [
          Container(
            height: 10.h,
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: heightFactor > 0 ? heightFactor : 0.05,
              child: Container(
                width: double.infinity,
                margin: EdgeInsets.symmetric(horizontal: 0.5.w),
                decoration: BoxDecoration(
                  color: isToday
                      ? kBrandOrange
                      : color.withValues(alpha: val == 0 ? 0.2 : 1.0),
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(1.w),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            day,
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: isToday ? FontWeight.w800 : FontWeight.w700,
              color: isToday
                  ? NexusPalette.ink
                  : NexusPalette.faint,
            ),
          ),
        ],
      ),
    );
  }


  /// Thin shim over [_ProfileSection] so the five existing call sites here
  /// stay as they are while _RecordsTab, which is a separate widget, can use
  /// the same chrome. One definition of the card, two users.
  Widget _buildSection({
    required String title,
    String? actionText,
    VoidCallback? onActionTap,
    required Widget child,
  }) =>
      _ProfileSection(
        title: title,
        actionText: actionText,
        onActionTap: onActionTap,
        child: child,
      );

  void _showUpdateMetricsBottomSheet(BuildContext context, WidgetRef ref) {
    final currentMetrics = ref.read(bodyMetricsProvider).value ?? const BodyMetrics();
    final weightCtrl = TextEditingController(
      text: currentMetrics.weight.toString(),
    );
    final heightCtrl = TextEditingController(
      text: currentMetrics.height.toString(),
    );
    final fatCtrl = TextEditingController(
      text: currentMetrics.bodyFat.toString(),
    );
    final muscleCtrl = TextEditingController(
      text: currentMetrics.muscleMass.toString(),
    );
    final waistCtrl = TextEditingController(
      text: currentMetrics.waist.toString(),
    );

    // New Fields
    final fatFreeMassCtrl = TextEditingController(
      text: currentMetrics.fatFreeMass.toString(),
    );
    final waterCtrl = TextEditingController(
      text: currentMetrics.water.toString(),
    );
    final bmrCtrl = TextEditingController(text: currentMetrics.bmr.toString());
    final visceralFatCtrl = TextEditingController(
      text: currentMetrics.visceralFat.toString(),
    );
    final metabolicAgeCtrl = TextEditingController(
      text: currentMetrics.metabolicAge.toString(),
    );
    bool isAnalyzing = false;
    String errorMsg = '';

    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            Future<void> handlePickAndScan() async {
              setState(() {
                isAnalyzing = true;
                errorMsg = '';
              });

              try {
                final result = await FilePicker.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: [
                    'jpg',
                    'jpeg',
                    'png',
                    'webp',
                    'pdf',
                    'doc',
                    'docx',
                  ],
                  withData: true,
                );

                final image = result?.files.single;
                if (image != null) {
                  final bytes = image.bytes;
                  if (bytes == null || bytes.isEmpty) {
                    throw Exception('Selected file is empty or cannot be read');
                  }

                  final aiService = ref.read(inbodyAiServiceProvider);
                  final mime = aiService.mimeTypeFor(image.name);

                  final data = await aiService.parseInBodyFile(
                    fileBytes: bytes,
                    mimeType: mime,
                  );

                  setState(() {
                    weightCtrl.text = data['weight'].toString();
                    heightCtrl.text = data['height'].toString();
                    fatCtrl.text = data['bodyFat'].toString();
                    muscleCtrl.text = data['muscleMass'].toString();
                    fatFreeMassCtrl.text = data['fatFreeMass'].toString();
                    waterCtrl.text = data['water'].toString();
                    bmrCtrl.text = data['bmr'].toString();
                    visceralFatCtrl.text = data['visceralFat'].toString();
                    metabolicAgeCtrl.text = data['metabolicAge'].toString();
                  });

                  await ref
                      .read(bodyMetricsProvider.notifier)
                      .updateMetrics(
                        weight: _toDouble(data['weight']),
                        height: _toDouble(data['height']),
                        bodyFat: _toDouble(data['bodyFat']),
                        muscleMass: _toDouble(data['muscleMass']),
                        fatFreeMass: _toDouble(data['fatFreeMass']),
                        water: _toDouble(data['water']),
                        bmr: _toDouble(data['bmr']),
                        visceralFat: _toDouble(data['visceralFat']),
                        metabolicAge: _toDouble(data['metabolicAge']),
                      );
                }
              } catch (e) {
                setState(() => errorMsg = e.toString());
              } finally {
                setState(() => isAnalyzing = false);
              }
            }

            return Container(
              height: 90.h,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
              ),
              padding: EdgeInsets.fromLTRB(
                5.w,
                2.h,
                5.w,
                MediaQuery.of(ctx).viewInsets.bottom +
                    MediaQuery.of(ctx).viewPadding.bottom +
                    2.h,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 12.w,
                      height: 0.6.h,
                      decoration: BoxDecoration(
                        color: NexusPalette.line,
                        borderRadius: BorderRadius.circular(1.w),
                      ),
                    ),
                  ),
                  SizedBox(height: 3.h),
                  Text(
                    'update_body_metrics'.tr(context),
                    style: TextStyle(
                      fontSize: 20.sp,
                      fontWeight: FontWeight.w800,
                      color: NexusPalette.ink,
                    ),
                  ),
                  SizedBox(height: 3.h),

                  // InBody Scan Button
                  GestureDetector(
                    onTap: isAnalyzing ? null : handlePickAndScan,
                    child: Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(vertical: 2.h),
                      decoration: BoxDecoration(
                        // Was a blue-to-violet gradient — a colour pair that
                        // appears nowhere else in the app.
                        color: kBrandOrange,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: isAnalyzing
                          ? const Center(
                              child: CircularProgressIndicator(
                                color: Colors.white,
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.document_scanner_rounded,
                                  color: Colors.white,
                                  size: 18.sp,
                                ),
                                SizedBox(width: 2.w),
                                Text(
                                  'scan_inbody_file_ai'.tr(context),
                                  style: TextStyle(
                                    fontSize: 15.sp,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  SizedBox(height: 1.h),
                  Center(
                    child: Text(
                      'extracts_scan_file_desc'.tr(context),
                      style: TextStyle(
                        fontSize: 15.sp,
                        color: NexusPalette.muted,
                      ),
                    ),
                  ),
                  if (errorMsg.isNotEmpty) ...[
                    SizedBox(height: 1.h),
                    Text(
                      errorMsg,
                      style: TextStyle(
                        color: Colors.red,
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  SizedBox(height: 3.h),

                  // Manual Inputs
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput('Weight (kg)', weightCtrl),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildInput('Height (cm)', heightCtrl),
                              ),
                            ],
                          ),
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput('Body Fat (%)', fatCtrl),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildInput('Muscle (kg)', muscleCtrl),
                              ),
                            ],
                          ),
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput(
                                  'Fat Free (kg)',
                                  fatFreeMassCtrl,
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildInput('Water (kg)', waterCtrl),
                              ),
                            ],
                          ),
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput('BMR (kcal)', bmrCtrl),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildInput(
                                  'Visceral Fat',
                                  visceralFatCtrl,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput(
                                  'Metabolic Age',
                                  metabolicAgeCtrl,
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildInput('Waist (cm)', waistCtrl),
                              ),
                            ],
                          ),
                          SizedBox(height: 4.h),
                        ],
                      ),
                    ),
                  ),

                  // Save Button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final weight = double.tryParse(weightCtrl.text.trim());
                        final height = double.tryParse(heightCtrl.text.trim());
                        final bodyFat = double.tryParse(fatCtrl.text.trim());
                        final muscleMass = double.tryParse(
                          muscleCtrl.text.trim(),
                        );

                        if (weight == null ||
                            weight <= 0 ||
                            height == null ||
                            height <= 0 ||
                            bodyFat == null ||
                            bodyFat <= 0 ||
                            muscleMass == null ||
                            muscleMass <= 0) {
                          setState(() {
                            errorMsg =
                                'Please fill weight, height, body fat, and muscle mass.';
                          });
                          return;
                        }

                        final newMetrics = ref.read(
                          bodyMetricsProvider.notifier,
                        );
                        await newMetrics.updateMetrics(
                          weight: weight,
                          height: height,
                          bodyFat: bodyFat,
                          muscleMass: muscleMass,
                          waist: double.tryParse(waistCtrl.text.trim()),
                          bmr: double.tryParse(bmrCtrl.text.trim()),
                          visceralFat: double.tryParse(visceralFatCtrl.text),
                          fatFreeMass: double.tryParse(
                            fatFreeMassCtrl.text.trim(),
                          ),
                          water: double.tryParse(waterCtrl.text.trim()),
                          metabolicAge: double.tryParse(
                            metabolicAgeCtrl.text.trim(),
                          ),
                        );
                        if (context.mounted) context.pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NexusPalette.ink,
                        padding: EdgeInsets.symmetric(vertical: 1.8.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        elevation: 0,
                      ),
                      child: Text(
                        'save_changes'.tr(context),
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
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

  Widget _buildInput(String label, TextEditingController controller) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
            color: NexusPalette.muted,
          ),
        ),
        SizedBox(height: 0.8.h),
        TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: TextStyle(
            fontSize: 20.sp,
            fontWeight: FontWeight.w800,
            color: NexusPalette.ink,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: NexusPalette.fill,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide: BorderSide.none,
            ),
            contentPadding: EdgeInsets.symmetric(
              horizontal: 4.w,
              vertical: 1.8.h,
            ),
          ),
        ),
      ],
    );
  }

  double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }
}

/// The white rounded card every profile section sits in.
///
/// [actionText] is only rendered as tappable when [onActionTap] is given.
/// Passing text without a callback used to produce a GestureDetector with
/// onTap: null — accent-coloured text that looks like a button and does
/// nothing, which is how "Current Week" and "All ->" both shipped.
class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.title,
    required this.child,
    this.actionText,
    this.onActionTap,
  });

  final String title;
  final Widget child;
  final String? actionText;
  final VoidCallback? onActionTap;

  @override
  Widget build(BuildContext context) {
    final action = actionText == null
        ? null
        : Text(
            actionText!,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w700,
              color: onActionTap == null ? NexusPalette.muted : kBrandOrange,
            ),
          );

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.h),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w800,
                    color: NexusPalette.ink,
                  ),
                ),
                if (action != null)
                  onActionTap == null
                      ? action
                      : Pressable(onTap: onActionTap, child: action),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}


/// The Records tab, with its own "how many are showing" state.
///
/// WHY IT IS A SEPARATE WIDGET
/// ───────────────────────────
/// ProfileScreen is a ConsumerWidget, so it cannot remember a count. This was
/// previously a method on it that mapped EVERY record into a Column:
///
///     Column(children: records.map((r) { ... }).toList())
///
/// No limit, no builder. profileRecordsProvider returns one entry per exercise
/// the player has ever logged, sorted by weight — after a year that is 80-150
/// cards, all constructed and laid out every single time the tab is opened,
/// inside a Column that cannot recycle any of them.
///
/// The section even said "All ->" next to the title, implying what was on
/// screen was a preview. It wasn't; it was everything, and the arrow was a
/// dead GestureDetector with onTap: null.
class _RecordsTab extends ConsumerStatefulWidget {
  const _RecordsTab();

  @override
  ConsumerState<_RecordsTab> createState() => _RecordsTabState();
}

class _RecordsTabState extends ConsumerState<_RecordsTab> {
  static const _pageSize = 5;

  /// How many records are rendered. Grows by [_pageSize] per tap.
  int _shown = _pageSize;

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(profileRecordsProvider);
    final total = records.length;
    final shown = records.take(_shown).toList();
    final remaining = total - shown.length;

    return _ProfileSection(
      title: 'personal_records'.tr(context),
      // Replaces the dead "All ->". A count is honest about what is on screen
      // and, unlike the arrow, cannot be mistaken for something to press.
      actionText: total == 0 ? null : '${shown.length} / $total',
      child: Padding(
        padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
        child: total == 0
            ? Center(
                child: Padding(
                  padding: EdgeInsets.all(4.w),
                  child: Text(
                    'no_records_yet_go_lift'.tr(context),
                    style: const TextStyle(color: NexusPalette.muted),
                  ),
                ),
              )
            : Column(
                children: [
                  ...shown.map(_recordCard),
                  if (remaining > 0)
                    Pressable(
                      onTap: () => setState(
                        () => _shown = (_shown + _pageSize).clamp(0, total),
                      ),
                      child: Container(
                        width: double.infinity,
                        margin: EdgeInsets.only(top: 0.5.h),
                        padding: EdgeInsets.symmetric(vertical: 1.5.h),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: NexusPalette.fill,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        child: Text(
                          L.isAr
                              ? 'عرض ${remaining < _pageSize ? remaining : _pageSize} أكثر · باقي $remaining'
                              : 'Show ${remaining < _pageSize ? remaining : _pageSize} more · $remaining left',
                          style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w700,
                            color: kBrandOrange,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _recordCard(Map<String, dynamic> r) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.h),
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Row(
        children: [
          Container(
            width: 7.w,
            height: 7.w,
            decoration: BoxDecoration(
              color: Color(r['rankBg'] as int),
              borderRadius: BorderRadius.circular(2.w),
            ),
            alignment: Alignment.center,
            child: Text(
              r['rank'] as String,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w800,
                color: Color(r['rankColor'] as int),
              ),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r['name'] as String,
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: NexusPalette.ink,
                  ),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  r['date'] as String,
                  style: TextStyle(fontSize: 12.sp, color: NexusPalette.muted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                r['val'] as String,
                style: TextStyle(
                  fontSize: 17.sp,
                  fontWeight: FontWeight.w800,
                  color: NexusPalette.ink,
                ),
              ),
              SizedBox(height: 0.3.h),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.3.h),
                decoration: BoxDecoration(
                  color: NexusPalette.good.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(1.5.w),
                ),
                child: Text(
                  r['badge'] as String,
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w800,
                    color: NexusPalette.good,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
