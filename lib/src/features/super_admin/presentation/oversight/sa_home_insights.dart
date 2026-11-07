import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../shell/sa_gym_screen.dart';
import '../shell/sa_ui.dart';
import 'sa_charts.dart';
import 'sa_coach_screen.dart';
import 'sa_data_views.dart';
import 'sa_finance_screen.dart';

/// Chats with a message in the last week — enough to see which coaches leave
/// players waiting, without reading every conversation ever. lastMessageTime
/// is an ISO string, which sorts as text in time order.
final _recentChatsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  final since =
      DateTime.now().subtract(const Duration(days: 7)).toIso8601String();
  return FirebaseFirestore.instance
      .collection('chats')
      .where('lastMessageTime', isGreaterThanOrEqualTo: since)
      .snapshots()
      .map((s) => s.docs.map((d) => d.data()).toList());
});

final _trialStatusesProvider = StreamProvider.autoDispose<Map<String, int>>((ref) {
  return FirebaseFirestore.instance.collection('trialRequests').snapshots().map((s) {
    final m = <String, int>{};
    for (final d in s.docs) {
      final st = '${d.data()['status'] ?? 'pending'}';
      m[st] = (m[st] ?? 0) + 1;
    }
    return m;
  });
});

/// The home tab's second half: what needs a look (smart alerts) and how the
/// platform is moving (activity, sign-ups, revenue, trials).
class SaHomeInsights extends ConsumerWidget {
  const SaHomeInsights({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(saAllUsersProvider).asData?.value ?? const [];
    final gyms = ref.watch(saGymsProvider).asData?.value ?? const [];
    final chats = ref.watch(_recentChatsProvider).asData?.value ?? const [];
    final trials = ref.watch(_trialStatusesProvider).asData?.value ?? const {};
    final pays = ref.watch(saRecentPaymentsProvider).asData?.value ?? const [];
    final now = DateTime.now();

    // ── Activity ───────────────────────────────────────────────────────────
    int activeWithin(int days) => users.where((u) {
          final t = saDate(u['lastLogin']);
          return t != null && now.difference(t).inDays < days;
        }).length;
    final today = users.where((u) {
      final t = saDate(u['lastLogin']);
      return t != null && t.year == now.year && t.month == now.month && t.day == now.day;
    }).length;

    // ── Sign-ups per week, last 8 weeks ───────────────────────────────────
    final weekStart = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: (now.weekday % 7)));
    final weeks = [for (var i = 7; i >= 0; i--) weekStart.subtract(Duration(days: 7 * i))];
    final signups = [
      for (final w in weeks)
        users.where((u) {
          final c = saDate(u['createdAt']);
          return c != null && !c.isBefore(w) && c.isBefore(w.add(const Duration(days: 7)));
        }).length.toDouble()
    ];

    // ── Revenue per month (shared with the finance screen) ────────────────
    final months = [for (var i = 5; i >= 0; i--) DateTime(now.year, now.month - i)];
    final revenue = [
      for (final m in months)
        pays.where((p) {
          // Dated as the finance screens date it: paymentDate, else createdAt.
          final t = saDate(p['paymentDate']) ?? saDate(p['createdAt']);
          return t != null && t.year == m.year && t.month == m.month;
        }).fold<double>(0, (a, p) => a + ((p['amount'] as num?)?.toDouble() ?? 0))
    ];

    // ── Smart alerts ───────────────────────────────────────────────────────
    final byGym = <String, List<Map<String, dynamic>>>{};
    for (final u in users) {
      final g = '${u['gymId'] ?? ''}';
      if (g.isNotEmpty) (byGym[g] ??= []).add(u);
    }
    final alerts = <(IconData, Color, String, String, VoidCallback)>[];
    for (final g in gyms) {
      if (g['archived'] == true || g['isActive'] == false) continue;
      final id = '${g['id']}';
      final people = byGym[id] ?? const [];
      final players = people.where((u) => ((u['role'] as String?) ?? 'player') == 'player').toList();
      if (people.isEmpty) continue;
      final lastSeen = people
          .map((u) => saDate(u['lastLogin']))
          .whereType<DateTime>()
          .fold<DateTime?>(null, (a, t) => a == null || t.isAfter(a) ? t : a);
      if (lastSeen == null || now.difference(lastSeen).inDays >= 7) {
        alerts.add((
          Icons.bedtime_rounded,
          Ax.warn,
          L.t("Inactive club: ${g['name']}", 'نادي بلا نشاط: ${g['name']}'),
          lastSeen == null ? L.t('Nobody opened the app', 'ما حدا فتح التطبيق') : L.t('Last opened ${saAgo(lastSeen)}', 'آخر فتح ${saAgo(lastSeen)}'),
          () => saPush(context, SaGymScreen(gymId: id)),
        ));
      }
      if (players.length >= 5) {
        final expired = players.where((u) {
          final e = saDate(u['subscriptionEnd']);
          return e != null && e.isBefore(now);
        }).length;
        if (expired / players.length >= 0.3) {
          alerts.add((
            Icons.event_busy_rounded,
            Ax.danger,
            L.t("Many expired subscriptions: ${g['name']}", 'اشتراكات منتهية كثير: ${g['name']}'),
            L.t('$expired of ${players.length} players (${(100 * expired / players.length).round()}%)', '$expired من ${players.length} لاعب (${(100 * expired / players.length).round()}%)'),
            () => saPush(context, SaGymScreen(gymId: id)),
          ));
        }
      }
    }
    // Coaches who have left a player waiting more than a day.
    final roleOf = {for (final u in users) '${u['uid']}': u};
    final waitingByCoach = <String, int>{};
    for (final c in chats) {
      final t = saDate(c['lastMessageTime']);
      if (t == null || now.difference(t).inHours < 24) continue;
      final unread = c['unreadCounts'];
      if (unread is! Map) continue;
      for (final p in (c['participants'] as List? ?? const [])) {
        final u = roleOf['$p'];
        if (u == null || u['role'] != 'coach') continue;
        if (((unread['$p'] as num?) ?? 0) > 0) {
          waitingByCoach['$p'] = (waitingByCoach['$p'] ?? 0) + 1;
        }
      }
    }
    for (final e in waitingByCoach.entries) {
      final coach = roleOf[e.key]!;
      alerts.add((
        Icons.mark_chat_unread_rounded,
        Ax.orangeText,
        L.t("Coach hasn't replied: ${saUserName(coach)}", 'مدرب ما ردّ: ${saUserName(coach)}'),
        L.t('${e.value} players waiting more than a day for a reply', '${e.value} لاعب بستنّى رده أكثر من يوم'),
        () => saPush(context, SaCoachScreen(coach: coach)),
      ));
    }

    int t(String s) => trials[s] ?? 0;
    final trialTotal = trials.values.fold<int>(0, (a, b) => a + b);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SaSectionTitle(alerts.isEmpty ? L.t('Smart alerts ✅', 'تنبيهات ذكية ✅') : L.t('Smart alerts (${alerts.length})', 'تنبيهات ذكية (${alerts.length})')),
        if (alerts.isEmpty)
          Container(
            padding: EdgeInsets.all(4.w),
            decoration: Ax.card,
            child: Text(L.t('No sleeping clubs, no late coaches, and no collapsing subscriptions.', 'ما في أندية نايمة، ولا مدربين متأخرين، ولا اشتراكات منهارة.'),
                style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
          )
        else
          SaCard(children: [
            for (final a in alerts.take(20))
              SaTile(icon: a.$1, color: a.$2, title: a.$3, subtitle: a.$4, onTap: a.$5),
          ]),
        SaSectionTitle(L.t('Activity', 'النشاط')),
        Row(children: [
          _stat('$today', 'فتحوا اليوم'),
          SizedBox(width: 2.w),
          _stat('${activeWithin(7)}', L.t('This week', 'هالأسبوع')),
          SizedBox(width: 2.w),
          _stat('${activeWithin(30)}', L.t('This month', 'هالشهر')),
        ]),
        SaSectionTitle(L.t('New sign-ups (last 8 weeks)', 'تسجيلات جديدة (آخر 8 أسابيع)')),
        Container(
          padding: EdgeInsets.all(4.w),
          decoration: Ax.card,
          child: SaBarChart(
            values: signups,
            labels: [for (final w in weeks) '${w.day}/${w.month}'],
            color: Ax.blueText,
          ),
        ),
        SaSectionTitle(L.t('Revenue (last 6 months)', 'الإيرادات (آخر 6 شهور)'),
            trailing: TextButton(
              onPressed: () => saPush(context, const SaFinanceScreen()),
              child: Text(L.t('Details', 'التفاصيل')),
            )),
        Container(
          padding: EdgeInsets.all(4.w),
          decoration: Ax.card,
          child: SaBarChart(
            values: revenue,
            labels: [for (final m in months) '${m.month}/${m.year % 100}'],
            valueText: saMoney,
          ),
        ),
        SaSectionTitle(L.t('Trial requests ($trialTotal)', 'طلبات التجربة ($trialTotal)')),
        Container(
          padding: EdgeInsets.all(4.w),
          decoration: Ax.card,
          child: trialTotal == 0
              ? Text(L.t('No requests yet', 'ما في طلبات لسا'), style: TextStyle(fontSize: 14.sp, color: Ax.muted))
              : SaFunnel(rows: [
                  (L.t('All requests', 'كل الطلبات'), trialTotal, Ax.blueText),
                  (L.t('Waiting for you', 'بانتظارك'), t('pending') + t('needs_info'), Ax.warn),
                  (L.t('Approved/active', 'موافَق/شغّالة'), t('approved') + t('active'), Ax.orange),
                  (L.t('Became members', 'صاروا أعضاء'), t('member'), Ax.goodText),
                  (L.t('Ended without subscribing', 'خلصت بدون اشتراك'), t('expired'), Ax.muted),
                  (L.t('Rejected', 'مرفوضة'), t('rejected'), Ax.danger),
                ]),
        ),
      ],
    );
  }

  Widget _stat(String v, String l) => Expanded(
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.4.h),
          decoration: Ax.card,
          child: Column(children: [
            Text(v,
                style: TextStyle(
                    fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            Text(l, style: TextStyle(fontSize: 13.sp, color: Ax.muted)),
          ]),
        ),
      );
}
