part of '../player_dashboard_screen.dart';

extension _PlayerDashboardScreenStateHomeScroll on _PlayerDashboardScreenState {
  void _attendanceSighting() {
    final me = ref.read(currentUserModelProvider).asData?.value;
    if (me == null) return;
    AutoAttendance.sighting(uid: me.uid, gymId: me.gymId, role: me.role);
  }

  /// Starts the background step counter (if the player has it on) and keeps
  /// its notification language in step with the app's. When it starts just
  /// now, the live steps figure switches over to it.
  Future<void> _bootSteps() async {
    try {
      await ref.read(stepConfigProvider.notifier).setLang(L.isAr ? 'ar' : 'en');
      final started = await StepTracker.instance.ensureBackground();
      if (started && mounted) ref.invalidate(stepsProvider);
    } catch (e, st) {
      reportSilentError(e, st, 'dashboard.startStepTracker');
    }
  }

  /// Watch data: push a fresh snapshot for the coach and re-read the numbers
  /// on screen. A no-op unless a watch is linked, and throttled inside
  /// syncIfDue, so resuming the app ten times a minute costs nothing.
  Future<void> _refreshWatch() async {
    final ran = await HealthSyncService.syncIfDue();
    if (ran && mounted) ref.refreshWearableReads();
  }

  /// Shows what a notification pointed at: its tab, and for a comment or a
  /// like, the post itself with its comments open.
  void _followLink() {
    final post = (widget.linkPost ?? '').trim();
    final tab = post.isNotEmpty
        ? kDashboardTabs['community']
        : kDashboardTabs[widget.linkTab ?? ''];
    if (tab == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(bottomNavIndexProvider.notifier).setIndex(tab);
      // Back to the plain URL, so the next notification for the same place
      // still changes something — the same query twice is no change at all.
      GoRouter.of(context).go('/dashboard');
      if (post.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) openPostComments(context, post);
        });
      }
    });
  }

  Widget _getTab(int index) {
    return switch (index) {
      // Nothing is watched here, and nothing is watched in the screen's root
      // build either. Every provider is watched inside the one section that
      // uses it (see _buildDashboardView), so the home tab is a tree of small
      // independent boxes rather than one block that redraws whole.
      //
      // Before: the seven providers were read at the root and handed down as
      // arguments. That made each of them a dependency of the entire screen —
      // one Firestore tick on the user document, or one nutrition write,
      // rebuilt the Scaffold, the Stack, the FadeIndexedStack, all five tab
      // slots and the bottom navigation bar, to redraw a number in one card.
      0 => _buildDashboardView(context: context, ref: ref),
      // A trial account sees only what its trial includes (TrialGate is a
      // pass-through for every other account).
      1 => const TrialGate(
          feature: TrialFeature.trainingPlan,
          child: AiCoachFlowCoordinator(),
        ),
      2 => const HubScreen(),
      3 => const TrialGate(
          feature: TrialFeature.nutrition,
          child: NutritionFlowCoordinator(),
        ),
      4 => const TrialGate(feature: null, child: CommunityScreen()),
      _ => Center(child: Text('tab_not_found'.tr(context))),
    };
  }

  /// The home tab, after the mockup: the dark hero (header and today's
  /// workout), then the week, today's three rings, the body, food, prepared
  /// meals and the coaches on a lavender sheet that overlaps the hero.
  ///
  /// Takes no data — each section watches what it needs and nothing more,
  /// inside its own Consumer, so one provider tick redraws one card.
  Widget _buildDashboardView({
    required BuildContext context,
    required WidgetRef ref,
  }) {
    return ColoredBox(
      color: _kLavender,
      child: SingleChildScrollView(
        controller: _homeScroll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _HomeHero(
              header: Consumer(
                builder: (context, ref, _) => _buildTopBar(
                  context: context,
                  ref: ref,
                  metrics:
                      ref.watch(bodyMetricsProvider).value ??
                      const BodyMetrics(),
                  firstName: ref.watch(currentUserFirstNameProvider),
                  initials: ref.watch(currentUserInitialsProvider),
                ),
              ),
            ),
            // The sheet rises over the bottom of the hero.
            Transform.translate(
              offset: Offset(0, -NxSpace.xl),
              child: Container(
                decoration: BoxDecoration(
                  color: _kLavender,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(7.w),
                  ),
                ),
                padding: EdgeInsetsDirectional.only(
                  start: NxSpace.gutter,
                  end: NxSpace.gutter,
                  top: NxSpace.lg,
                  // Clear of the floating bottom bar.
                  bottom: 15.h,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Notifications off, the tour invitation and the
                    // account notices: zero height when there is nothing
                    // to say.
                    const PushPermissionBanner(),
                    const TourHomeCard(),
                    _accountNotices(),

                    const _WeeklyProgressCard(),
                    SizedBox(height: NxSpace.xl),

                    const AutoAttendanceCard(),
                    PlayerJourneyCard(
                      onStart: () =>
                          ref.read(bottomNavIndexProvider.notifier).setIndex(1),
                    ),
                    const PlanQuestionnaireHomeCard(),

                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homeRings],
                      child: const _TodayMetricsRow(),
                    ),
                    SizedBox(height: NxSpace.xl),

                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homeMetrics],
                      child: const _IndicatorsCard(),
                    ),
                    SizedBox(height: NxSpace.xl),

                    const _NutritionMacrosCard(),
                    SizedBox(height: NxSpace.xl),

                    const _MealPromoBanner(),

                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homeCoaches],
                      child: _coachesSection(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Subscription ending and money owed: slim notices, red only for an
  /// expired subscription. Reads the user document alone.
  Widget _accountNotices() => Consumer(
    builder: (context, ref, _) {
      final userModel = ref.watch(currentUserModelProvider).asData?.value;
      final now = DateTime.now();
      final subEnd = userModel?.subscriptionEnd;
      final owes = userModel?.amountRemaining ?? 0.0;

      int? daysLeft;
      if (subEnd != null) {
        // Same rule as the router and the security rules: a midnight end
        // date runs to the end of that day, and anything past the end is
        // over. Days are counted by calendar date.
        if (isSubscriptionOver(subEnd, now)) {
          daysLeft = -1;
        } else {
          final end = effectiveSubscriptionEnd(subEnd);
          // Rounded hours, so a DST shift can't drop a day.
          daysLeft =
              (DateTime(end.year, end.month, end.day)
                          .difference(DateTime(now.year, now.month, now.day))
                          .inHours /
                      24)
                  .round();
        }
      }
      final show = (daysLeft != null && daysLeft <= 7) || owes > 0;
      if (!show) return const SizedBox.shrink();

      return Padding(
        padding: EdgeInsets.only(bottom: NxSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (daysLeft != null && daysLeft <= 7)
              _notice(
                icon: daysLeft < 0
                    ? PhosphorIconsDuotone.warningCircle
                    : PhosphorIconsDuotone.clock,
                text: daysLeft < 0
                    ? L.t(
                        'Your subscription has ended — renew it at reception.',
                        'اشتراكك خلص، جدّده عند الاستقبال.',
                      )
                    : _subExpiresText(daysLeft),
                fg: daysLeft < 0 ? _kDanger : _kWarn,
                bg: daysLeft < 0 ? _kDangerBg : _kWarnBg,
              ),
            if (owes > 0)
              _notice(
                icon: PhosphorIconsDuotone.money,
                // toStringAsFixed(2): owes is a double built from
                // arithmetic elsewhere and could print float noise.
                text: L.t(
                  'You have ${owes.toStringAsFixed(2)} JOD outstanding — pay it at reception.',
                  'عليك رصيد ${owes.toStringAsFixed(2)} دينار، ادفعه عند الاستقبال.',
                ),
                fg: _kWarn,
                bg: _kWarnBg,
              ),
          ],
        ),
      );
    },
  );

  /// «مدربينك»: the assigned coach and the smart coach, side by side.
  Widget _coachesSection() => Consumer(
    builder: (context, ref, _) {
      final coach = ref.watch(assignedCoachProvider).asData?.value;
      final userModel = ref.watch(currentUserModelProvider).asData?.value;
      final liveName = _coachLiveName(coach, userModel);
      // Online: the coach has the app open right now (see presence.dart).
      final isCoachOnline =
          coach != null &&
          (ref.watch(userOnlineProvider(coach.uid)).asData?.value ?? false);

      final coachPhoto = coach?.photoUrl?.trim() ?? '';
      final coachAvatar = coach?.avatarId?.trim() ?? '';
      final name = liveName ?? 'dash_assigned_coach'.tr(context);
      final initial = name.trim().isEmpty
          ? ''
          : name.trim().characters.first.toUpperCase();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _homeSectionTitle(
            icon: PhosphorIconsDuotone.usersThree,
            title: L.t('Your coaches', 'مدرّبينك'),
          ),
          Row(
            children: [
              Expanded(
                child: _CoachTile(
                  picture: coachPhoto.isNotEmpty || coachAvatar.isNotEmpty
                      ? UserAvatar(
                          size: 12.w,
                          photoUrl: coachPhoto.isEmpty ? null : coachPhoto,
                          avatarId: coachAvatar.isEmpty ? null : coachAvatar,
                          initials: initial,
                        )
                      : const ColoredBox(
                          color: _kFill,
                          child: AppIcon(AppIcons.humanCoach, tintable: false),
                        ),
                  title: name,
                  subtitle: coach == null
                      ? 'dash_human_coach_preview'.tr(context)
                      : L.t('Your personal coach', 'مدربك الشخصي'),
                  dot: coach == null
                      ? null
                      : isCoachOnline
                      ? _kOnline
                      : _kNavInactive,
                  onTap: () => _openCoachChat(context, userModel, liveName),
                ),
              ),
              SizedBox(width: NxSpace.sm),
              Expanded(
                child: _CoachTile(
                  picture: Image.asset(
                    'assets/images/nexus_logo_circle.png',
                    fit: BoxFit.contain,
                    cacheWidth: decodePx(context, 12.w),
                  ),
                  title: L.t('Smart Coach', 'المدرب الذكي'),
                  subtitle: L.t('A plan made for you', 'خطة مخصصة لك'),
                  // The AI never goes offline.
                  dot: _kOnline,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const AiCoachChatScreen(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );

  /// The coach's name as shown: the streaming coach doc first, then the
  /// name cached on the player's own document.
  String? _coachLiveName(UserModel? coach, UserModel? userModel) {
    final coachFirstName = coach?.firstName?.trim() ?? '';
    final coachLastName = coach?.lastName?.trim() ?? '';
    return (coachFirstName.isNotEmpty || coachLastName.isNotEmpty)
        ? '$coachFirstName $coachLastName'.trim()
        : (userModel?.assignedCoachName?.trim().isNotEmpty ?? false
              ? userModel!.assignedCoachName!
              : null);
  }

  /// Opens the chat with the assigned coach, or says there is none yet.
  /// Shared by the coach card and the «+» sheet.
  void _openCoachChat(
    BuildContext context,
    UserModel? userModel,
    String? liveName,
  ) {
    final coachUid = userModel?.assignedCoachUid?.trim();
    final playerUid = userModel?.uid.trim();
    if (coachUid != null &&
        playerUid != null &&
        coachUid.isNotEmpty &&
        playerUid.isNotEmpty) {
      final chatId = '${playerUid}_$coachUid';
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => HumanCoachChatScreen(
            chatId: chatId,
            participantName: liveName ?? 'coach_label'.tr(context),
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('no_coach_assigned_yet'.tr(context))),
      );
    }
  }

  /// One account notice: a tinted status pill, not a bordered banner.
  Widget _notice({
    required DuoIcon icon,
    required String text,
    required Color fg,
    required Color bg,
  }) => Container(
    width: double.infinity,
    margin: EdgeInsets.only(bottom: NxSpace.xs),
    // A status pill, as in the reference: the icon in a white disc at the
    // start, the sentence beside it.
    padding: EdgeInsetsDirectional.only(
      start: NxSpace.xxs * 1.5,
      end: NxSpace.md,
      top: NxSpace.xxs * 1.5,
      bottom: NxSpace.xxs * 1.5,
    ),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: fg.withValues(alpha: 0.12)),
    ),
    child: Row(
      children: [
        Container(
          width: 9.w,
          height: 9.w,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: AppGlyph(icon, size: NxIconSize.sm, color: fg),
        ),
        SizedBox(width: NxSpace.xs),
        Expanded(
          child: Text(
            text,
            style: NxType.caption.copyWith(
              fontWeight: NxType.emphasis,
              color: fg,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );
}
