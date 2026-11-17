part of '../player_dashboard_screen.dart';

extension _PlayerDashboardScreenStateMealsStrip on _PlayerDashboardScreenState {
  /// Horizontal strip of today's meals (reference: "Diet & Nutrition").
  ///
  /// Fed by todaysMealsProvider, which prefers the coach's plan and falls back
  /// to the player's saved template. Returns null when there is neither, and
  /// the caller then drops the heading too — an empty "Diet & Nutrition" title
  /// over blank space looks like a bug, not like an invitation.
  Widget? _buildMealsStrip(BuildContext context, WidgetRef ref) {
    final meals = ref.watch(todaysMealsProvider);
    if (meals.isEmpty) return null;

    final kcalUnit = 'kcal_upper'.tr(context).toLowerCase();

    // Bevel's timeline: one soft card per meal — the meal's icon in a white
    // tile with its calories in a badge on the corner, the name, the time
    // and macros, and an arrow. Same meals, same tap (Nutrition).
    return Column(
      children: [
        for (final meal in meals)
          Padding(
            padding: EdgeInsets.only(bottom: NxSpace.sm),
            child: Pressable(
              scale: 0.98,
              onTap: () =>
                  ref.read(bottomNavIndexProvider.notifier).setIndex(3),
              child: Container(
                padding: EdgeInsets.all(NxSpace.sm),
                decoration: _softCard,
                child: Row(
                  children: [
                    SizedBox(
                      width: 15.w,
                      height: 15.w,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(child: _MealVisual(meal: meal)),
                          PositionedDirectional(
                            bottom: -NxSpace.xxs,
                            end: -NxSpace.xxs,
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: NxSpace.xxs,
                                vertical: 0.2.h,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: _kAccent),
                              ),
                              child: Text(
                                '${meal.kcal}',
                                style: NxType.caption.copyWith(
                                  color: _kAccentInk,
                                  fontWeight: NxType.strong,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: NxSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            meal.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NxType.heading.copyWith(color: _kInk),
                          ),
                          SizedBox(height: 0.3.h),
                          Text(
                            // The time is only ever present on coach-written
                            // plans; self-selected templates have none.
                            [
                              if (meal.time.isNotEmpty) meal.time,
                              '${meal.kcal} $kcalUnit',
                              '${L.t('Protein', 'بروتين')} ${meal.protein}${L.t('g', 'غ')}',
                            ].join('  ·  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _label,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: NxSpace.xs),
                    _cornerArrow(),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ── Coaches ────────────────────────────────────────────────────────────────

  Widget _buildCoachCard({
    required String aiTitle,
    required String aiSubtitle,
    required VoidCallback onAiTap,
    required String humanTitle,
    required String humanSubtitle,
    required bool isCoachOnline,
    // False when no coach is assigned: no dot, the preview line stays.
    bool showPresence = false,
    UserModel? coach,
    required VoidCallback onHumanTap,
  }) {
    // The coach's own picture (photo, else their chosen avatar); the generic
    // coach icon only when they have neither.
    final coachPhoto = coach?.photoUrl?.trim() ?? '';
    final coachAvatar = coach?.avatarId?.trim() ?? '';
    final hasCoachPicture = coachPhoto.isNotEmpty || coachAvatar.isNotEmpty;
    final coachInitial = humanTitle.trim().isEmpty
        ? ''
        : humanTitle.trim().characters.first.toUpperCase();

    // White now. It was the third near-black block on the page (with the
    // header and a metric card) — three dark masses competing, none of
    // them the thing to look at first.
    // Two timeline-style cards, as Bevel lists its entries, rather than two
    // rows in one box.
    return Column(
      children: [
        Container(
          decoration: _softCard,
          clipBehavior: Clip.antiAlias,
          child: _coachRow(
            // The AI is the app: its colour mark on its own, the same face
            // as in the AI coach chat.
            iconOverride: Image.asset(
              'assets/images/nexus_logo_circle.png',
              fit: BoxFit.contain,
              cacheWidth: decodePx(context, 12.w),
            ),
            iconBg: Colors.transparent,
            title: aiTitle,
            subtitle: aiSubtitle,
            subtitleColor: _kMuted,
            // The AI never goes offline: always the green dot.
            presenceDot: _kOnline,
            onTap: onAiTap,
          ),
        ),
        SizedBox(height: NxSpace.sm),
        Container(
          decoration: _softCard,
          clipBehavior: Clip.antiAlias,
          child: _coachRow(
            // The person, not the plan: this row opens a chat with the
            // assigned human coach.
            iconOverride: hasCoachPicture
                ? UserAvatar(
                    size: 12.w,
                    photoUrl: coachPhoto.isEmpty ? null : coachPhoto,
                    avatarId: coachAvatar.isEmpty ? null : coachAvatar,
                    initials: coachInitial,
                  )
                : const AppIcon(AppIcons.humanCoach, tintable: false),
            iconBg: _kFill,
            title: humanTitle,
            subtitle: humanSubtitle,
            subtitleColor: !showPresence
                ? _kMuted
                : isCoachOnline
                ? _kOnline
                : Hp.danger,
            // Green while the coach has the app open, red when not — the
            // same signal as the chat header (see presence.dart).
            presenceDot: !showPresence
                ? null
                : isCoachOnline
                ? _kOnline
                : Hp.danger,
            onTap: onHumanTap,
          ),
        ),
      ],
    );
  }

  Widget _coachRow({
    required Widget iconOverride,
    required Color iconBg,
    required String title,
    required String subtitle,
    required Color subtitleColor,
    Color? presenceDot,
    required VoidCallback onTap,
  }) {
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(NxSpace.md),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 12.w,
                  height: 12.w,
                  decoration: BoxDecoration(
                    color: iconBg,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: iconOverride,
                ),
                // Presence sits ON the avatar, where every messaging app
                // puts it.
                if (presenceDot != null)
                  PositionedDirectional(
                    bottom: 0,
                    end: 0,
                    child: Container(
                      width: 3.4.w,
                      height: 3.4.w,
                      decoration: BoxDecoration(
                        color: presenceDot,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.heading.copyWith(color: _kInk),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.caption.copyWith(
                      // Bold only for a status line (online / offline),
                      // not for the AI's plain description.
                      fontWeight: subtitleColor != _kMuted
                          ? NxType.emphasis
                          : FontWeight.normal,
                      color: subtitleColor,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: NxSpace.xs),
            Container(
              width: 10.w,
              height: 10.w,
              decoration: const BoxDecoration(
                color: _kFill,
                shape: BoxShape.circle,
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.chatCircle,
                size: NxIconSize.sm,
                color: _kInk,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNav(BuildContext context, WidgetRef ref) {
    final currentIndex = ref.watch(bottomNavIndexProvider);

    return PositionedDirectional(
      bottom: 0,
      start: 0,
      end: 0,
      // Its own Consumer, so the scroll flag redraws the bar alone.
      child: Consumer(
        builder: (context, ref, _) =>
            _buildNavBarContent(context, ref, currentIndex),
      ),
    );
  }

  Widget _buildNavBarContent(
    BuildContext context,
    WidgetRef ref,
    int currentIndex,
  ) {
    // Structure is untouched: still a blurred bar pinned to the bottom of the
    // Stack, still wired to the same indices — four tabs now, the Hub's tools
    // moved into the «+». What changed is
    // that it floats as a rounded pill instead of spanning edge to edge, with
    // a round «+» beside it for quick actions (Bevel).
    final tour = ref.watch(tourPracticeProvider);
    final touring = tour != TourPractice.off;
    // While the tour asks for a tap on a tab, the tabs stay: the collapsed
    // bar has none to tap.
    final compact = currentIndex == 0 &&
        ref.watch(_homeScrolledProvider) &&
        !tourStepIsTap(tour);
    return Padding(
      padding: EdgeInsets.only(
        left: 3.w,
        right: 3.w,
        // Use the FULL Android system-nav-bar inset (was * 0.5), so the nav
        // icons sit fully ABOVE the back/home/recents buttons instead of being
        // clipped behind them.
        bottom:
            1.4.h +
            (Theme.of(context).platform == TargetPlatform.android
                ? MediaQuery.of(context).padding.bottom * 0.7
                : 1.2.h),
      ),
      // The tab pill, and beside it the reference's round «+» for quick
      // actions. Scrolled down the home tab, the bar collapses as Bevel's
      // does: a home button, «ask the smart coach», and the «+».
      //
      // The «+» sits outside the switch, so it is one widget in both bars.
      child: Row(
        children: [
          Expanded(
            child: KeyedSubtree(
              // «جولة NEXUS» lights the collapsed bar (TourWorkoutCoach).
              key: compact && touring
                  ? tourSectionKeys[TourPractice.homeAsk]
                  : null,
              child: AnimatedSwitcher(
                duration: NxMotion.fast,
                child: compact
                    ? _buildCompactNav(context, ref)
                    : ClipRRect(
              key: const ValueKey('tabs'),
              borderRadius: BorderRadius.circular(99),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  // Icons only, no labels: the pill is as tall as the «+»
                  // disc beside it, and the icons sit centred in it.
                  height: 15.w,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: _kLine),
                    boxShadow: [
                      BoxShadow(
                        color: _kInk.withValues(alpha: 0.10),
                        blurRadius: 28,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildNavItem(
                        PhosphorIconsDuotone.house,
                        PhosphorIconsDuotone.house,
                        L.t('Home', 'الرئيسية'),
                        0,
                        currentIndex,
                        ref,
                        touring: touring,
                      ),
                      _buildNavItem(
                        PhosphorIconsDuotone.barbell,
                        PhosphorIconsDuotone.barbell,
                        L.t('Workout', 'التمرين'),
                        1,
                        currentIndex,
                        ref,
                        touring: touring,
                      ),
                      // No Hub tab: its tools live in the «+» sheet. Index 2
                      // still opens HubScreen for a notification link.
                      _buildNavItem(
                        PhosphorIconsDuotone.leaf,
                        PhosphorIconsDuotone.leaf,
                        L.t('Nutrition', 'التغذية'),
                        3,
                        currentIndex,
                        ref,
                        touring: touring,
                      ),
                      _buildNavItem(
                        PhosphorIconsDuotone.users,
                        PhosphorIconsDuotone.users,
                        L.t('Community', 'المجتمع'),
                        4,
                        currentIndex,
                        ref,
                        touring: touring,
                      ),
                    ],
                  ),
                ),
              ),
            ),
              ),
            ),
          ),
          SizedBox(width: NxSpace.xs),
          KeyedSubtree(
            key: tourSectionKeys[TourPractice.homePlus],
            child: _plusButton(context, ref),
          ),
        ],
      ),
    );
  }

  /// A round white floating button, as the reference draws its «+» and home.
  Widget _floatingDisc({
    required String label,
    required VoidCallback onTap,
    required Widget child,
  }) => Semantics(
    button: true,
    label: label,
    child: Pressable(
      onTap: onTap,
      child: Container(
        width: 15.w,
        height: 15.w,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: _kLine),
          boxShadow: [
            BoxShadow(
              color: _kInk.withValues(alpha: 0.10),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: child,
      ),
    ),
  );

  Widget _plusButton(BuildContext context, WidgetRef ref) => _floatingDisc(
    label: L.t('Quick actions', 'إجراءات سريعة'),
    onTap: () => _showQuickActions(context, ref),
    child: AppGlyph(PhosphorIconsDuotone.plus, size: 26.sp, color: _kInk),
  );

  /// The collapsed bar: home (back to the top) and «ask the smart coach» —
  /// the same chat the coach card opens. The «+» stays beside it.
  Widget _buildCompactNav(BuildContext context, WidgetRef ref) {
    return Row(
      key: const ValueKey('compact'),
      children: [
        _floatingDisc(
          label: L.t('Home', 'الرئيسية'),
          onTap: () => _homeScroll.animateTo(
            0,
            duration: NxMotion.slow,
            curve: Curves.easeOutCubic,
          ),
          child: AppGlyph(PhosphorIconsDuotone.house, size: 24.sp, color: _kInk),
        ),
        SizedBox(width: NxSpace.xs),
        Expanded(
          child: Pressable(
            scale: 0.98,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const AiCoachChatScreen()),
            ),
            child: Container(
              height: 15.w,
              padding: EdgeInsetsDirectional.only(
                start: NxSpace.xs,
                end: NxSpace.md,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: _kLine),
                boxShadow: [
                  BoxShadow(
                    color: _kInk.withValues(alpha: 0.10),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Row(
                children: [
                  // The app's own mark, no circle behind it: the AI coach is
                  // NEXUS itself.
                  Image.asset(
                    'assets/images/nexus_logo_circle.png',
                    width: 11.w,
                    height: 11.w,
                    fit: BoxFit.contain,
                    cacheWidth: decodePx(context, 11.w),
                  ),
                  SizedBox(width: NxSpace.sm),
                  Expanded(
                    child: Text(
                      L.t('Ask the smart coach', 'اسأل المدرب الذكي'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NxType.body.copyWith(
                        color: _kMuted,
                        fontWeight: NxType.emphasis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
