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
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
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
      // The top of the page is light now (a pale arc, not a navy panel), so
      // the status bar icons are dark.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Ax.ground,
        body: SingleChildScrollView(
          child: Column(
            children: [
              _buildHeroSection(context, ref),
              SizedBox(height: NxSpace.lg),
              _buildSegmentTabs(ref),
              SizedBox(height: NxSpace.md),
              _buildTabContent(context, ref),
              SizedBox(height: 12.h), // padding for bottom nav
            ],
          ),
        ),
      ),
    );
  }

  static bool _isStaff(Map<String, dynamic> user) =>
      user['role'] == 'coach' ||
      user['role'] == 'admin' ||
      user['role'] == 'owner' ||
      user['role'] == 'gym_admin';

  /// Back on one side, «⋯» on the other, over the arc.
  ///
  /// «⋯» holds settings (and member management for staff). The edit button
  /// below opens the same settings page; the menu is where the rest lives.
  Widget _buildTopBar(BuildContext context, Map<String, dynamic>? user) {
    final staff = user != null && _isStaff(user);
    return Row(
      children: [
        Semantics(
          button: true,
          label: L.t('Back', 'رجوع'),
          child: Pressable(
            onTap: () {
              if (Navigator.canPop(context)) Navigator.pop(context);
            },
            child: SizedBox(
              width: 11.w,
              height: 11.w,
              // Carries matchTextDirection and flips in Arabic.
              child: Icon(Icons.arrow_back_rounded,
                  size: NxIconSize.md, color: Ax.ink),
            ),
          ),
        ),
        const Spacer(),
        PopupMenuButton<String>(
          tooltip: L.t('More', 'المزيد'),
          icon: Icon(Icons.more_horiz_rounded,
              size: NxIconSize.md, color: Ax.ink),
          color: Ax.surface,
          shape: RoundedRectangleBorder(borderRadius: NxRadius.mdAll),
          onSelected: (v) => context.push(v),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: '/profile_settings',
              child: Text(L.t('Settings', 'الإعدادات'), style: Ax.body),
            ),
            if (staff)
              PopupMenuItem(
                value: '/members_management',
                child: Text(L.t('Members', 'إدارة الأعضاء'), style: Ax.body),
              ),
          ],
        ),
      ],
    );
  }

  /// The top of the page, laid out after the reference the player picked:
  /// a pale arc with a large centred photo, the name, handle and badge, a
  /// line about them, three big numbers, the two buttons, the achievements
  /// card, and the month's volume with the muscles worked most.
  Widget _buildHeroSection(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(profileUserProvider);
    final topInset = MediaQuery.paddingOf(context).top;
    final avatar = 28.w;
    // The top bar's height (its ⋯ button is a 48px IconButton), then the
    // arc runs down to 62% of the photo. Derived from the photo rather than
    // from screen height: a fixed 6.h left the spacer below negative on
    // ordinary phones, which throws.
    const barHeight = kMinInteractiveDimension;
    final arcHeight = topInset + NxSpace.xs + barHeight + avatar * 0.62;

    return userAsync.when(
      // This sits inside Column > SingleChildScrollView (build(), above), so
      // height here is unbounded. SkeletonListPage measures that itself and
      // shrink-wraps — see the note on its build(). It used to throw and take
      // the whole Scaffold's layout down with it.
      loading: () => Padding(
        padding: EdgeInsets.only(top: topInset),
        child: const SkeletonListPage(count: 5),
      ),
      error: (e, st) => Padding(
        padding: EdgeInsets.only(top: topInset + NxSpace.xl),
        child: Center(
          child: Text('${'error_loading_profile'.tr(context)}: $e'),
        ),
      ),
      data: (user) {
        final bio = (user['bio'] as String).trim();
        final tags = (user['tags'] as List)
            .cast<Map<String, Object>>()
            .map((t) => t['name'] as String)
            .toList();
        final gym = (user['gym'] as String?)?.trim() ?? '';
        return Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.topCenter,
              children: [
                // The arc: wider than the screen so only its lower curve
                // shows, the way the reference's header bows down.
                Positioned(
                  top: 0,
                  left: -15.w,
                  right: -15.w,
                  height: arcHeight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Ax.line,
                      borderRadius: BorderRadius.vertical(
                        bottom: Radius.elliptical(65.w, 9.h),
                      ),
                    ),
                  ),
                ),
                Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        NxSpace.xs,
                        topInset + NxSpace.xs,
                        NxSpace.xs,
                        0,
                      ),
                      child: SizedBox(
                        height: barHeight,
                        child: _buildTopBar(context, user),
                      ),
                    ),
                    _avatarFrame(context, ref, user, size: avatar),
                  ],
                ),
              ],
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter),
              child: Column(
                children: [
                  SizedBox(height: NxSpace.md),
                  Text(
                    user['name'] as String,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Ax.display.copyWith(fontSize: 21.sp),
                  ),
                  SizedBox(height: NxSpace.xxs),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          // Latin handle inside an Arabic line: the isolate
                          // marks (LRI … PDI) keep its "@" at the front.
                          '\u2066${user['handle']}\u2069',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Ax.body.copyWith(color: Ax.muted),
                        ),
                      ),
                      if (gym.isNotEmpty) ...[
                        SizedBox(width: NxSpace.xxs),
                        // The badge: a member of a gym on NEXUS.
                        Icon(Icons.verified_rounded,
                            size: NxIconSize.sm, color: Ax.orange),
                      ],
                    ],
                  ),
                  if (bio.isNotEmpty) ...[
                    SizedBox(height: NxSpace.sm),
                    Text(
                      bio,
                      textAlign: TextAlign.center,
                      style: Ax.body,
                    ),
                  ],
                  if (gym.isNotEmpty || tags.isNotEmpty) ...[
                    SizedBox(height: NxSpace.md),
                    Text.rich(
                      TextSpan(
                        children: [
                          if (gym.isNotEmpty)
                            TextSpan(
                              text: gym,
                              style: Ax.caption.copyWith(color: Ax.inkSoft),
                            ),
                          if (gym.isNotEmpty && tags.isNotEmpty)
                            TextSpan(text: ' · ', style: Ax.caption),
                          if (tags.isNotEmpty)
                            TextSpan(text: tags.join(' · '), style: Ax.caption),
                        ],
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  SizedBox(height: NxSpace.lg),
                  _HeroStats(user: user),
                  SizedBox(height: NxSpace.lg),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Pressable(
                        onTap: () => context.push('/profile_settings'),
                        child: Container(
                          height: 12.w,
                          padding: EdgeInsets.symmetric(horizontal: NxSpace.lg),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Ax.ink,
                            borderRadius: NxRadius.pillAll,
                          ),
                          child: Text(
                            'edit_profile'.tr(context),
                            style: Ax.heading.copyWith(color: Colors.white),
                          ),
                        ),
                      ),
                      SizedBox(width: NxSpace.sm),
                      // The outline button changes the photo — the one edit
                      // done from this page rather than from settings.
                      Semantics(
                        button: true,
                        label: L.t('Change photo', 'غيّر الصورة'),
                        child: Pressable(
                          onTap: () => _openAvatarPicker(context, ref, user),
                          child: Container(
                            height: 12.w,
                            padding:
                                EdgeInsets.symmetric(horizontal: NxSpace.md),
                            decoration: BoxDecoration(
                              borderRadius: NxRadius.pillAll,
                              border: Border.all(color: Ax.ink, width: 1.5),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.photo_camera_outlined,
                                    size: NxIconSize.sm, color: Ax.ink),
                                SizedBox(width: NxSpace.xs),
                                Icon(Icons.keyboard_arrow_down_rounded,
                                    size: NxIconSize.sm, color: Ax.ink),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            AchievementsSummaryCard(
              margin: EdgeInsets.fromLTRB(
                NxSpace.gutter,
                NxSpace.xl,
                NxSpace.gutter,
                0,
              ),
            ),
            _buildVolumeSummary(context, ref),
          ],
        );
      },
    );
  }

  /// «212 جولة آخر 30 يوم», then the muscles worked most this week as chips.
  Widget _buildVolumeSummary(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(monthlyVolumeProvider);
    final freq = [...ref.watch(muscleFreqProvider)]
      ..sort((a, b) => (b['sets'] as int).compareTo(a['sets'] as int));
    final sets = volume['totalSets'] as String;
    return Padding(
      padding: EdgeInsets.only(top: NxSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.isAr ? '$sets جولة آخر 30 يوم' : '$sets sets in 30 days',
                  style: Ax.title,
                ),
                SizedBox(height: NxSpace.xxs * 0.5),
                Text(
                  L.isAr
                      ? '${volume['sessions']} جلسة · ${volume['gymTime']} بالنادي'
                      : '${volume['sessions']} sessions · ${volume['gymTime']} in the gym',
                  style: Ax.caption,
                ),
              ],
            ),
          ),
          if (freq.isNotEmpty) ...[
            SizedBox(height: NxSpace.sm),
            SizedBox(
              height: 11.w,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter),
                itemCount: freq.length,
                separatorBuilder: (_, _) => SizedBox(width: NxSpace.xs),
                itemBuilder: (_, i) {
                  final m = freq[i];
                  return Container(
                    padding: EdgeInsetsDirectional.only(
                      start: NxSpace.sm,
                      end: NxSpace.xxs * 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: Ax.fill,
                      borderRadius: NxRadius.pillAll,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_muscleLabel(m['name'] as String),
                            style: Ax.body),
                        SizedBox(width: NxSpace.xs),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: NxSpace.xs,
                            vertical: NxSpace.xxs * 0.5,
                          ),
                          decoration: BoxDecoration(
                            color: Ax.surface,
                            borderRadius: NxRadius.pillAll,
                          ),
                          child: Text(
                            '${m['sets']}',
                            style: Ax.caption.copyWith(
                              color: Ax.ink,
                              fontWeight: NxType.emphasis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _muscleLabel(String cat) => switch (cat) {
        'Chest' => L.t('Chest', 'صدر'),
        'Back' => L.t('Back', 'ظهر'),
        'Legs' => L.t('Legs', 'أرجل'),
        'Shoulders' => L.t('Shoulders', 'أكتاف'),
        'Arms' => L.t('Arms', 'ذراعين'),
        'Core' => L.t('Core', 'بطن'),
        _ => cat,
      };

  /// The photo: a large circle with a white ring, centred on the arc's
  /// lower edge, with the camera badge on its bottom-start side. Tapping it
  /// opens the avatar picker.
  Widget _avatarFrame(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> user, {
    required double size,
  }) {
    final ring = 1.2.w;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openAvatarPicker(context, ref, user),
            child: Container(
              width: size,
              height: size,
              padding: EdgeInsets.all(ring),
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: Ax.cardShadow,
              ),
              child: UserAvatar(
                size: size - ring * 2,
                photoUrl: user['photoUrl'] as String?,
                avatarId: user['avatarId'] as String?,
                initials: user['initials'] as String,
              ),
            ),
          ),
          // IgnorePointer: the badge sits inside the tap target, so a tap on
          // it would otherwise miss the GestureDetector behind it.
          PositionedDirectional(
            bottom: 0,
            start: 0,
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
                  size: 12.5.sp,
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
        _buildProgressLinks(context),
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

  /// The monthly report and the progress mirror, as two rows of one card.
  ///
  /// They were two cards in two styles: the report a navy slab that competed
  /// with the header above it, the mirror a white card with its own font
  /// sizes. Both are "look at your progress" — one card, one style.
  Widget _buildProgressLinks(BuildContext context) {
    return Container(
      margin: EdgeInsets.fromLTRB(NxSpace.gutter, 0, NxSpace.gutter, NxSpace.md),
      decoration: Ax.card,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _progressLinkRow(
            icon: Icons.insights_rounded,
            title: L.t('Monthly progress report', 'تقرير تقدّمك الشهري'),
            subtitle: L.t('Training, body, lifts and your coach\'s note',
                'التمرين، القياسات، الأوزان وملاحظة مدربك'),
            onTap: () => context.push('/progress_report'),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: Ax.line,
            indent: NxSpace.md + 11.w + NxSpace.sm,
          ),
          _progressLinkRow(
            icon: Icons.photo_camera_front_rounded,
            title: L.t('Progress mirror', 'مرآة التقدّم'),
            subtitle: L.t('A weekly photo next to your numbers',
                'صورة بالأسبوع جنب أرقامك — وقارن التغيير'),
            onTap: () => context.push('/progress_mirror'),
          ),
        ],
      ),
    );
  }

  Widget _progressLinkRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Pressable(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(NxSpace.md),
        child: Row(
          children: [
            Container(
              width: 11.w,
              height: 11.w,
              decoration: const BoxDecoration(
                color: Ax.orangeBg,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: Ax.orangeText, size: NxIconSize.sm),
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Ax.heading),
                  Text(subtitle, style: Ax.caption),
                ],
              ),
            ),
            Icon(
              L.isAr
                  ? Icons.chevron_left_rounded
                  : Icons.chevron_right_rounded,
              color: Ax.faint,
              size: NxIconSize.md,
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
                  L.t('S', 'سبت'),
                  activity[5],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 6,
                ),
                _buildActivityBar(
                  L.t('S', 'أحد'),
                  activity[6],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 7,
                ),
                _buildActivityBar(
                  L.t('M', 'إثنين'),
                  activity[0],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 1,
                ),
                _buildActivityBar(
                  L.t('T', 'ثلاثاء'),
                  activity[1],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 2,
                ),
                _buildActivityBar(
                  L.t('W', 'أربعاء'),
                  activity[2],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 3,
                ),
                _buildActivityBar(
                  L.t('T', 'خميس'),
                  activity[3],
                  Ax.ink,
                  isToday: DateTime.now().weekday == 4,
                ),
                _buildActivityBar(
                  L.t('F', 'جمعة'),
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
                isLast: true,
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
                                      fontSize: 12.5.sp,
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
                                      fontSize: 12.5.sp,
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
    bool isLast = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        border: BorderDirectional(
          end: isLast ? BorderSide.none : const BorderSide(color: Ax.line),
        ),
      ),
      padding: EdgeInsets.all(NxSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            val,
            style: valSize == null
                ? Ax.title
                : Ax.title.copyWith(fontSize: valSize),
          ),
          SizedBox(height: NxSpace.xxs * 0.5),
          Text(lbl, style: Ax.caption),
          // Only when there is one: every caller passes '', and the empty
          // line still took its height under each figure.
          if (trend.isNotEmpty) ...[
            SizedBox(height: NxSpace.xxs),
            Text(
              trend,
              style: NxType.caption.copyWith(
                fontWeight: NxType.strong,
                color: neutral ? Ax.muted : Ax.goodText,
              ),
            ),
          ],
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
                      ? Ax.orange
                      : color.withValues(alpha: val == 0 ? 0.2 : 1.0),
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(1.w),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 1.h),
          // Arabic day names, scaled down to fit a seventh of the card.
          // They were "S M T W" in both languages, in a grey (faint) that
          // barely read on white.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              day,
              maxLines: 1,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: isToday ? FontWeight.w800 : FontWeight.w700,
                color: isToday ? Ax.ink : Ax.muted,
              ),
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
                      fontSize: 19.sp,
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
                        color: Ax.orange,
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
                                    fontSize: 14.sp,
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
                        fontSize: 14.sp,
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
                        fontSize: 12.5.sp,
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
            fontSize: 19.sp,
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
      margin: EdgeInsets.fromLTRB(
        NxSpace.gutter,
        0,
        NxSpace.gutter,
        NxSpace.md,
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
                            fontSize: 12.5.sp,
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
                fontSize: 12.5.sp,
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
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.ink,
                  ),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  r['date'] as String,
                  style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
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
                  fontSize: 16.sp,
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
                    fontSize: 12.5.sp,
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

/// Three big numbers, like the reference: workouts, streak, this week. The
/// arrows slide the window by one to reach the fourth (weight progress).
class _HeroStats extends StatefulWidget {
  const _HeroStats({required this.user});

  final Map<String, dynamic> user;

  @override
  State<_HeroStats> createState() => _HeroStatsState();
}

class _HeroStatsState extends State<_HeroStats> {
  int _offset = 0;

  // The provider decorates two of these with an emoji; here the flame goes
  // in front of the streak, as in the reference, and the trophy is dropped.
  static String _bare(Object? v) =>
      (v as String? ?? '').replaceAll('🔥', '').replaceAll('🏆', '').trim();

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final progress = _bare(u['progress']);
    final stats = <(String, String, bool, Color?)>[
      (_bare(u['workouts']), L.t('Workouts', 'تمرين'), false, null),
      (_bare(u['streak']), L.t('Streak', 'تتابع'), true, null),
      (_bare(u['thisWeek']), L.t('This week', 'هذا الأسبوع'), false, null),
      (
        progress,
        L.t('Progress', 'تقدّم'),
        false,
        progress.startsWith('-') ? Ax.goodText : null,
      ),
    ];
    final shown = stats.skip(_offset).take(3).toList();

    Widget arrow(IconData icon, bool enabled, int delta) => Semantics(
          button: true,
          enabled: enabled,
          child: Pressable(
            onTap: enabled ? () => setState(() => _offset += delta) : () {},
            child: SizedBox(
              width: 8.w,
              height: 12.w,
              child: Icon(
                icon,
                size: NxIconSize.md,
                color: enabled ? Ax.muted : Ax.line,
              ),
            ),
          ),
        );

    return Row(
      children: [
        // chevron_left/right do not flip, so pick by direction.
        arrow(
          L.isAr ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
          _offset > 0,
          -1,
        ),
        for (final (i, s) in shown.indexed) ...[
          if (i > 0) Container(width: 1, height: 9.w, color: Ax.line),
          Expanded(
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (s.$3)
                        Text('🔥', style: TextStyle(fontSize: 24.sp)),
                      Text(
                        s.$1,
                        textDirection: TextDirection.ltr,
                        style: Ax.numeral.copyWith(color: s.$4 ?? Ax.ink),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: NxSpace.xxs),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(s.$2, style: Ax.body.copyWith(color: Ax.muted)),
                ),
              ],
            ),
          ),
        ],
        arrow(
          L.isAr ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
          _offset + 3 < stats.length,
          1,
        ),
      ],
    );
  }
}
