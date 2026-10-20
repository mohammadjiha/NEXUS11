import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../achievements/presentation/achievements_section.dart';
import '../../../buddy/presentation/buddy_card.dart';
import '../../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../data/avatar_catalog.dart';
import '../../data/profile_photo_service.dart';
import '../../providers/body_metrics_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/inbody_ai_service.dart';
import 'avatar_picker_screen.dart';
import '../../../trial/presentation/trial_profile_card.dart';
import '../../../spotter/spot_chat_screen.dart' show SpotRecordCard;
import '../../../smart_workout/presentation/widgets/plan_questionnaire_widgets.dart'
    show PlanQuestionnaireProfileSection;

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
      backgroundColor: Ax.ground,
      // No SafeArea at the top: the dark panel absorbs the inset itself, the
      // way the workout and hub headers do. SafeArea would have reserved a
      // white strip above it.
      body: SafeArea(
        top: false,
        bottom: false,
        // The navy header is pinned: the page scrolls beneath it, under its
        // rounded corners. It is laid out first so the scroll area can start
        // where it ends, and painted last so its shadow falls on the cards.
        child: CustomMultiChildLayout(
          delegate: _PinnedHeaderLayout(overlap: 7.w),
          children: [
            LayoutId(
              id: _PinnedHeaderLayout.body,
              child: SingleChildScrollView(
                padding: EdgeInsets.only(top: 7.w + 2.h),
                child: Column(
                  children: [
                    _buildHeroSection(context, ref),
                    SizedBox(height: NxSpace.lg),
                    _buildSegmentTabs(ref),
                    SizedBox(height: NxSpace.sm),
                    _buildTabContent(context, ref),
                    SizedBox(height: 12.h), // padding for bottom nav
                  ],
                ),
              ),
            ),
            LayoutId(
              id: _PinnedHeaderLayout.header,
              child: _buildHeaderPanel(context),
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
    Widget roundButton(IconData icon, VoidCallback onTap, String label) =>
        Semantics(
          button: true,
          label: label,
          child: Pressable(
            onTap: onTap,
            child: Container(
              width: 11.w,
              height: 11.w,
              decoration: const BoxDecoration(
                color: Ax.heroRaised,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: NxIconSize.sm, color: Colors.white),
            ),
          ),
        );

    return Row(
      children: [
        roundButton(
          // Carries matchTextDirection and flips in Arabic.
          Icons.arrow_back_rounded,
          () {
            if (Navigator.canPop(context)) Navigator.pop(context);
          },
          L.t('Back', 'رجوع'),
        ),
        SizedBox(width: NxSpace.sm),
        Expanded(
          child: Text(
            'nav_profile'.tr(context),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NxType.title.copyWith(color: Colors.white),
          ),
        ),
        // THE settings entry. There used to be three controls on this screen
        // that all opened /profile_settings — this one, a gear beside the
        // edit button, and the edit button itself. Three doors to one room
        // make the player wonder which room each opens.
        roundButton(
          Icons.tune_rounded,
          () => context.push('/profile_settings'),
          L.t('Settings', 'الإعدادات'),
        ),
      ],
    );
  }

  /// The dark panel with the header row — pinned at the top of the screen.
  ///
  /// It used to be the first thing inside the hero, with the avatar
  /// straddling its lower edge. Pinned, anything straddling it would slide
  /// underneath and be cut off, so the avatar now opens the scrolling page
  /// just below it instead, and the panel no longer needs the extra depth it
  /// kept for the avatar's top half.
  Widget _buildHeaderPanel(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsetsDirectional.only(
        start: 4.8.w,
        end: 4.8.w,
        top: MediaQuery.paddingOf(context).top + 1.5.h,
        bottom: 2.6.h,
      ),
      decoration: BoxDecoration(
        color: Ax.hero,
        borderRadius: BorderRadiusDirectional.only(
          bottomStart: Radius.circular(7.w),
          bottomEnd: Radius.circular(7.w),
        ).resolve(Directionality.of(context)),
        boxShadow: Ax.heroShadow,
      ),
      child: _buildTopBar(context),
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
          padding: EdgeInsets.only(bottom: NxSpace.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Avatar and Info
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.8.w),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // No longer straddling the header: the header is pinned,
                    // and a straddling avatar would slide under it.
                    _avatarFrame(context, ref, user),
                    SizedBox(height: 1.6.h),
                    Transform.translate(
                      offset: Offset.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user['name'] as String,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Ax.display,
                          ),
                          SizedBox(height: NxSpace.xxs * 0.5),
                          Text(
                            // The handle is Latin inside an Arabic line. Left
                            // bare, the bidi algorithm moved its "@" to the
                            // wrong end ("name@ · gym"). The isolate marks
                            // (LRI … PDI) keep it one left-to-right unit.
                            '\u2066${user['handle']}\u2069 · ${user['gym']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Ax.caption,
                          ),
                          if ((user['bio'] as String).trim().isNotEmpty) ...[
                            SizedBox(height: NxSpace.xs),
                            Text(user['bio'] as String, style: Ax.body),
                          ],
                          SizedBox(height: NxSpace.sm),
                          Wrap(
                            spacing: 2.w,
                            runSpacing: 1.h,
                            children: (user['tags'] as List)
                                .cast<Map<String, Object>>()
                                .map<Widget>((tag) {
                                  // One chip style. Each tag used to carry
                                  // its own colour pair (amber, violet…) —
                                  // two tags, two palettes, no meaning.
                                  return Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: NxSpace.sm,
                                      vertical: NxSpace.xxs,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(color: Ax.line),
                                    ),
                                    child: Text(
                                      tag['name'] as String,
                                      style: NxType.caption.copyWith(
                                        fontWeight: NxType.emphasis,
                                        color: Ax.inkSoft,
                                      ),
                                    ),
                                  );
                                })
                                .toList(),
                          ),
                          SizedBox(height: NxSpace.md),
                          Row(
                            children: [
                              // Secondary, not a full orange slab. Editing a
                              // profile is something done once; a loud primary
                              // button made it the page's main event.
                              Expanded(
                                child: Pressable(
                                  onTap: () =>
                                      context.push('/profile_settings'),
                                  child: Container(
                                    height: 12.w,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(color: Ax.line),
                                      boxShadow: Ax.cardShadow,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.edit_outlined,
                                          size: NxIconSize.sm,
                                          color: Ax.ink,
                                        ),
                                        SizedBox(width: NxSpace.xs),
                                        Text(
                                          'edit_profile'.tr(context),
                                          style: Ax.heading,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (user['role'] == 'coach' ||
                                  user['role'] == 'admin' ||
                                  user['role'] == 'owner' ||
                                  user['role'] == 'gym_admin')
                                Padding(
                                  padding: EdgeInsetsDirectional.only(
                                    start: NxSpace.xs,
                                  ),
                                  child: Pressable(
                                    onTap: () =>
                                        context.push('/members_management'),
                                    child: _buildIconButton(
                                      Icons.people_alt_rounded,
                                    ),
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

              // Stats — a card, not a band ruled across the page. The band's
              // top and bottom rules were the only full-width lines on the
              // screen and cut the profile in two.
              Container(
                // Space above it: the edit button sat right on top of this
                // card with no gap between them.
                margin: EdgeInsets.fromLTRB(
                  NxSpace.gutter,
                  2.h,
                  NxSpace.gutter,
                  0,
                ),
                padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
                decoration: Ax.card,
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
                      valColor: Ax.goodText,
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
          // White frame with a navy-tinted shadow: it lifts the photo off
          // the header instead of outlining it in orange — orange is for
          // things you press.
          Container(
            width: frame,
            height: frame,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(frame * 0.34),
              boxShadow: Ax.heroShadow,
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
                  color: Ax.orange,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.photo_camera_rounded,
                  // Navy on orange (6:1); white was 2.8:1.
                  color: Ax.onOrange,
                  size: 12.sp,
                ),
              ),
            ),
          ),

          // (The green "online" dot is gone: on your OWN profile you are
          // always online, so it could only ever say one thing.)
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
      width: 12.w,
      height: 12.w,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Ax.line),
        boxShadow: Ax.cardShadow,
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: Ax.ink, size: NxIconSize.sm),
    );
  }

  Widget _buildStatItem(String val, String lbl, {Color? valColor}) {
    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: NxSpace.xs,
          horizontal: NxSpace.xxs,
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                val,
                textDirection: TextDirection.ltr,
                style: Ax.title.copyWith(color: valColor ?? Ax.ink),
              ),
            ),
            SizedBox(height: NxSpace.xxs * 0.5),
            FittedBox(
              fit: BoxFit.scaleDown,
              // Not upper-cased: Arabic has no case, and in English the
              // shouting made four labels louder than their numbers.
              child: Text(lbl, style: Ax.caption),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDivider() {
    return Container(width: 1, height: 8.w, color: Ax.line);
  }

  Widget _buildSegmentTabs(WidgetRef ref) {
    final currentTab = ref.watch(profileTabProvider);
    // The same segmented control the home screen's calories card uses: one
    // track, the chosen segment a white pill. The solid-orange pill with
    // white text read 2.8:1 and made a tab switch the loudest thing here.
    return Container(
      margin: EdgeInsets.symmetric(horizontal: NxSpace.gutter),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Ax.fill,
        borderRadius: NxRadius.mdAll,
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
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          ref.read(profileTabProvider.notifier).setTab(tab);
        },
        child: AnimatedContainer(
          duration: NxMotion.fast,
          padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
          decoration: BoxDecoration(
            color: isSelected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(NxRadius.md - 3),
            boxShadow: isSelected ? Ax.cardShadow : const [],
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NxType.body.copyWith(
              fontWeight: isSelected ? NxType.strong : NxType.emphasis,
              color: isSelected ? Ax.ink : Ax.muted,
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
        // «تجربة NEXUS»: the trial's end date and features (trial accounts
        // only — nothing for anyone else).
        TrialProfileCard(margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, NxSpace.md)),
        // «ملفي التدريبي» — always here: its state («بيانات الخطة ناقصة»
        // when something is missing), last update, and «تعديل البيانات».
        PlanQuestionnaireProfileSection(
          margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, NxSpace.md),
        ),
        // «رفيق الالتزام» and «إنجازاتي» (share cards).
        BuddyCard(margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, NxSpace.md)),
        AchievementsSection(
          margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, NxSpace.md),
        ),
        _buildProgressReportEntry(context),
        _buildMirrorEntry(context),
        // «مساندات موثّقة» — shows once the player has a completed help.
        if (FirebaseAuth.instance.currentUser != null)
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, NxSpace.md),
            child: SpotRecordCard(
              uid: FirebaseAuth.instance.currentUser!.uid,
              onTap: () => context.push('/spot_chats'),
            ),
          ),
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
                  final isRowEnd = (idx + 1) % 3 == 0;
                  final isLastRow = idx >= metrics.length - 3;
                  final trend = (m['trend'] as String).trim();
                  // "-" is the provider's placeholder for "no earlier
                  // reading". Printed under every figure it was six dashes of
                  // noise; the space is simply left empty now.
                  final hasTrend = trend.isNotEmpty && trend != '-';
                  return Container(
                    decoration: BoxDecoration(
                      // DIRECTIONAL. The old Border(right:) drew on the
                      // physical right, which in Arabic is the START of a
                      // row — so the first column carried a line on the
                      // screen's outer edge and the last had none.
                      border: BorderDirectional(
                        end: isRowEnd
                            ? BorderSide.none
                            : const BorderSide(color: Ax.line),
                        bottom: isLastRow
                            ? BorderSide.none
                            : const BorderSide(color: Ax.line),
                      ),
                    ),
                    padding: EdgeInsets.all(NxSpace.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(m['label'] as String, style: Ax.caption),
                        SizedBox(height: NxSpace.xxs * 0.5),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: m['val'] as String,
                                  style: Ax.title,
                                ),
                                TextSpan(
                                  text: ' ${m['unit']}',
                                  style: NxType.caption.copyWith(
                                    color: Ax.muted,
                                    fontWeight: NxType.emphasis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (hasTrend) ...[
                          SizedBox(height: NxSpace.xxs * 0.5),
                          Text(
                            trend,
                            style: NxType.caption.copyWith(
                              fontWeight: NxType.strong,
                              color: m['isNeutral'] as bool
                                  ? Ax.muted
                                  : (m['isUp'] as bool
                                        ? Ax.goodText
                                        : Ax.danger),
                            ),
                          ),
                        ],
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

  /// Entry to مرآة التقدّم — weekly photos next to the numbers.
  Widget _buildMirrorEntry(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, NxSpace.md),
      child: Pressable(
        onTap: () => context.push('/progress_mirror'),
        child: Container(
          padding: EdgeInsets.all(4.w),
          decoration: Ax.card,
          child: Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: const BoxDecoration(
                  color: Ax.orangeBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.photo_camera_front_rounded,
                    color: Ax.orangeText, size: 17.sp),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('Progress mirror', 'مرآة التقدّم'),
                      style: TextStyle(
                        color: Ax.ink,
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      L.t('A weekly photo next to your numbers',
                          'صورة بالأسبوع جنب أرقامك — وقارن التغيير'),
                      style: TextStyle(color: Ax.muted, fontSize: 13.sp),
                    ),
                  ],
                ),
              ),
              Icon(
                L.isAr
                    ? Icons.chevron_left_rounded
                    : Icons.chevron_right_rounded,
                color: Ax.faint,
                size: 20.sp,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Entry to the monthly Progress Report (Progress Passport).
  Widget _buildProgressReportEntry(BuildContext context) {
    return Padding(
      // Same side inset as the cards around it, so it doesn't touch the edges.
      padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, NxSpace.md),
      child: Pressable(
        onTap: () => context.push('/progress_report'),
        child: Container(
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Ax.hero,
            borderRadius: NxRadius.lgAll,
            boxShadow: Ax.heroShadow,
          ),
          child: Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: const BoxDecoration(
                  color: Ax.orange,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.insights_rounded,
                    color: Ax.onOrange, size: 17.sp),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('Monthly progress report', 'تقرير تقدّمك الشهري'),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      L.t('Training, body, lifts and your coach\'s note',
                          'التمرين، القياسات، الأوزان وملاحظة مدربك'),
                      style: TextStyle(
                        color: Ax.onHeroMuted,
                        fontSize: 12.sp,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                L.isAr
                    ? Icons.chevron_left_rounded
                    : Icons.chevron_right_rounded,
                color: Ax.onHeroMuted,
                size: 20.sp,
              ),
            ],
          ),
        ),
      ),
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
                      color: Ax.good,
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
        color: Ax.fill,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: Ax.line,
        ), // Dashboard dash pattern requires custom painter
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: EdgeInsets.all(1.5.w),
            decoration: BoxDecoration(
              color: Ax.line,
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: Icon(
              Icons.add_rounded,
              color: Ax.muted,
              size: 16.sp,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            'Add Photo',
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: Ax.muted,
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
                color: Ax.ink,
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
                  Ax.ink,
                  isToday: DateTime.now().weekday == 6,
                ),
                _buildActivityBar(
                  'S',
                  activity[6],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 7,
                ),
                _buildActivityBar(
                  'M',
                  activity[0],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 1,
                ),
                _buildActivityBar(
                  'T',
                  activity[1],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 2,
                ),
                _buildActivityBar(
                  'W',
                  activity[2],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 3,
                ),
                _buildActivityBar(
                  'T',
                  activity[3],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 4,
                ),
                _buildActivityBar(
                  'F',
                  activity[4],
                  Ax.ink,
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
                        style: const TextStyle(color: Ax.muted),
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
                                      color: Ax.ink,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    height: 0.8.h,
                                    decoration: BoxDecoration(
                                      color: Ax.fill,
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
                                      color: Ax.ink,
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
        border: BorderDirectional(
          end: BorderSide(color: Ax.line),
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
              color: Ax.ink,
            ),
          ),
          SizedBox(height: 0.3.h),
          Text(
            lbl,
            style: TextStyle(fontSize: 13.sp, color: Ax.muted),
          ),
          SizedBox(height: 0.5.h),
          Text(
            trend,
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w800,
              color: neutral
                  ? Ax.muted
                  : Ax.good,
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
                  ? Ax.ink
                  : Ax.faint,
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
                        color: Ax.line,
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
                      color: Ax.ink,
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
                                color: Ax.onOrange,
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.document_scanner_rounded,
                                  color: Ax.onOrange,
                                  size: 18.sp,
                                ),
                                SizedBox(width: 2.w),
                                Text(
                                  'scan_inbody_file_ai'.tr(context),
                                  style: TextStyle(
                                    fontSize: 15.sp,
                                    fontWeight: FontWeight.w800,
                                    color: Ax.onOrange,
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
                        color: Ax.muted,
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
                        backgroundColor: Ax.ink,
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
            color: Ax.muted,
          ),
        ),
        SizedBox(height: 0.8.h),
        TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: TextStyle(
            fontSize: 20.sp,
            fontWeight: FontWeight.w800,
            color: Ax.ink,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: Ax.fill,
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
            style: NxType.body.copyWith(
              fontWeight: NxType.emphasis,
              color: onActionTap == null ? Ax.muted : Ax.blueText,
            ),
          );

    return Container(
      margin: EdgeInsets.symmetric(
        horizontal: NxSpace.gutter,
        vertical: NxSpace.xs,
      ),
      decoration: Ax.card,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              NxSpace.md,
              NxSpace.md,
              NxSpace.md,
              NxSpace.xs,
            ),
            child: Row(
              children: [
                Expanded(child: Text(title, style: Ax.heading)),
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
                    style: const TextStyle(color: Ax.muted),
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
                          color: Ax.fill,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        child: Text(
                          L.isAr
                              ? 'عرض ${remaining < _pageSize ? remaining : _pageSize} أكثر · باقي $remaining'
                              : 'Show ${remaining < _pageSize ? remaining : _pageSize} more · $remaining left',
                          style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w700,
                            color: Ax.orangeText,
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
        color: Ax.fill,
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
                    color: Ax.ink,
                  ),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  r['date'] as String,
                  style: TextStyle(fontSize: 12.sp, color: Ax.muted),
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
                  color: Ax.ink,
                ),
              ),
              SizedBox(height: 0.3.h),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.3.h),
                decoration: BoxDecoration(
                  color: Ax.good.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(1.5.w),
                ),
                child: Text(
                  r['badge'] as String,
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.goodText,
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

/// Pins the navy header over the scrolling page: the header takes the height
/// it needs, the scroll area starts [overlap] above its bottom edge so content
/// passes under the rounded corners, and the header is painted last so its
/// shadow falls on the cards.
class _PinnedHeaderLayout extends MultiChildLayoutDelegate {
  _PinnedHeaderLayout({required this.overlap});

  static const header = 'header';
  static const body = 'body';

  final double overlap;

  @override
  void performLayout(Size size) {
    final headerHeight = layoutChild(
      header,
      // Unbounded height on purpose: a header whose Column is MainAxisSize.max
      // would otherwise stretch to the whole screen. Unbounded, it takes
      // exactly the height of what it holds.
      BoxConstraints(minWidth: size.width, maxWidth: size.width),
    ).height;
    final top = (headerHeight - overlap).clamp(0.0, size.height).toDouble();
    layoutChild(
      body,
      BoxConstraints.tight(Size(size.width, size.height - top)),
    );
    positionChild(body, Offset(0, top));
    positionChild(header, Offset.zero);
  }

  @override
  bool shouldRelayout(_PinnedHeaderLayout oldDelegate) =>
      oldDelegate.overlap != overlap;
}
