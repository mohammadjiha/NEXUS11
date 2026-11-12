part of '../coach_player_detail_screen.dart';

extension _CoachPlayerDetailScreenStateCurrentPlayer on _CoachPlayerDetailScreenState {
  UserModel? _currentPlayer() {
    // Always resolve against the LIVE members stream so subscription / payment
    // edits made from ANY role (coach, admin, super-admin) show immediately.
    // The snapshot passed in via widget.player is only a fallback used until
    // the stream loads — relying on it alone left this screen showing stale
    // subscription data after an edit elsewhere.
    final players =
        ref.watch(coachMembersProvider).asData?.value ?? const <UserModel>[];
    final snapshot = widget.player;
    if (snapshot != null) {
      for (final p in players) {
        if (p.uid == snapshot.uid) return p;
      }
      return snapshot;
    }
    try {
      return players.firstWhere(
        (p) => '${p.firstName} ${p.lastName}'.trim() == widget.playerName,
      );
    } catch (e) {
      return null;
    }
  }

  String _displayName(UserModel player) {
    return '${player.firstName ?? ''} ${player.lastName ?? ''}'.trim();
  }

  String _formatLastLogin(DateTime? date) {
    if (date == null) return 'never'.tr(context);
    return AppIntl.fullDateTime(context, date);
  }

  /// Who this is, and a tab bar you can see.
  ///
  /// The five sections used to be switched only by two of the quick-action
  /// tiles ("Training" → plan, "Payment" → finance). There was no way back
  /// to the overview except leaving the screen, and Body was unreachable.
  /// Now every section is a named tab, always on screen. (The history tab
  /// was an empty placeholder and is left out until it has something.)
  Widget _buildTopbar(UserModel player) {
    final status = player.isSubscriptionExpired
        ? ('expired_label'.tr(context), Hp.danger, Hp.dangerBg)
        : (player.isActive
            ? ('active_label'.tr(context), Hp.goodText, Hp.goodBg)
            : ('inactive_label'.tr(context), Hp.danger, Hp.dangerBg));
    final name = _displayName(player).isEmpty ? player.email : _displayName(player);
    final initials = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
          NxSpace.gutter,
          MediaQuery.paddingOf(context).top + NxSpace.xs,
          NxSpace.gutter,
          NxSpace.sm,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadiusDirectional.only(
            bottomStart: Radius.circular(NxRadius.sheet),
            bottomEnd: Radius.circular(NxRadius.sheet),
          ),
          boxShadow: Hp.cardShadow,
        ),
        child: Column(
          children: [
            Row(
              children: [
                _circleButton(PhosphorIconsDuotone.arrowLeft, () => context.pop()),
                SizedBox(width: NxSpace.sm),
                ClipOval(
                  child: SizedBox(
                    width: 12.w,
                    height: 12.w,
                    child: UserAvatar(
                      size: 12.w,
                      shape: BoxShape.rectangle,
                      photoUrl: player.photoUrl,
                      avatarId: player.avatarId,
                      initials: initials,
                    ),
                  ),
                ),
                SizedBox(width: NxSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NxType.title.copyWith(color: Hp.ink)),
                      SizedBox(height: NxSpace.xxs * 0.5),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs * 0.5),
                        decoration: BoxDecoration(color: status.$3, borderRadius: NxRadius.pillAll),
                        child: Text(status.$1,
                            style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: status.$2)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: NxSpace.sm),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final t in const [0, 1, 3, 2, 4]) _tabPill(t),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabPill(int tab) {
    final selected = _currentTab == tab;
    final icon = switch (tab) {
      1 => PhosphorIconsDuotone.barbell,
      2 => PhosphorIconsDuotone.heartbeat,
      3 => PhosphorIconsDuotone.clockCounterClockwise,
      4 => PhosphorIconsDuotone.money,
      _ => PhosphorIconsDuotone.user,
    };
    final label = switch (tab) {
      1 => L.t('Training', 'التمرين'),
      2 => L.t('Body', 'الجسم'),
      3 => L.t('Workout log', 'سجل التمارين'),
      4 => L.t('Money', 'المالية'),
      _ => L.t('Overview', 'نظرة عامة'),
    };
    return Padding(
      padding: EdgeInsetsDirectional.only(end: NxSpace.xs),
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          _rebuild(() => _currentTab = tab);
        },
        child: AnimatedContainer(
          duration: NxMotion.fast,
          padding: EdgeInsets.symmetric(horizontal: NxSpace.sm, vertical: NxSpace.xs),
          decoration: BoxDecoration(
            color: selected ? Hp.ink : Hp.fill,
            borderRadius: NxRadius.pillAll,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            AppGlyph(icon, size: NxIconSize.xs, color: selected ? Colors.white : Hp.inkSoft),
            SizedBox(width: NxSpace.xxs),
            Text(label,
                style: NxType.caption.copyWith(
                  fontWeight: NxType.emphasis,
                  color: selected ? Colors.white : Hp.inkSoft,
                )),
          ]),
        ),
      ),
    );
  }

  Widget _circleButton(DuoIcon icon, VoidCallback onTap) {
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: NxIconSize.md, color: Hp.ink),
      ),
    );
  }

  Widget _buildCurrentTab(UserModel player) {
    switch (_currentTab) {
      case 0:
        return _buildOverviewTab(player);
      case 1:
        return _buildTrainingTab(player, context);
      case 2:
        return _buildBodyTab(player, context);
      case 3:
        return _buildHistoryTab(player, context);
      case 4:
        return _buildFinanceTab(player, context);
      default:
        return const SizedBox();
    }
  }

  Widget _buildOverviewTab(UserModel player) {
    return Column(
      children: [
        _buildHeroSection(player),
        _buildQuickActions(player),
        CoachJourneyCard(player: player),
        _buildNutritionComplianceCard(player),
        _buildPersonalInfoCard(player, context),
        _buildAccountInfoCard(player, context),
        SizedBox(height: 4.h),
      ],
    );
  }

  Widget _buildNutritionComplianceCard(UserModel player) {
    final trackingAsync = ref.watch(last7DaysTrackingProvider(player.uid));

    return trackingAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (days) {
        // Only show if player has any tracking data
        final hasDays = days.any((d) => d.totalCount > 0);
        if (!hasDays) return const SizedBox.shrink();

        return Container(
          margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4.w),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AppGlyph.emoji('🍽️', size: 16.sp),
                  SizedBox(width: 2.w),
                  Text(
                    'nutrition_compliance_label'.tr(context),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'last_7_days_label'.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 2.h),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: days.reversed.map((d) {
                  final label = _shortDayLabel(d.date);
                  final rate = d.complianceRate;
                  final color = rate == 0
                      ? Hp.line
                      : rate < 0.5
                      ? Hp.orange
                      : Hp.good;

                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 0.5.w),
                      child: Column(
                        children: [
                          Container(
                            height: 7.h,
                            decoration: BoxDecoration(
                              color: Hp.fill,
                              borderRadius: BorderRadius.circular(2.w),
                            ),
                            alignment: Alignment.bottomCenter,
                            clipBehavior: Clip.hardEdge,
                            child: FractionallySizedBox(
                              heightFactor: d.totalCount == 0
                                  ? 0.05
                                  : rate.clamp(0.05, 1.0),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: color,
                                  borderRadius: BorderRadius.circular(2.w),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 0.5.h),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 11.sp,
                              color: Hp.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (d.totalCount > 0) ...[
                            Text(
                              '${d.completedCount}/${d.totalCount}',
                              style: TextStyle(
                                fontSize: 10.sp,
                                color: color,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }

  String _shortDayLabel(String dateStr) {
    try {
      final parts = dateStr.split('-');
      final d = DateTime(
        int.parse(parts[0]),
        int.parse(parts[1]),
        int.parse(parts[2]),
      );
      final now = DateTime.now();
      if (d.day == now.day && d.month == now.month) return 'today'.tr(context);
      return DateFormat('EEE').format(d); // Mon, Tue...
    } catch (caught) {
      logIgnoredError(caught, 'coach.current_player');
      return '';
    }
  }

  /// The navy hero: the four numbers a coach checks first. Same values as
  /// before; the made-up "Gamma membership plan" badge is gone (no such
  /// field exists — every player showed it).
  Widget _buildHeroSection(UserModel player) {
    final daysLeft = player.subscriptionEnd == null
        ? 0
        : max(0, player.subscriptionEnd!.difference(DateTime.now()).inDays);
    return Container(
      margin: EdgeInsets.fromLTRB(NxSpace.gutter, NxSpace.sm, NxSpace.gutter, NxSpace.lg),
      padding: EdgeInsets.all(NxSpace.lg),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: NxRadius.lgAll,
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'id_member_since'.trP(context, {
                    'id': (player.uid.length > 4 ? player.uid.substring(0, 4) : player.uid).toUpperCase(),
                    'date': DateFormat('d MMM yyyy').format(player.subscriptionStart ?? player.createdAt),
                  }),
                  style: NxType.caption.copyWith(color: Hp.onHeroMuted, fontWeight: NxType.emphasis),
                ),
              ),
              _buildHeroBadge('🔥 ${player.currentStreak} ${'streak_label'.tr(context)}', Hp.heroRaised, Colors.white),
            ],
          ),
          // Goal and level in the words the player sees, and when the
          // numbers were last confirmed.
          SizedBox(height: NxSpace.sm),
          BodyDataSummaryRow(player: player, onDark: true),
          SizedBox(height: NxSpace.lg),
          Row(
            children: [
              _buildHeroStat('${player.totalSessionsCompleted}', 'sessions_upper'.tr(context)),
              _buildHeroVerticalDivider(),
              _buildHeroStat('${player.adherenceScore.toInt()}%', 'adherence_upper'.tr(context)),
              _buildHeroVerticalDivider(),
              _buildHeroStat(
                '${player.weightProgress > 0 ? '+' : ''}${player.weightProgress} ${L.t('kg', 'كغ')}',
                'progress_upper'.tr(context),
              ),
              _buildHeroVerticalDivider(),
              _buildHeroStat(
                '$daysLeft',
                L.t('Days left', 'يوم باقي'),
                color: daysLeft <= 7 ? Hp.orange : Colors.white,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroBadge(String text, Color bgColor, Color textColor) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs * 0.6),
      decoration: BoxDecoration(color: bgColor, borderRadius: NxRadius.pillAll),
      child: EmojiLabel(text, color: textColor, style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: textColor)),
    );
  }

  Widget _buildHeroStat(String value, String label, {Color color = Colors.white}) {
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: NxType.heading.copyWith(color: color, fontWeight: FontWeight.w900)),
          ),
          SizedBox(height: NxSpace.xxs * 0.5),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: NxType.caption.copyWith(color: Hp.onHeroMuted)),
        ],
      ),
    );
  }

  Widget _buildHeroVerticalDivider() {
    return Container(height: 4.h, width: 1, color: Colors.white.withValues(alpha: 0.12));
  }

  /// «شو بدك تعمل مع هاللاعب؟» — every action, named and grouped.
  ///
  /// These were eleven emoji tiles in one sideways-scrolling strip: only the
  /// first four were on screen, the rest had to be discovered by swiping, and
  /// two of them («Monitor» and «Report») shared the same 📋. Now they are
  /// three labelled groups, all visible: talk to them, their training and
  /// food, their subscription. Same eleven actions, same destinations.
  Widget _buildQuickActions(UserModel player) {
    void openChat() {
      final coachUid = ref.read(currentUserModelProvider).value?.uid;
      if (coachUid != null && widget.player != null) {
        final name = [
          widget.player!.firstName,
          widget.player!.lastName,
        ].where((p) => p != null).join(' ');
        final displayName = name.trim().isEmpty ? widget.player!.email : name.trim();
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => HumanCoachChatScreen(
              chatId: '${widget.player!.uid.trim()}_${coachUid.trim()}',
              participantName: displayName,
              isCoachView: true,
            ),
          ),
        );
      }
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(L.t('What do you want to do?', 'شو بدك تعمل؟'), style: Hp.title),
          SizedBox(height: NxSpace.sm),
          _qaGroup(L.t('Talk to them', 'تواصل'), [
            _buildQaItem(PhosphorIconsDuotone.chatCircle, 'message_label'.tr(context), openChat,
                color: Hp.blueText, bg: Hp.blueBg),
            // Reaches a player who never installed NEXUS — prefilled with
            // what they owe.
            _buildQaItem(
              PhosphorIconsDuotone.deviceMobile,
              'whatsapp_label'.tr(context),
              () => openWhatsAppToPlayer(
                context,
                phone: player.phone,
                playerName: '${player.firstName ?? ''} ${player.lastName ?? ''}'.trim(),
                amountDue: player.amountRemaining,
              ),
              color: const Color(0xFF128C7E),
              bg: const Color(0xFFE3F5F1),
            ),
            _buildQaItem(PhosphorIconsDuotone.alarm, 'session_label'.tr(context), () => _scheduleSessionFlow(player),
                color: Hp.orangeText, bg: Hp.orangeBg),
          ]),
          SizedBox(height: NxSpace.sm),
          _qaGroup(L.t('Training & food', 'التمرين والأكل'), [
            _buildQaItem(PhosphorIconsDuotone.barbell, L.t('Workout plan', 'خطة التمرين'),
                () => _rebuild(() => _currentTab = 1)),
            _buildQaItem(PhosphorIconsDuotone.forkKnife, 'nutrition_label'.tr(context), () {
              if (widget.player != null) {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => CoachPlayerNutritionDetailScreen(player: widget.player!)),
                );
              }
            }),
            _buildQaItem(PhosphorIconsDuotone.chartLineUp, 'monitor_label'.tr(context),
                () => context.push('/coach_monitoring', extra: player)),
            _buildQaItem(PhosphorIconsDuotone.fileText, L.t('Report', 'التقرير'), () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => ProgressReportScreen(player: player)),
              );
            }),
            // Only what the player chose to share — the rules enforce it.
            _buildQaItem(PhosphorIconsDuotone.camera, L.t('Mirror', 'المرآة'), () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => MirrorHomeScreen(uid: player.uid, coachView: true, playerName: player.firstName),
                ),
              );
            }),
          ]),
          SizedBox(height: NxSpace.sm),
          _qaGroup(L.t('Subscription', 'الاشتراك'), [
            _buildQaItem(PhosphorIconsDuotone.money, 'payment_label'.tr(context),
                () => _rebuild(() => _currentTab = 4),
                color: Hp.goodText, bg: Hp.goodBg),
            _buildQaItem(PhosphorIconsDuotone.arrowsClockwise, 'renew_label'.tr(context), () => _showRenewSheet(player),
                color: Hp.goodText, bg: Hp.goodBg),
            _buildQaItem(PhosphorIconsDuotone.calendarPlus, 'edit_sub_label'.tr(context), () => _showEditSubSheet(player),
                color: Hp.goodText, bg: Hp.goodBg),
          ]),
          SizedBox(height: NxSpace.lg),
        ],
      ),
    );
  }

  /// One labelled card of actions, three to a row.
  Widget _qaGroup(String title, List<Widget> items) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(NxSpace.sm, NxSpace.sm, NxSpace.sm, NxSpace.xs),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.only(start: NxSpace.xxs, bottom: NxSpace.xs),
            child: Text(title, style: NxType.caption.copyWith(color: Hp.muted, fontWeight: NxType.emphasis)),
          ),
          LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth / 3;
              return Wrap(
                children: [for (final it in items) SizedBox(width: w, child: it)],
              );
            },
          ),
        ],
      ),
    );
  }
}
