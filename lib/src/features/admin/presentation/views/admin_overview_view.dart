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
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'admin_overview_view/topbar.dart';
part 'admin_overview_view/live_activity_card.dart';
part 'admin_overview_view/month_stat.dart';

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

  static String _monthLabel(DateTime d) {
    final months = L.isAr
        ? const ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
                 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر']
        : const ['Jan','Feb','Mar','Apr','May','Jun',
                 'Jul','Aug','Sep','Oct','Nov','Dec'];
    return months[d.month - 1];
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
}

// ── Data helpers ───────────────────────────────────────────────────────────────
