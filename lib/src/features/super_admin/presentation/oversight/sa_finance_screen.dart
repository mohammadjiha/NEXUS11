import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../payment/super_admin_invoices_screen.dart';
import '../shell/sa_ui.dart';
import '../shell/sa_user_screen.dart';
import 'sa_charts.dart';
import 'sa_data_views.dart';
import 'sa_shop_orders_screen.dart';

/// Every payment in the last [_months] months, across all gyms — the one
/// collection-group query this screen and the home charts share.
const _months = 6;

final saRecentPaymentsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  final now = DateTime.now();
  final from = DateTime(now.year, now.month - (_months - 1), 1);
  return FirebaseFirestore.instance
      .collectionGroup('payments')
      .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => s.docs
          .map((d) => {
                ...d.data(),
                'id': d.id,
                // users/{uid}/payments/{id}
                'ownerUid': d.reference.parent.parent?.id ?? '',
              })
          .toList());
});

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// When the money came in — the date the gym owner's «المالية» screen uses
/// too (paymentDate, else createdAt), so both screens put a payment in the
/// same month. An imported payment is dated to its subscription's start.
DateTime? _paidOn(Map<String, dynamic> p) =>
    saDate(p['paymentDate']) ?? saDate(p['createdAt']);

/// The platform's money in one place: revenue by month and by gym, who owes,
/// who ends this week, who has just ended — plus commissions and the shop.
class SaFinanceScreen extends ConsumerStatefulWidget {
  const SaFinanceScreen({super.key});

  @override
  ConsumerState<SaFinanceScreen> createState() => _SaFinanceScreenState();
}

class _SaFinanceScreenState extends ConsumerState<SaFinanceScreen> {
  String _list = 'expiring';

  @override
  Widget build(BuildContext context) {
    final payments = ref.watch(saRecentPaymentsProvider);
    final users = ref.watch(saAllUsersProvider).asData?.value ?? const [];
    final gyms = ref.watch(saGymsProvider).asData?.value ?? const [];
    final gymName = {for (final g in gyms) '${g['id']}': '${g['name']}'};
    final now = DateTime.now();
    final pays = payments.asData?.value ?? const [];

    // Revenue by month (oldest → newest).
    final months = [
      for (var i = _months - 1; i >= 0; i--) DateTime(now.year, now.month - i, 1)
    ];
    double monthTotal(DateTime m) => pays.where((p) {
          final t = _paidOn(p);
          return t != null && t.year == m.year && t.month == m.month;
        }).fold(0.0, (a, p) => a + _num(p['amount']));
    final byMonth = [for (final m in months) monthTotal(m)];
    final thisMonth = byMonth.last;
    final lastMonth = byMonth.length > 1 ? byMonth[byMonth.length - 2] : 0.0;

    // This month by gym.
    final perGym = <String, double>{};
    for (final p in pays) {
      final t = _paidOn(p);
      if (t == null || t.year != now.year || t.month != now.month) continue;
      final g = '${p['gymId'] ?? ''}';
      perGym[g] = (perGym[g] ?? 0) + _num(p['amount']);
    }
    final gymRows = perGym.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    final players = users
        .where((u) =>
            ((u['role'] as String?) ?? 'player') == 'player' &&
            u['deleted'] != true)
        .toList();
    final owing = players.where((u) => _num(u['amountRemaining']) > 0).toList()
      ..sort((a, b) => _num(b['amountRemaining']).compareTo(_num(a['amountRemaining'])));
    final owed = owing.fold(0.0, (a, u) => a + _num(u['amountRemaining']));
    final expiring = players.where((u) {
      final e = saDate(u['subscriptionEnd']);
      if (e == null) return false;
      final d = e.difference(now).inDays;
      return !e.isBefore(now) && d <= 7;
    }).toList()
      ..sort((a, b) => saDate(a['subscriptionEnd'])!.compareTo(saDate(b['subscriptionEnd'])!));
    final lapsed = players.where((u) {
      final e = saDate(u['subscriptionEnd']);
      return e != null && e.isBefore(now) && now.difference(e).inDays <= 30;
    }).toList()
      ..sort((a, b) => saDate(b['subscriptionEnd'])!.compareTo(saDate(a['subscriptionEnd'])!));
    final frozen = players.where((u) => u['isFrozen'] == true).toList();

    final lists = {
      'expiring': ('بتخلص هالأسبوع', expiring),
      'owing': ('عليهم مبالغ', owing),
      'lapsed': ('خلصت آخر 30 يوم', lapsed),
      'frozen': ('مجمّدين', frozen),
    };
    final shown = lists[_list]!.$2;

    return SaPage(
      title: 'المال والاشتراكات',
      subtitle: 'كل الأندية',
      heroChild: Column(children: [
        Row(children: [
          SaHeroStat(saMoney(thisMonth), 'هالشهر د.أ'),
          SizedBox(width: 2.w),
          SaHeroStat(saMoney(lastMonth), 'الشهر الماضي'),
          SizedBox(width: 2.w),
          SaHeroStat(saMoney(owed), 'ديون د.أ'),
        ]),
        SizedBox(height: 1.h),
        Row(children: [
          SaHeroStat('${expiring.length}', 'بتخلص بأسبوع'),
          SizedBox(width: 2.w),
          SaHeroStat('${lapsed.length}', 'خلصت بشهر'),
          SizedBox(width: 2.w),
          SaHeroStat('${frozen.length}', 'مجمّد'),
        ]),
      ]),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 6.h),
        children: [
          SaCard(children: [
            SaTile(
              icon: Icons.receipt_long_rounded,
              color: Ax.orangeText,
              title: 'فواتير العمولة',
              onTap: () => saPush(context, const SuperAdminInvoicesScreen()),
            ),
            SaTile(
              icon: Icons.shopping_bag_rounded,
              color: Ax.blueText,
              title: 'طلبات متجر NEXUS',
              subtitle: 'تحضير، توصيل، إلغاء واسترجاع',
              onTap: () => saPush(context, const SaShopOrdersScreen()),
            ),
          ]),
          const SaSectionTitle('الإيرادات آخر 6 شهور'),
          Container(
            padding: EdgeInsets.all(4.w),
            decoration: Ax.card,
            child: payments.hasError
                ? Text('ما قدرنا نقرا المدفوعات: ${payments.error}')
                : SaBarChart(
                    values: byMonth,
                    labels: [for (final m in months) '${m.month}/${m.year % 100}'],
                    valueText: saMoney,
                  ),
          ),
          SaSectionTitle('هالشهر حسب النادي (${gymRows.length})'),
          if (gymRows.isEmpty)
            Text('ما في دفعات هالشهر',
                style: TextStyle(fontSize: 14.sp, color: Ax.muted))
          else
            SaCard(children: [
              for (final e in gymRows)
                SaTile(
                  icon: Icons.apartment_rounded,
                  title: gymName[e.key] ?? (e.key.isEmpty ? 'بدون نادي' : e.key),
                  trailing: Text('${saMoney(e.value)} د.أ',
                      style: TextStyle(
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w900,
                          color: Ax.goodText)),
                ),
            ]),
          const SaSectionTitle('اللاعبين'),
          SaChips(
            value: _list,
            onChanged: (v) => setState(() => _list = v),
            options: {
              for (final e in lists.entries) e.key: '${e.value.$1} (${e.value.$2.length})'
            },
          ),
          SizedBox(height: 1.h),
          if (shown.isEmpty)
            Text('ما في حدا', style: TextStyle(fontSize: 14.sp, color: Ax.muted))
          else
            SaCard(children: [
              for (final u in shown.take(200))
                SaTile(
                  icon: Icons.person_rounded,
                  title: saUserName(u),
                  subtitle: [
                    gymName['${u['gymId']}'] ?? '',
                    if (_num(u['amountRemaining']) > 0)
                      'عليه ${saMoney(u['amountRemaining'])} د.أ',
                    'لحد ${saDay(saDate(u['subscriptionEnd']))}',
                    if (u['isFrozen'] == true) 'مجمّد',
                  ].where((s) => s.isNotEmpty).join(' · '),
                  onTap: () => saPush(context, SaUserScreen(uid: '${u['uid']}')),
                ),
            ]),
          const SaSectionTitle('آخر الدفعات'),
          SaCard(children: [
            for (final p in pays.where((p) => _num(p['amount']) != 0).take(40))
              SaTile(
                icon: Icons.payments_rounded,
                color: Ax.goodText,
                title: '${saMoney(p['amount'])} د.أ · ${p['playerName'] ?? ''}',
                subtitle: [
                  gymName['${p['gymId']}'] ?? '${p['gymId'] ?? ''}',
                  '${p['planName'] ?? ''}',
                  saWhen(_paidOn(p)),
                ].join(' · '),
                onTap: '${p['ownerUid']}'.isEmpty
                    ? null
                    : () => saPush(context, SaUserScreen(uid: '${p['ownerUid']}')),
              ),
          ]),
        ],
      ),
    );
  }
}
