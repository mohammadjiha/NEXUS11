part of '../profile_screen.dart';

extension _ProfileScreenTopBar on ProfileScreen {
  /// Back on one side, a settings icon on the other, over the arc. The
  /// icon opens the settings page in one tap. Staff reach member management
  /// from their own coach/admin screens.
  Widget _buildTopBar(BuildContext context, Map<String, dynamic>? user) {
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
              child: AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                  size: NxIconSize.md, color: Colors.white),
            ),
          ),
        ),
        const Spacer(),
        // One tap straight to settings — no menu in between.
        IconButton(
          tooltip: L.t('Settings', 'الإعدادات'),
          icon: AppGlyph(PhosphorIconsDuotone.gear,
              size: NxIconSize.md, color: Colors.white),
          onPressed: () => context.push('/profile_settings'),
        ),
      ],
    );
  }

  /// The top of the page, laid out after the reference the player picked:
  /// a pale arc with a large centred photo, the name, handle and badge, a
  /// line about them, three big numbers, and the achievements card.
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
                      // Navy, as the home header.
                      color: Hp.hero,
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
                    style: Hp.display.copyWith(fontSize: 21.sp),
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
                          style: Hp.body.copyWith(color: Hp.muted),
                        ),
                      ),
                      if (gym.isNotEmpty) ...[
                        SizedBox(width: NxSpace.xxs),
                        // The badge: a member of a gym on NEXUS.
                        AppGlyph(PhosphorIconsDuotone.sealCheck,
                            size: NxIconSize.sm, color: Hp.orange),
                      ],
                    ],
                  ),
                  if (bio.isNotEmpty) ...[
                    SizedBox(height: NxSpace.sm),
                    Text(
                      bio,
                      textAlign: TextAlign.center,
                      style: Hp.body,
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
                              style: Hp.caption.copyWith(color: Hp.inkSoft),
                            ),
                          if (gym.isNotEmpty && tags.isNotEmpty)
                            TextSpan(text: ' · ', style: Hp.caption),
                          if (tags.isNotEmpty)
                            TextSpan(text: tags.join(' · '), style: Hp.caption),
                        ],
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  SizedBox(height: NxSpace.lg),
                  _HeroStats(user: user),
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
          ],
        );
      },
    );
  }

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
                boxShadow: Hp.cardShadow,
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
                  color: Hp.orange,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
                alignment: Alignment.center,
                child: AppGlyph(
                  PhosphorIconsDuotone.camera,
                  // Navy on orange (6:1); white was 2.8:1.
                  color: Hp.onOrange,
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
        color: Hp.fill,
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
            boxShadow: isSelected ? Hp.cardShadow : const [],
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NxType.body.copyWith(
              fontWeight: isSelected ? NxType.strong : NxType.emphasis,
              color: isSelected ? Hp.ink : Hp.muted,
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
        if (ref.read(authRepositoryProvider).currentUser != null)
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, NxSpace.md),
            child: SpotRecordCard(
              uid: ref.read(authRepositoryProvider).currentUser!.uid,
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
                            : const BorderSide(color: Hp.line),
                        bottom: isLastRow
                            ? BorderSide.none
                            : const BorderSide(color: Hp.line),
                      ),
                    ),
                    padding: EdgeInsets.all(NxSpace.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(m['label'] as String, style: Hp.caption),
                        SizedBox(height: NxSpace.xxs * 0.5),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: m['val'] as String,
                                  style: Hp.title,
                                ),
                                TextSpan(
                                  text: ' ${m['unit']}',
                                  style: NxType.caption.copyWith(
                                    color: Hp.muted,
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
                                  ? Hp.muted
                                  : (m['isUp'] as bool
                                        ? Hp.goodText
                                        : Hp.danger),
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
      decoration: Hp.card,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _progressLinkRow(
            icon: PhosphorIconsDuotone.chartLineUp,
            title: L.t('Monthly progress report', 'تقرير تقدّمك الشهري'),
            subtitle: L.t('Training, body, lifts and your coach\'s note',
                'التمرين، القياسات، الأوزان وملاحظة مدربك'),
            onTap: () => context.push('/progress_report'),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: Hp.line,
            indent: NxSpace.md + 11.w + NxSpace.sm,
          ),
          _progressLinkRow(
            icon: PhosphorIconsDuotone.camera,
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
    required DuoIcon icon,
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
                color: Hp.orangeBg,
                shape: BoxShape.circle,
              ),
              child: AppGlyph(icon, color: Hp.orangeText, size: NxIconSize.sm),
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Hp.heading),
                  Text(subtitle, style: Hp.caption),
                ],
              ),
            ),
            AppGlyph(
              PhosphorIconsDuotone.caretRight,
              color: Hp.faint,
              size: NxIconSize.md,
            ),
          ],
        ),
      ),
    );
  }
}
