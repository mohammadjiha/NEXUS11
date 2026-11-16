part of '../player_dashboard_screen.dart';

extension _PlayerDashboardScreenStateHomeScroll on _PlayerDashboardScreenState {
  void _onHomeScroll() => ref
      .read(_homeScrolledProvider.notifier)
      .setScrolled(_homeScroll.offset > 16.h);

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

  /// The home tab.
  ///
  /// Takes no data — each section below watches what it needs and nothing
  /// more, inside its own Consumer. `ref` is here only for the `ref.read`
  /// calls in the section headers, which register no dependency.
  Widget _buildDashboardView({
    required BuildContext context,
    required WidgetRef ref,
  }) {
    // No SafeArea here: the header runs behind the status bar and takes the
    // top inset itself. Everything below it is re-padded in the inner Column.
    //
    // ORDER — what a player opens the app to find out, top to bottom:
    //   who am I / what's new (header) → anything wrong with my account →
    //   today's rings → where am I on food and weight → what do I eat →
    //   my coaches → extras.
    // The today's-workout hero is gone from home: the rings card's workout
    // ring and the workout tab already carry it.
    //
    // The header is a pinned navy panel, like the other screens' headers;
    // only the page under it scrolls.
    return ColoredBox(
      color: _kGround,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
                // Name, initials and body metrics — the header's business
                // alone. Full width, on the same navy panel as the other
                // screens' headers, so it sits outside the page gutter.
                KeyedSubtree(
                  key: tourSectionKeys[TourPractice.homeHeader],
                  child: Consumer(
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
          Expanded(
            child: SingleChildScrollView(
              controller: _homeScroll,
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: NxSpace.gutter,
                  end: NxSpace.gutter,
                  top: NxSpace.md,
                  bottom: 13.3.h,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Bevel's status pills: what today is in the plan, and
                    // the last weighed-in figure.
                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homePills],
                      child: const _StatusPills(),
                    ),
                    SizedBox(height: NxSpace.sm),

                    // Notifications switched off on this phone: say so where
                    // the player will see it, with the button that fixes it.
                    // Nothing (zero height) when they are on.
                    const PushPermissionBanner(),
                    // «جولة سريعة بـ NEXUS» for players who joined before it.
                    const TourHomeCard(),
                    // Both notices read the user document, and only the user
                    // document. Wrapped together so one Firestore tick redraws
                    // these two boxes instead of the page.
                    Consumer(
                      builder: (context, ref, _) {
                        final userModel =
                            ref.watch(currentUserModelProvider).asData?.value;
                        final now = DateTime.now();
                        final subEnd = userModel?.subscriptionEnd;
                        final owes = userModel?.amountRemaining ?? 0.0;

                        int? daysLeft;
                        if (subEnd != null) {
                          // Same rule as the router and the security rules: a
                          // midnight end date runs to the end of that day, and
                          // anything past the end is over (BUG-5: a sub that
                          // ended hours ago used to read "0 days left"). Days
                          // are counted by calendar date, so an end five days
                          // from now says 5, not the 4 that difference().inDays
                          // truncated 4 d 23 h to.
                          if (isSubscriptionOver(subEnd, now)) {
                            daysLeft = -1;
                          } else {
                            final end = effectiveSubscriptionEnd(subEnd);
                            // Rounded hours, so a DST shift can't drop a day.
                            daysLeft = (DateTime(end.year, end.month, end.day)
                                        .difference(DateTime(
                                            now.year, now.month, now.day))
                                        .inHours /
                                    24)
                                .round();
                          }
                        }

                        // Slim notices, not banners. They used to be the first
                        // and loudest thing under the header — two full-width
                        // boxes with saturated borders — for news about the
                        // account, on the screen a player opens to train. Red
                        // is kept for the one case that is an actual problem:
                        // an expired subscription.
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (daysLeft != null && daysLeft <= 7)
                              _notice(
                                icon: daysLeft < 0
                                    ? PhosphorIconsDuotone.warningCircle
                                    : PhosphorIconsDuotone.clock,
                                // One sentence per case, with the Arabic
                                // count agreeing with its noun — «1 أيام» and
                                // «0 أيام» were what the splice produced.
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
                                // toStringAsFixed(2) — owes is a double built
                                // from subtraction/addition elsewhere, so
                                // interpolating it raw could show floating-point
                                // noise like "25.5000000001" instead of "25.50".
                                text: L.t(
                                  'You have ${owes.toStringAsFixed(2)} JOD outstanding — pay it at reception.',
                                  'عليك رصيد ${owes.toStringAsFixed(2)} دينار، ادفعه عند الاستقبال.',
                                ),
                                fg: _kWarn,
                                bg: _kWarnBg,
                              ),
                          ],
                        );
                      },
                    ),

                    // ── Today at a glance — Bevel's ring card ─────────────
                    // Calories, steps and today's workout as three rings,
                    // with one line under them. Reads the same providers as
                    // the cards further down; it only adds a summary.
                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homeRings],
                      child: const _TodayRingsCard(),
                    ),
                    SizedBox(height: NxSpace.md),

                    // One-time invitation to automatic attendance (location).
                    const AutoAttendanceCard(),

                    // One encouraging line for where the player is in their
                    // membership (member journey, computed nightly).
                    PlayerJourneyCard(
                      onStart: () =>
                          ref.read(bottomNavIndexProvider.notifier).setIndex(1),
                    ),

                    // «كمّل استبيانك التدريبي» / «راجع بيانات خطتك» — only
                    // while there is something to do.
                    const PlanQuestionnaireHomeCard(),

                    // ── Fitness metrics ───────────────────────────────────────
                    _buildSectionHeader(
                      title: L.t('Today', 'مؤشراتك'),
                      linkText: L.t('All metrics', 'كل المؤشرات'),
                      // Opens the six-axis radar, which is what it always meant.
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const FitnessScoreScreen(),
                        ),
                      ),
                    ),
                    SizedBox(height: NxSpace.sm),
                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homeMetrics],
                      child: Consumer(
                        builder: (context, ref, _) => _buildTodayStatsCard(
                          context,
                          ref,
                          ref.watch(bodyMetricsProvider).value ??
                              const BodyMetrics(),
                          ref.watch(nutritionTodayProvider),
                        ),
                      ),
                    ),
                    SizedBox(height: NxSpace.xl),

                    // ── Calories over time ────────────────────────────────────
                    // Directly under the metrics, so the calories card and its
                    // history read as one band — it sat four sections lower,
                    // after the meals and the coaches. The «week total» card
                    // that sat between them is gone: this chart's own total
                    // says the same thing for any range.
                    _buildSectionHeader(
                      title: L.t('Nutrition', 'التغذية'),
                      linkText: L.t('Nutrition', 'كل التغذية'),
                      onTap: () =>
                          ref.read(bottomNavIndexProvider.notifier).setIndex(3),
                    ),
                    SizedBox(height: NxSpace.sm),
                    // Today's food: Bevel's dial and macro grids. The
                    // calories history chart that sat under it said the same
                    // thing again; the full history lives in Nutrition.
                    const _TodayFoodsCard(),
                    SizedBox(height: NxSpace.xl),

                    // ── Diet & nutrition ──────────────────────────────────────
                    // Heading and strip appear together or not at all.
                    Consumer(
                      builder: (context, ref, _) {
                        final strip = _buildMealsStrip(context, ref);
                        if (strip == null) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildSectionHeader(
                              title: L.t("Today's meals", 'وجبات اليوم'),
                              linkText: L.t('Nutrition', 'كل التغذية'),
                              onTap: () => ref
                                  .read(bottomNavIndexProvider.notifier)
                                  .setIndex(3),
                            ),
                            SizedBox(height: NxSpace.sm),
                            strip,
                            SizedBox(height: NxSpace.xl),
                          ],
                        );
                      },
                    ),

                    // Directly under the meals, so it belongs to that band rather
                    // than floating as a promo. Vanishes on its own when no
                    // kitchen is open.
                    const MealMarketEntry(padding: EdgeInsets.zero),
                    SizedBox(height: NxSpace.xl),

                    // ── Coaches ───────────────────────────────────────────────
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        top: NxSpace.xs,
                        start: NxSpace.xxs,
                      ),
                      child: Text(
                        L.t('Your coaches', 'مدرّبينك'),
                        style: _title,
                      ),
                    ),
                    SizedBox(height: NxSpace.sm),
                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homeCoaches],
                      child: Consumer(
                      builder: (context, ref, _) {
                        final coach =
                            ref.watch(assignedCoachProvider).asData?.value;
                        final userModel =
                            ref.watch(currentUserModelProvider).asData?.value;

                        final liveName = _coachLiveName(coach, userModel);

                        // Online: the coach has the app open right now
                        // (see presence.dart) — not «signed in within the
                        // last two hours», which it used to be.
                        final isCoachOnline = coach != null &&
                            (ref
                                    .watch(userOnlineProvider(coach.uid))
                                    .asData
                                    ?.value ??
                                false);

                        return _buildCoachCard(
                          aiTitle: L.t('Smart Coach', 'المدرب الذكي'),
                          aiSubtitle: L.t(
                            'AI chat that knows your context',
                            'شات AI يعرف سياقك',
                          ),
                          onAiTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => const AiCoachChatScreen(),
                              ),
                            );
                          },
                          humanTitle:
                              liveName ?? 'dash_assigned_coach'.tr(context),
                          humanSubtitle: coach == null
                              ? 'dash_human_coach_preview'.tr(context)
                              : isCoachOnline
                              ? L.t('Online now', 'متصل الآن')
                              : L.t('Offline', 'غير متصل'),
                          isCoachOnline: isCoachOnline,
                          showPresence: coach != null,
                          coach: coach,
                          onHumanTap: () =>
                              _openCoachChat(context, userModel, liveName),
                        );
                      },
                    ),
                    ),
                    SizedBox(height: NxSpace.lg),
                    const Divider(height: 1, thickness: 1, color: _kLine),
                    SizedBox(height: NxSpace.lg),

                    // Bevel closes its home on two wide outline buttons. Ours
                    // lead to the two «see everything» places.
                    _footerButton(
                      L.t('All metrics', 'كل المؤشرات'),
                      () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const FitnessScoreScreen(),
                        ),
                      ),
                    ),
                    SizedBox(height: NxSpace.sm),
                    _footerButton(
                      L.t('Full plan', 'الخطة كاملة'),
                      () =>
                          ref.read(bottomNavIndexProvider.notifier).setIndex(1),
                    ),
                    SizedBox(height: NxSpace.xl),

                    // NEXUS Scan and the Form Checker used to close the page.
                    // Both already live where they are used — Scan in the
                    // workout tab, the Form Checker in «المركز» — so the home
                    // ends on the coaches instead of on two more promos.
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A wide outline pill, as Bevel's «Edit Home» / «View All Categories».
  Widget _footerButton(String label, VoidCallback onTap) => Pressable(
    scale: 0.98,
    onTap: onTap,
    child: Container(
      height: 13.w,
      width: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: _kLine),
      ),
      child: Text(
        label,
        style: NxType.body.copyWith(color: _kInk, fontWeight: NxType.emphasis),
      ),
    ),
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
