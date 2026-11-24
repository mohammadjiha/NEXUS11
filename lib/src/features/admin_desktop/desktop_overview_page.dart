import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/home_palette.dart';
import '../admin/data/admin_repository.dart';
import '../admin/presentation/screens/admin_dashboard_screen.dart'
    show adminBottomNavProvider;
import '../admin/presentation/screens/club360_screen.dart';
import '../admin/presentation/screens/renewals_board_screen.dart';
import '../admin/presentation/views/admin_checkin_view.dart';
import '../journey/journey_board_screen.dart';
import '../user/models/user_model.dart';
import 'desktop_panel.dart';
import 'desktop_players_page.dart';
import 'desktop_widgets.dart';

/// «الملخص» on the desktop: the club's numbers at a glance, what needs
/// attention, the owner's deeper tools (renewals, Club 360, member journey —
/// the same screens as the phone, in a side panel), then the two lists an
/// admin acts on daily — subscriptions about to end, and the latest
/// payments.
class DesktopOverviewPage extends ConsumerWidget {
  const DesktopOverviewPage({super.key, required this.user});

  final UserModel user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gymId = user.gymId ?? '';
    final gym = ref.watch(gymInfoProvider(gymId)).asData?.value ?? const {};
    final gymName = (gym['name'] ?? gym['gymName'] ?? '').toString();
    final playersAsync = ref.watch(adminPlayersProvider(gymId));
    final payments =
        ref.watch(adminPaymentsProvider(gymId)).asData?.value ??
        const <PaymentRecord>[];
    final expenses =
        ref.watch(adminExpensesProvider(gymId)).asData?.value ??
        const <Map<String, dynamic>>[];
    final checkIns =
        ref.watch(todayCheckInsProvider(gymId)).asData?.value ?? const [];

    void goTo(int i) => ref.read(adminBottomNavProvider.notifier).setIndex(i);
    // A players tile opens the table filtered to the players it counts.
    void goToPlayers(PlayerStatus? s) {
      ref.read(desktopPlayersIssueProvider.notifier).set(null);
      ref.read(desktopPlayersFilterProvider.notifier).set(s);
      goTo(1);
    }

    void goToIssue(PlayerIssue issue) {
      ref.read(desktopPlayersFilterProvider.notifier).set(null);
      ref.read(desktopPlayersIssueProvider.notifier).set(issue);
      goTo(1);
    }

    void panel(Widget child, {double width = 900}) =>
        showDesktopPanel(context, child: child, width: width);

    final name = (user.firstName ?? '').trim();
    return DesktopPage(
      title: name.isEmpty
          ? L.t('Overview', 'الملخص')
          : L.t('Welcome, $name', 'أهلاً $name'),
      subtitle: gymName.isEmpty ? null : gymName,
      children: [
        playersAsync.when(
          loading: () => const LoadingBox(),
          error: (e, _) => ErrorBox(e),
          data: (players) {
            final now = DateTime.now();
            final statuses = {for (final p in players) p.uid: statusOf(p, now)};
            int count(PlayerStatus s) =>
                statuses.values.where((v) => v == s).length;
            final monthStart = DateTime(now.year, now.month);
            final revenue = payments
                .where((p) => !p.date.isBefore(monthStart))
                .fold<double>(0, (a, p) => a + p.amount);
            final spent = expenses
                .where((e) {
                  final dt = expenseDate(e);
                  return dt != null && !dt.isBefore(monthStart);
                })
                .fold<double>(0, (a, e) => a + expenseAmount(e));
            final owed = players.fold<double>(
              0,
              (a, p) =>
                  a + ((p.amountRemaining ?? 0) > 0 ? p.amountRemaining! : 0),
            );

            final expiring =
                players
                    .where((p) => statuses[p.uid] == PlayerStatus.expiring)
                    .toList()
                  ..sort(
                    (a, b) => a.subscriptionEnd!.compareTo(b.subscriptionEnd!),
                  );
            final recent = [...payments]
              ..sort((a, b) => b.date.compareTo(a.date));

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StatGrid(
                  children: [
                    StatTile(
                      label: L.t('Players', 'اللاعبين'),
                      value: '${players.length}',
                      icon: Icons.groups_outlined,
                      onTap: () => goToPlayers(null),
                    ),
                    StatTile(
                      label: L.t('Active', 'فعّالين'),
                      value: '${count(PlayerStatus.active)}',
                      icon: Icons.check_circle_outline,
                      color: Hp.goodText,
                      background: Hp.goodBg,
                      onTap: () => goToPlayers(PlayerStatus.active),
                    ),
                    StatTile(
                      label: L.t('Expiring in 7 days', 'بينتهوا خلال ٧ أيام'),
                      value: '${count(PlayerStatus.expiring)}',
                      icon: Icons.schedule,
                      color: Hp.warn,
                      background: Hp.warnBg,
                      onTap: () => goToPlayers(PlayerStatus.expiring),
                    ),
                    StatTile(
                      label: L.t('Expired', 'منتهي اشتراكهم'),
                      value: '${count(PlayerStatus.expired)}',
                      icon: Icons.event_busy_outlined,
                      color: Hp.danger,
                      background: Hp.dangerBg,
                      onTap: () => goToPlayers(PlayerStatus.expired),
                    ),
                    StatTile(
                      label: L.t('Revenue this month', 'إيرادات هالشهر'),
                      value: money(revenue),
                      icon: Icons.trending_up,
                      color: Hp.goodText,
                      background: Hp.goodBg,
                      onTap: () => goTo(2),
                    ),
                    StatTile(
                      label: L.t('Expenses this month', 'مصاريف هالشهر'),
                      value: money(spent),
                      icon: Icons.trending_down,
                      color: Hp.danger,
                      background: Hp.dangerBg,
                      onTap: () => goTo(2),
                    ),
                    StatTile(
                      label: L.t('Owed by players', 'ذمم على اللاعبين'),
                      value: money(owed),
                      icon: Icons.account_balance_wallet_outlined,
                      color: Hp.warn,
                      background: Hp.warnBg,
                      onTap: () => goTo(2),
                    ),
                    StatTile(
                      label: L.t('Check-ins today', 'حضور اليوم'),
                      value: '${checkIns.length}',
                      icon: Icons.login,
                      onTap: () => panel(
                        AdminCheckinView(gymId: gymId, adminUid: user.uid),
                        width: 760,
                      ),
                    ),
                  ],
                ),
                ..._alerts(players, now, goToPlayers, goToIssue),
                const SizedBox(height: 24),
                _sectionTitle(L.t('Tools', 'أدوات المتابعة')),
                StatGrid(
                  children: [
                    DesktopActionCard(
                      DesktopAction(
                        Icons.autorenew,
                        Hp.goodText,
                        Hp.goodBg,
                        L.t('Renewals', 'متابعة التجديد'),
                        expiring.isEmpty
                            ? L.t(
                                'Renewal rate and who to contact',
                                'نسبة التجديد ومين لازم تتواصل معه',
                              )
                            : L.t(
                                '${expiring.length} ending this week · renewal rate',
                                '${expiring.length} بينتهوا هالأسبوع · نسبة التجديد',
                              ),
                        () => panel(const RenewalsBoardScreen()),
                      ),
                    ),
                    DesktopActionCard(
                      DesktopAction(
                        Icons.insights,
                        Hp.orangeText,
                        Hp.orangeBg,
                        'Club 360',
                        L.t(
                          'Money, members, renewals, plans, coaches — vs last period',
                          'الفلوس، الأعضاء، التجديد، الخطط، المدربين — مقارنة بالفترة الماضية',
                        ),
                        () => panel(const Club360Screen()),
                      ),
                    ),
                    DesktopActionCard(
                      DesktopAction(
                        Icons.route_outlined,
                        Hp.blueText,
                        Hp.blueBg,
                        L.t('Member journey', 'رحلة الأعضاء'),
                        L.t(
                          'Who is new, regular, slipping or gone — and why',
                          'مين جديد، منتظم، بيغيب أو انقطع — وليش',
                        ),
                        () => panel(const JourneyBoardScreen()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                LayoutBuilder(
                  builder: (context, c) {
                    final expiringCard = DesktopCard(
                      title: L.t('Ending soon', 'اشتراكات قربت تخلص'),
                      child: DesktopTable(
                        columns: [
                          (L.t('Player', 'اللاعب'), 3),
                          (L.t('Ends', 'ينتهي'), 2),
                          (L.t('Days', 'باقي'), 1),
                        ],
                        emptyText: L.t(
                          'No subscriptions end this week.',
                          'ما في اشتراكات بتخلص هالأسبوع.',
                        ),
                        rows: [
                          for (final p in expiring.take(10))
                            [
                              cellText(playerName(p), bold: true),
                              cellText(dmy(p.subscriptionEnd)),
                              cellText(
                                L.t(
                                  '${daysLeft(p, now)} d',
                                  '${daysLeft(p, now)} يوم',
                                ),
                                color: Hp.warn,
                              ),
                            ],
                        ],
                        onRowTap: (i) =>
                            openPlayerPanel(context, ref, expiring[i], gymId),
                      ),
                    );
                    final paymentsCard = DesktopCard(
                      title: L.t('Latest payments', 'آخر الدفعات'),
                      child: DesktopTable(
                        columns: [
                          (L.t('Player', 'اللاعب'), 3),
                          (L.t('Amount', 'المبلغ'), 2),
                          (L.t('Date', 'التاريخ'), 2),
                        ],
                        rows: [
                          for (final p in recent.take(10))
                            [
                              cellText(
                                p.playerName.isEmpty ? '—' : p.playerName,
                                bold: true,
                              ),
                              cellText(money(p.amount), color: Hp.goodText),
                              cellText(dmy(p.date)),
                            ],
                        ],
                      ),
                    );
                    if (c.maxWidth < 900) {
                      return Column(
                        children: [
                          expiringCard,
                          const SizedBox(height: 16),
                          paymentsCard,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: expiringCard),
                        const SizedBox(width: 16),
                        Expanded(child: paymentsCard),
                      ],
                    );
                  },
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _sectionTitle(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      s,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w800,
        color: Hp.ink,
      ),
    ),
  );

  /// What needs the owner's attention, as on the phone's overview: players
  /// who owe money, players without a coach, suspended accounts. Each opens
  /// the players table filtered to them.
  List<Widget> _alerts(
    List<UserModel> players,
    DateTime now,
    void Function(PlayerStatus?) goToPlayers,
    void Function(PlayerIssue) goToIssue,
  ) {
    final owing = players.where(playerOwes).length;
    final noCoach = players
        .where((p) => p.isActive && playerHasNoCoach(p))
        .length;
    final suspended = players
        .where((p) => statusOf(p, now) == PlayerStatus.suspended)
        .length;
    final items = <Widget>[
      if (owing > 0)
        _AlertChip(
          icon: Icons.account_balance_wallet_outlined,
          color: Hp.danger,
          background: Hp.dangerBg,
          text: L.t('$owing players owe money', '$owing لاعب عليهم ذمم'),
          onTap: () => goToIssue(PlayerIssue.owes),
        ),
      if (noCoach > 0)
        _AlertChip(
          icon: Icons.person_off_outlined,
          color: Hp.warn,
          background: Hp.warnBg,
          text: L.t(
            '$noCoach players have no coach',
            '$noCoach لاعب بدون كوتش',
          ),
          onTap: () => goToIssue(PlayerIssue.noCoach),
        ),
      if (suspended > 0)
        _AlertChip(
          icon: Icons.block,
          color: Hp.muted,
          background: Hp.fill,
          text: L.t('$suspended suspended accounts', '$suspended حساب موقوف'),
          onTap: () => goToPlayers(PlayerStatus.suspended),
        ),
    ];
    if (items.isEmpty) return const [];
    return [
      const SizedBox(height: 16),
      Wrap(spacing: 10, runSpacing: 10, children: items),
    ];
  }
}

class _AlertChip extends StatelessWidget {
  const _AlertChip({
    required this.icon,
    required this.color,
    required this.background,
    required this.text,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Text(
                text,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                L.isAr ? Icons.chevron_left : Icons.chevron_right,
                color: color,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
