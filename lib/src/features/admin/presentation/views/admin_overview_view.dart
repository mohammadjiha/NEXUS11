import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../journey/journey_board_screen.dart';
import '../../../player/providers/dashboard_providers.dart' show dashboardDateLabel;
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import '../screens/admin_dashboard_screen.dart';
import '../screens/club360_screen.dart';
import '../screens/renewals_board_screen.dart';

class AdminOverviewView extends ConsumerWidget {
  const AdminOverviewView({super.key});

  // ── Presence threshold ─────────────────────────────────────────────────────
  // A player is considered "live" if their lastLogin is within 2 hours.
  static const _liveThreshold = Duration(hours: 2);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Canonical gym id — derived once from the signed-in user and shared
    // across every feature (see currentGymIdProvider's doc comment).
    final gymId = ref.watch(currentGymIdProvider);

    if (gymId == null) {
      return ColoredBox(
        color: Hp.ground,
        child: Column(
          children: [
            _buildTopbar(context, ref),
            Expanded(
              child: Center(
                child: Text(
                  L.t('No gym assigned.', 'لا يوجد نادٍ معيّن.'),
                  style: Hp.body.copyWith(color: Hp.muted),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final playersAsync = ref.watch(adminPlayersProvider(gymId));
    final coachesAsync = ref.watch(adminCoachesProvider(gymId));
    final paymentsAsync = ref.watch(adminPaymentsProvider(gymId));
    final gymAsync = ref.watch(gymInfoProvider(gymId));
    final checkinsAsync = ref.watch(todayCheckInsProvider(gymId));

    final players = playersAsync.asData?.value ?? [];
    final coaches = coachesAsync.asData?.value ?? [];
    final payments = paymentsAsync.asData?.value ?? [];
    final gymInfo = gymAsync.asData?.value ?? {};
    final checkins = checkinsAsync.asData?.value ?? [];

    // ── Derived real stats ─────────────────────────────────────────────────
    final now = DateTime.now();

    // Live now: lastLogin within threshold
    final livePlayers = players
        .where((p) =>
            p.lastLogin != null &&
            now.difference(p.lastLogin!) <= _liveThreshold)
        .toList();
    final numLive = livePlayers.length;

    // Revenue — this month
    double thisMonthRevenue = 0;
    double lastMonthRevenue = 0;
    for (var p in payments) {
      if (p.date.year == now.year && p.date.month == now.month) {
        thisMonthRevenue += p.amount;
      }
      final lastMonth = DateTime(now.year, now.month - 1);
      if (p.date.year == lastMonth.year && p.date.month == lastMonth.month) {
        lastMonthRevenue += p.amount;
      }
    }

    // Revenue trend %
    String revenueTrend;
    Color revenueTrendColor;
    if (lastMonthRevenue == 0) {
      revenueTrend = 'admin_trend_new'.tr(context);
      revenueTrendColor = Hp.blueText;
    } else {
      final pct =
          ((thisMonthRevenue - lastMonthRevenue) / lastMonthRevenue * 100)
              .round();
      revenueTrend = pct >= 0 ? '▲ +$pct%' : '▼ $pct%';
      revenueTrendColor =
          pct >= 0 ? Hp.goodText : Hp.danger;
    }

    // Monthly chart data — last 6 calendar months
    final monthlyRevenue = _computeMonthlyRevenue(payments, now);

    // Expiring within 7 days
    int expiringSoon = 0;
    for (var p in players) {
      if (p.subscriptionEnd != null) {
        final daysLeft = p.subscriptionEnd!.difference(now).inDays;
        if (daysLeft >= 0 && daysLeft <= 7) expiringSoon++;
      }
    }

    // Active / suspended split
    final activePlayers = players.where((p) => p.isActive).length;
    final suspended = players.length - activePlayers;

    // Average adherence (only players with score > 0)
    final scoredPlayers =
        players.where((p) => p.adherenceScore > 0).toList();
    final avgAdherence = scoredPlayers.isEmpty
        ? null
        : scoredPlayers.fold(0.0, (s, p) => s + p.adherenceScore) /
            scoredPlayers.length;

    // Unassigned players (no coach)
    final unassigned =
        players.where((p) => p.assignedCoachUid == null).length;

    // Gym info
    final gymName = gymInfo['name'] as String? ??
        gymInfo['gymName'] as String? ??
        L.t('My Gym', 'ناديي');
    final gymCity = gymInfo['city'] as String? ??
        gymInfo['location'] as String? ??
        '';

    return ColoredBox(
      color: Hp.ground,
      child: Column(
        children: [
          _buildTopbar(context, ref, gymName),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(adminPlayersProvider(gymId));
                ref.invalidate(adminCoachesProvider(gymId));
                ref.invalidate(adminPaymentsProvider(gymId));
                ref.invalidate(gymInfoProvider(gymId));
              },
              color: Hp.orange,
              backgroundColor: Colors.white,
              // ORDER — what an owner opens the app to learn:
              //   how is the gym (hero) → what needs me (alerts) → the
              //   numbers, each a door (grid) → money → the deeper tools →
              //   who is training now.
              child: ListView(
                padding: EdgeInsets.fromLTRB(NxSpace.gutter, NxSpace.md, NxSpace.gutter, 14.h),
                children: [
                  _buildGymHero(
                    context,
                    activePlayers,
                    coaches.length,
                    thisMonthRevenue,
                    numLive,
                    gymName,
                    gymCity,
                    avgAdherence,
                  ),
                  SizedBox(height: NxSpace.lg),
                  _buildAlerts(context, expiringSoon, suspended, unassigned, ref),
                  SizedBox(height: NxSpace.lg),
                  Text(L.t('Your numbers — tap one', 'أرقامك — اكبس على أي واحد'), style: Hp.title),
                  SizedBox(height: NxSpace.sm),
                  _buildStatGrid(
                    context,
                    ref,
                    players,
                    checkins,
                    coaches.length,
                    thisMonthRevenue,
                    numLive,
                    expiringSoon,
                    suspended,
                    unassigned,
                    avgAdherence,
                    revenueTrend,
                    revenueTrendColor,
                  ),
                  SizedBox(height: NxSpace.sm),
                  _buildActualNetBanner(
                    context: context,
                    players: players,
                    thisMonthRevenue: thisMonthRevenue,
                  ),
                  SizedBox(height: NxSpace.lg),
                  Text(L.t('Tools', 'الأدوات'), style: Hp.title),
                  SizedBox(height: NxSpace.sm),
                  _buildTools(context, expiringSoon),
                  SizedBox(height: NxSpace.lg),
                  _buildRevenueChartCard(context, ref, monthlyRevenue, now),
                  SizedBox(height: NxSpace.sm),
                  _buildLiveActivityCard(context, ref, livePlayers, players),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Monthly revenue by calendar month ────────────────────────────────────

  static List<_MonthStat> _computeMonthlyRevenue(
      List<PaymentRecord> payments, DateTime now) {
    final result = <_MonthStat>[];
    for (int i = 5; i >= 0; i--) {
      final month = DateTime(now.year, now.month - i);
      double total = 0;
      for (var p in payments) {
        if (p.date.year == month.year && p.date.month == month.month) {
          total += p.amount;
        }
      }
      result.add(_MonthStat(month: month, amount: total));
    }
    return result;
  }

  // ── Top bar ───────────────────────────────────────────────────────────────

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

    showModalBottomSheet(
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
              return _buildChartBar(_monthLabel(stat.month), ratio, isNow: isNow);
            }).toList(),
          ),
        ],
      ),
    );
  }

  static String _monthLabel(DateTime d) {
    final months = L.isAr
        ? const ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
                 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر']
        : const ['Jan','Feb','Mar','Apr','May','Jun',
                 'Jul','Aug','Sep','Oct','Nov','Dec'];
    return months[d.month - 1];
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
              p.lastLogin != null ? _timeAgo(context, p.lastLogin!) : 'admin_active_member'.tr(context),
              p.subscriptionPlan ?? 'admin_member_fallback'.tr(context),
              isLive && livePlayers.contains(p) ? Hp.goodText : Hp.blueText,
            ),
        ],
      ),
    );
  }

  static String _timeAgo(BuildContext context, DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) {
      return 'admin_minutes_ago'.trP(context, {'n': diff.inMinutes});
    }
    if (diff.inHours < 24) {
      return 'admin_hours_ago'.trP(context, {'n': diff.inHours});
    }
    return 'admin_days_ago'.trP(context, {'n': diff.inDays});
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

// ── Data helpers ───────────────────────────────────────────────────────────────

class _MonthStat {
  final DateTime month;
  final double amount;
  const _MonthStat({required this.month, required this.amount});
}

class _Alert {
  final DuoIcon icon;
  final String title;
  final String sub;
  final Color color;
  final Color bg;
  final int? navIndex; // null = no navigation (e.g. "all clear")
  const _Alert({
    required this.icon,
    required this.title,
    required this.sub,
    required this.color,
    required this.bg,
    this.navIndex,
  });
}
