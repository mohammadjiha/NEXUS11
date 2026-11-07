part of '../admin_overview_view.dart';

extension _AdminOverviewViewLiveActivityCard on AdminOverviewView {
  Widget _buildLiveActivityCard(
    BuildContext context,
    WidgetRef ref,
    List<UserModel> livePlayers,
    List<UserModel> allPlayers,
  ) {
    // Prefer real live; fall back to recently active (today) if none are "live"
    List<UserModel> shown = livePlayers;
    if (shown.isEmpty) {
      final today = DateTime.now();
      shown = allPlayers
          .where((p) =>
              p.isActive &&
              p.lastLogin != null &&
              p.lastLogin!.year == today.year &&
              p.lastLogin!.month == today.month &&
              p.lastLogin!.day == today.day)
          .take(5)
          .toList();
    }
    final displayList = shown.take(5).toList();
    final isLive = livePlayers.isNotEmpty;

    return Container(
      decoration: Hp.card,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(NxSpace.md, NxSpace.md, NxSpace.md, NxSpace.xs),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isLive
                        ? '${'admin_live_now'.tr(context)} (${livePlayers.length})'
                        : '${'admin_active_today'.tr(context)} (${displayList.length})',
                    style: Hp.heading,
                  ),
                ),
                Pressable(
                  onTap: () => ref.read(adminBottomNavProvider.notifier).setIndex(1),
                  child: Padding(
                    padding: EdgeInsets.all(NxSpace.xxs),
                    child: Text('admin_all_link'.tr(context).replaceAll('←', '').replaceAll('→', '').trim(),
                        style: NxType.body.copyWith(fontWeight: NxType.emphasis, color: Hp.blueText)),
                  ),
                ),
              ],
            ),
          ),
          if (displayList.isEmpty)
            Padding(
              padding: EdgeInsets.all(NxSpace.md),
              child: Text('admin_no_active_players'.tr(context), style: Hp.caption),
            ),
          for (var p in displayList)
            _buildLiveRow(
              '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim().isEmpty
                  ? p.email
                  : '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim(),
              p.lastLogin != null ? AdminOverviewView._timeAgo(context, p.lastLogin!) : 'admin_active_member'.tr(context),
              p.subscriptionPlan ?? 'admin_member_fallback'.tr(context),
              isLive && livePlayers.contains(p) ? Hp.goodText : Hp.blueText,
            ),
        ],
      ),
    );
  }

  Widget _buildLiveRow(String name, String meta, String badge, Color badgeColor) {
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Hp.line))),
      padding: EdgeInsets.symmetric(horizontal: NxSpace.md, vertical: NxSpace.sm),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 10.w,
                height: 10.w,
                decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Text(initial, style: Hp.heading.copyWith(color: Hp.inkSoft)),
              ),
              PositionedDirectional(
                bottom: 0,
                end: 0,
                child: Container(
                  width: 2.8.w,
                  height: 2.8.w,
                  decoration: BoxDecoration(
                    color: badgeColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(width: NxSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, overflow: TextOverflow.ellipsis, style: Hp.heading),
                Text(meta, style: Hp.caption),
              ],
            ),
          ),
          Flexible(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs * 0.6),
              decoration: BoxDecoration(color: badgeColor.withValues(alpha: 0.1), borderRadius: NxRadius.pillAll),
              child: Text(
                badge,
                overflow: TextOverflow.ellipsis,
                style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: badgeColor),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Tools — one card, three named rows ────────────────────────────────────

  /// Club 360, renewals and the member journey were three separate dark
  /// banners scattered between the chart and the alerts. They are the
  /// owner's deeper tools, so they sit together, each a row with what it
  /// shows. Same three screens.
  Widget _buildTools(BuildContext context, int expiringSoon) {
    Widget row(DuoIcon icon, Color fg, Color bg, String title, String sub, Widget screen) {
      return InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
        child: Padding(
          padding: EdgeInsets.all(NxSpace.md),
          child: Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(color: bg, borderRadius: NxRadius.mdAll),
                child: AppGlyph(icon, color: fg, size: NxIconSize.md),
              ),
              SizedBox(width: NxSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Hp.heading),
                    Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: Hp.caption),
                  ],
                ),
              ),
              AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, size: NxIconSize.xs * 0.8, color: Hp.faint),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: Hp.card,
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            row(
              PhosphorIconsDuotone.arrowsClockwise,
              Hp.goodText,
              Hp.goodBg,
              L.t('Renewals', 'متابعة التجديد'),
              expiringSoon > 0
                  ? L.t('$expiringSoon ending this week · renewal rate',
                      '$expiringSoon بينتهوا هالأسبوع · نسبة التجديد')
                  : L.t('Renewal rate and who to contact', 'نسبة التجديد ومين لازم تتواصل معه'),
              const RenewalsBoardScreen(),
            ),
            Divider(height: 1, color: Hp.line, indent: 18.w),
            row(
              PhosphorIconsDuotone.chartLineUp,
              Hp.orangeText,
              Hp.orangeBg,
              'Club 360',
              L.t('Money, members, renewals, plans, coaches and sales — vs last period',
                  'الفلوس، الأعضاء، التجديد، الخطط، المدربين والمبيعات — مقارنة بالفترة الماضية'),
              const Club360Screen(),
            ),
            Divider(height: 1, color: Hp.line, indent: 18.w),
            row(
              PhosphorIconsDuotone.path,
              Hp.blueText,
              Hp.blueBg,
              L.t('Member journey', 'رحلة الأعضاء'),
              L.t('Who is new, regular, slipping or gone — and why',
                  'مين جديد، منتظم، بيغيب أو انقطع — وليش'),
              const JourneyBoardScreen(),
            ),
          ],
        ),
      ),
    );
  }

  // ── Alerts — real conditions ──────────────────────────────────────────────

  Widget _buildAlerts(BuildContext context, int expiringSoon, int suspended,
      int unassigned, WidgetRef ref) {
    final alerts = <_Alert>[];

    if (expiringSoon > 0) {
      alerts.add(_Alert(
        icon: PhosphorIconsDuotone.calendarX,
        title: 'admin_alert_expiring_title'.trP(context, {'count': expiringSoon}),
        sub: 'admin_alert_expiring_sub'.tr(context),
        color: Hp.danger,
        bg: Hp.dangerBg,
        navIndex: 1, // Players tab
      ));
    }
    if (suspended > 0) {
      alerts.add(_Alert(
        icon: PhosphorIconsDuotone.prohibit,
        title: 'admin_alert_suspended_title'.trP(context, {'count': suspended}),
        sub: 'admin_alert_suspended_sub'.tr(context),
        color: Hp.warn,
        bg: Hp.warnBg,
        navIndex: 1, // Players tab
      ));
    }
    if (unassigned > 0) {
      alerts.add(_Alert(
        icon: PhosphorIconsDuotone.userMinus,
        title: 'admin_alert_no_coach_title'.trP(context, {'count': unassigned}),
        sub: 'admin_alert_no_coach_sub'.tr(context),
        color: Hp.orangeText,
        bg: Hp.orangeBg,
        navIndex: 4, // More tab (Coaches & Settings)
      ));
    }
    if (alerts.isEmpty) {
      alerts.add(_Alert(
        icon: PhosphorIconsDuotone.checkCircle,
        title: 'admin_alert_all_good_title'.tr(context),
        sub: 'admin_alert_all_good_sub'.tr(context),
        color: Hp.goodText,
        bg: Hp.goodBg,
      ));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(L.t('Needs your attention', 'محتاج انتباهك'), style: Hp.title),
        SizedBox(height: NxSpace.sm),
        for (var a in alerts) _buildAlertCard(a, ref),
      ],
    );
  }

  Widget _buildAlertCard(_Alert a, WidgetRef ref) {
    final tappable = a.navIndex != null;
    return Pressable(
      onTap: tappable ? () => ref.read(adminBottomNavProvider.notifier).setIndex(a.navIndex!) : null,
      child: Container(
        margin: EdgeInsets.only(bottom: NxSpace.xs),
        padding: EdgeInsets.all(NxSpace.md),
        decoration: BoxDecoration(color: a.bg, borderRadius: NxRadius.lgAll),
        child: Row(
          children: [
            AppGlyph(a.icon, color: a.color, size: NxIconSize.md),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.title, style: Hp.heading.copyWith(color: a.color)),
                  SizedBox(height: NxSpace.xxs * 0.5),
                  Text(a.sub, style: Hp.caption.copyWith(color: Hp.inkSoft)),
                ],
              ),
            ),
            if (tappable) ...[
              SizedBox(width: NxSpace.xs),
              AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, color: a.color, size: NxIconSize.xs * 0.8),
            ],
          ],
        ),
      ),
    );
  }
}
