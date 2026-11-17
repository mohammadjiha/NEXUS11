part of '../admin_overview_view.dart';

extension _AdminOverviewViewTopbar on AdminOverviewView {
  /// White header like the player's: date, the gym, who you are, and two
  /// labelled shortcuts (the old ones were bare icons, and the bell carried a
  /// red dot that was always on whether or not anything was new).
  Widget _buildTopbar(BuildContext context, WidgetRef ref, [String? gymName]) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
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
          MediaQuery.paddingOf(context).top + NxSpace.sm,
          NxSpace.gutter,
          NxSpace.lg,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadiusDirectional.only(
            bottomStart: Radius.circular(NxRadius.sheet),
            bottomEnd: Radius.circular(NxRadius.sheet),
          ),
          boxShadow: Hp.cardShadow,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dashboardDateLabel(DateTime.now(), isAr),
                    style: NxType.caption.copyWith(color: Hp.muted, fontWeight: NxType.emphasis),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      gymName ?? 'admin_command_center'.tr(context),
                      style: NxType.display.copyWith(color: Hp.ink),
                    ),
                  ),
                  SizedBox(height: NxSpace.xxs),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs * 0.6),
                    decoration: BoxDecoration(color: Hp.orangeBg, borderRadius: NxRadius.pillAll),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      AppGlyph(PhosphorIconsDuotone.shieldCheck, size: NxIconSize.xs, color: Hp.orangeText),
                      SizedBox(width: NxSpace.xxs),
                      Text('admin_panel'.tr(context),
                          style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: Hp.orangeText)),
                    ]),
                  ),
                ],
              ),
            ),
            _buildTopBtn(
              icon: PhosphorIconsDuotone.megaphone,
              label: L.t('Notify', 'إشعارات'),
              onTap: () => ref.read(adminBottomNavProvider.notifier).setIndex(3),
            ),
            SizedBox(width: NxSpace.xs),
            _buildTopBtn(
              icon: PhosphorIconsDuotone.gear,
              label: L.t('Settings', 'الإعدادات'),
              onTap: () => ref.read(adminBottomNavProvider.notifier).setIndex(4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBtn({
    required DuoIcon icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Pressable(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 11.5.w,
            height: 11.5.w,
            decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
            child: AppGlyph(icon, color: Hp.ink, size: NxIconSize.md),
          ),
          SizedBox(height: NxSpace.xxs * 0.5),
          Text(label, style: NxType.caption.copyWith(fontSize: 12.5.sp, color: Hp.muted, fontWeight: NxType.emphasis)),
        ],
      ),
    );
  }

  // ── Hero card ─────────────────────────────────────────────────────────────

  Widget _buildGymHero(
    BuildContext context,
    int numPlayers,
    int numCoaches,
    double revenue,
    int numLive,
    String gymName,
    String gymCity,
    double? avgAdherence,
  ) {
    return Container(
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'admin_gym_owner_dashboard'.tr(context),
                      style: NxType.caption.copyWith(color: Hp.onHeroMuted, fontWeight: NxType.emphasis),
                    ),
                    SizedBox(height: NxSpace.xxs),
                    Text(
                      gymCity.isNotEmpty ? '$gymName · $gymCity' : gymName,
                      style: NxType.title.copyWith(color: Colors.white),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              // Live badge — real count
              Container(
                padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs),
                decoration: BoxDecoration(color: Hp.heroRaised, borderRadius: NxRadius.pillAll),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 1.8.w,
                      height: 1.8.w,
                      decoration: BoxDecoration(
                        color: numLive > 0 ? Hp.goodOnHero : Hp.onHeroMuted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    SizedBox(width: NxSpace.xxs),
                    Text(
                      numLive > 0
                          ? '$numLive ${'admin_live_count'.tr(context)}'
                          : 'admin_offline'.tr(context),
                      style: NxType.caption.copyWith(fontWeight: NxType.strong, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: NxSpace.lg),
          Row(
            children: [
              _buildHeroStat(numPlayers.toString(), 'admin_stat_active'.tr(context)),
              _buildHeroStat(numCoaches.toString(), 'admin_stat_coaches'.tr(context)),
              _buildHeroStat('${revenue.toInt()} JD', 'admin_stat_this_month'.tr(context)),
              _buildHeroStat(
                avgAdherence != null ? '${avgAdherence.toInt()}%' : '—',
                'admin_stat_adherence'.tr(context),
                isLast: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroStat(String val, String lbl, {bool isLast = false}) {
    return Expanded(
      child: Container(
        decoration: isLast
            ? null
            : BoxDecoration(
                border: BorderDirectional(
                  end: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
                ),
              ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                val,
                maxLines: 1,
                style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w900, color: Colors.white, height: 1),
              ),
            ),
            SizedBox(height: NxSpace.xxs),
            Text(
              lbl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NxType.caption.copyWith(fontSize: 12.5.sp, color: Hp.onHeroMuted),
            ),
          ],
        ),
      ),
    );
  }

  // ── Stat grid ─────────────────────────────────────────────────────────────

  /// Six numbers, each a door — now each card says so with a chevron.
  /// Same counts, same destinations.
  Widget _buildStatGrid(
    BuildContext context,
    WidgetRef ref,
    List<UserModel> players,
    List<Map<String, dynamic>> checkins,
    int numCoaches,
    double revenue,
    int numLive,
    int expiringSoon,
    int suspended,
    int unassigned,
    double? avgAdherence,
    String revenueTrend,
    Color revenueTrendColor,
  ) {
    final cards = <Widget>[
      _buildStatCard(
        PhosphorIconsDuotone.money,
        revenueTrend,
        '${revenue.toInt()} JD',
        'admin_revenue_this_month'.tr(context),
        revenueTrendColor,
        null,
        () => ref.read(adminBottomNavProvider.notifier).setIndex(2),
      ),
      _buildStatCard(
        PhosphorIconsDuotone.lightning,
        numLive > 0 ? 'admin_live_chip'.tr(context) : 'admin_offline_chip'.tr(context),
        '$numLive',
        'admin_active_now'.tr(context),
        numLive > 0 ? Hp.goodText : Hp.muted,
        null,
        () => ref.read(adminBottomNavProvider.notifier).setIndex(1),
      ),
      _buildStatCard(
        PhosphorIconsDuotone.calendarX,
        expiringSoon > 0 ? 'admin_urgent_chip'.tr(context) : 'admin_clear_chip'.tr(context),
        '$expiringSoon',
        'admin_expiring_7d'.tr(context),
        expiringSoon > 0 ? Hp.danger : Hp.goodText,
        expiringSoon > 0 ? Hp.orangeText : null,
        // Opens the renewals board: who is about to lapse, who just did,
        // and a WhatsApp button beside each.
        () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const RenewalsBoardScreen()),
        ),
      ),
      _buildStatCard(
        PhosphorIconsDuotone.prohibit,
        suspended > 0 ? 'admin_review_chip'.tr(context) : 'admin_good_chip'.tr(context),
        '$suspended',
        'admin_suspended'.tr(context),
        suspended > 0 ? Hp.danger : Hp.goodText,
        null,
        () => ref.read(adminBottomNavProvider.notifier).setIndex(1),
      ),
      _buildStatCard(
        PhosphorIconsDuotone.userCheck,
        checkins.isNotEmpty ? 'admin_tap_details_chip'.tr(context) : 'admin_none_chip'.tr(context),
        '${checkins.length}',
        'admin_attendance_today'.tr(context),
        checkins.isNotEmpty ? Hp.goodText : Hp.muted,
        checkins.isNotEmpty ? Hp.goodText : null,
        () => _showTodayAttendanceSheet(context, checkins, players),
      ),
      _buildStatCard(
        PhosphorIconsDuotone.userMinus,
        unassigned > 0 ? 'admin_unassigned_chip'.tr(context) : 'admin_all_set_chip'.tr(context),
        '$unassigned',
        'admin_no_coach_yet'.tr(context),
        unassigned > 0 ? Hp.orangeText : Hp.goodText,
        null,
        () => ref.read(adminBottomNavProvider.notifier).setIndex(4),
      ),
    ];
    return Column(
      children: [
        for (var i = 0; i < cards.length; i += 2) ...[
          if (i > 0) SizedBox(height: NxSpace.sm),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[i]),
                SizedBox(width: NxSpace.sm),
                Expanded(child: cards[i + 1]),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildActualNetBanner({
    required BuildContext context,
    required List<UserModel> players,
    required double thisMonthRevenue,
  }) {
    final totalPending = players.fold(0.0, (s, p) => s + (p.amountRemaining ?? 0));
    final actualNet = thisMonthRevenue - totalPending;
    final isPositive = actualNet >= 0;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(NxSpace.md),
      decoration: Hp.card,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('admin_net_actual'.tr(context), style: Hp.heading),
                Text('admin_net_actual_sub'.tr(context), style: Hp.caption),
              ],
            ),
          ),
          SizedBox(width: NxSpace.sm),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                '${actualNet.toStringAsFixed(0)} JD',
                style: TextStyle(
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w900,
                  color: isPositive ? Hp.goodText : Hp.danger,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(
    DuoIcon icon,
    String trend,
    String val,
    String lbl,
    Color trendColor,
    Color? valColor,
    VoidCallback onTap,
  ) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(NxSpace.md),
        decoration: Hp.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 9.w,
                  height: 9.w,
                  decoration: BoxDecoration(color: Hp.fill, borderRadius: NxRadius.mdAll),
                  child: AppGlyph(icon, color: Hp.ink, size: NxIconSize.sm),
                ),
                const Spacer(),
                Flexible(
                  flex: 3,
                  child: Text(
                    trend,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.caption.copyWith(fontWeight: NxType.strong, color: trendColor),
                  ),
                ),
              ],
            ),
            SizedBox(height: NxSpace.sm),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                val,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 22.sp,
                  fontWeight: FontWeight.w900,
                  color: valColor ?? Hp.ink,
                  height: 1,
                ),
              ),
            ),
            SizedBox(height: NxSpace.xxs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    lbl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Hp.caption,
                  ),
                ),
                AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, size: NxIconSize.xs * 0.7, color: Hp.faint),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Today's attendance sheet ─────────────────────────────────────────────

  void _showTodayAttendanceSheet(
    BuildContext context,
    List<Map<String, dynamic>> checkins,
    List<UserModel> players,
  ) {
    final playerMap = {for (final p in players) p.uid: p};

    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        builder: (_, scrollCtrl) => Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(NxRadius.sheet)),
          ),
          child: Column(
            children: [
              Center(
                child: Container(
                  width: 12.w,
                  height: 4,
                  margin: EdgeInsets.only(top: 1.5.h, bottom: 1.h),
                  decoration: BoxDecoration(color: Hp.line, borderRadius: BorderRadius.circular(10)),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(NxSpace.gutter, 0, NxSpace.gutter, NxSpace.sm),
                child: Row(
                  children: [
                    Container(
                      width: 10.w,
                      height: 10.w,
                      decoration: BoxDecoration(color: Hp.goodBg, borderRadius: NxRadius.mdAll),
                      child: AppGlyph(PhosphorIconsDuotone.userCheck, color: Hp.goodText, size: NxIconSize.sm),
                    ),
                    SizedBox(width: NxSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('admin_attendance_today'.tr(context), style: Hp.title),
                          Text('admin_players_checked_in'.trP(context, {'count': checkins.length}),
                              style: Hp.caption),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(color: Hp.line, height: 1),
              Expanded(
                child: checkins.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppGlyph(PhosphorIconsDuotone.calendarCheck, color: Hp.muted, size: NxIconSize.lg),
                            SizedBox(height: 1.h),
                            Text('admin_no_attendance_today'.tr(context), style: Hp.caption),
                          ],
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        itemCount: checkins.length,
                        padding: EdgeInsets.symmetric(vertical: NxSpace.xs),
                        separatorBuilder: (_, _) => Divider(height: 1, color: Hp.line, indent: 17.w),
                        itemBuilder: (_, i) {
                          final c = checkins[i];
                          final uid = c['playerUid'] as String? ?? '';
                          final player = playerMap[uid];
                          final name = c['playerName'] as String? ??
                              '${player?.firstName ?? ''} ${player?.lastName ?? ''}'.trim();
                          final plan = player?.subscriptionPlan ?? '—';
                          final rawTime = c['checkedInAt'];
                          String timeStr = '—';
                          if (rawTime is String && rawTime.isNotEmpty) timeStr = rawTime;
                          final initials = name.isNotEmpty
                              ? name.trim().split(' ').take(2).map((w) => w.isNotEmpty ? w[0].toUpperCase() : '').join()
                              : '?';

                          return Padding(
                            padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter, vertical: NxSpace.sm),
                            child: Row(
                              children: [
                                Container(
                                  width: 10.w,
                                  height: 10.w,
                                  decoration: const BoxDecoration(color: Hp.goodBg, shape: BoxShape.circle),
                                  alignment: Alignment.center,
                                  child: Text(initials,
                                      style: NxType.caption.copyWith(color: Hp.goodText, fontWeight: NxType.strong)),
                                ),
                                SizedBox(width: NxSpace.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(name.isEmpty ? uid : name,
                                          maxLines: 1, overflow: TextOverflow.ellipsis, style: Hp.heading),
                                      Text(plan, maxLines: 1, overflow: TextOverflow.ellipsis, style: Hp.caption),
                                    ],
                                  ),
                                ),
                                Text(timeStr,
                                    style: NxType.caption.copyWith(color: Hp.goodText, fontWeight: NxType.emphasis)),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Revenue chart — real monthly data ────────────────────────────────────

  Widget _buildRevenueChartCard(
    BuildContext context,
    WidgetRef ref,
    List<_MonthStat> monthlyRevenue,
    DateTime now,
  ) {
    final maxAmount = monthlyRevenue.fold(0.0, (m, s) => s.amount > m ? s.amount : m);

    return Container(
      padding: EdgeInsets.all(NxSpace.md),
      decoration: Hp.card,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text('admin_revenue_6mo'.tr(context), style: Hp.heading)),
              Pressable(
                onTap: () => ref.read(adminBottomNavProvider.notifier).setIndex(2),
                child: Padding(
                  padding: EdgeInsets.all(NxSpace.xxs),
                  child: Text('admin_detail_link'.tr(context).replaceAll('←', '').replaceAll('→', '').trim(),
                      style: NxType.body.copyWith(fontWeight: NxType.emphasis, color: Hp.blueText)),
                ),
              ),
            ],
          ),
          SizedBox(height: NxSpace.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: monthlyRevenue.map((stat) {
              final isNow = stat.month.year == now.year && stat.month.month == now.month;
              final ratio = maxAmount == 0 ? 0.0 : (stat.amount / maxAmount).clamp(0.05, 1.0);
              return _buildChartBar(AdminOverviewView._monthLabel(stat.month), ratio, isNow: isNow);
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildChartBar(String label, double heightRatio, {bool isNow = false}) {
    return Column(
      children: [
        Container(
          width: 8.w,
          height: 10.h * heightRatio,
          decoration: BoxDecoration(
            color: isNow ? Hp.orange : Hp.fill,
            borderRadius: BorderRadius.vertical(top: Radius.circular(1.5.w)),
          ),
        ),
        SizedBox(height: 1.h),
        Text(
          label,
          style: NxType.caption.copyWith(
            fontSize: 12.5.sp,
            fontWeight: isNow ? NxType.strong : FontWeight.w600,
            color: isNow ? Hp.ink : Hp.muted,
          ),
        ),
      ],
    );
  }

  // ── Live activity card — real active players ──────────────────────────────
}
