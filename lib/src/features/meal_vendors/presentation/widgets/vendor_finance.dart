import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_design.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../domain/models/meal_vendor_models.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Kitchen money, read-only.
//
// Players pay CASH to the kitchen (on delivery or pickup), so the kitchen
// holds the whole order value and owes NEXUS its commission. Every figure
// here is computed from the kitchen's own delivered orders, whose commission
// was frozen at the moment of sale, minus what has been settled:
//
//   vendorSettlements/{id}  { vendorId, amount, method, periodFrom, periodTo,
//                             gross, commission, note, createdAt }
//
// Written only by the Super Admin (firestore.rules); a kitchen reads its own.
// ─────────────────────────────────────────────────────────────────────────────

class VendorSettlement {
  const VendorSettlement({
    required this.id,
    required this.amount,
    required this.method,
    required this.periodFrom,
    required this.periodTo,
    required this.note,
    this.createdAt,
  });

  final String id;
  final double amount;
  final String method;
  final String periodFrom;
  final String periodTo;
  final String note;
  final DateTime? createdAt;

  factory VendorSettlement.fromMap(String id, Map<String, dynamic> m) {
    final t = m['createdAt'];
    return VendorSettlement(
      id: id,
      amount: (m['amount'] as num?)?.toDouble() ?? 0,
      method: '${m['method'] ?? ''}',
      periodFrom: '${m['periodFrom'] ?? ''}',
      periodTo: '${m['periodTo'] ?? ''}',
      note: '${m['note'] ?? ''}',
      createdAt: t is Timestamp ? t.toDate() : null,
    );
  }
}

final vendorSettlementsProvider = StreamProvider.autoDispose
    .family<List<VendorSettlement>, String>((ref, vid) {
      return FirebaseFirestore.instance
          .collection('vendorSettlements')
          .where('vendorId', isEqualTo: vid)
          .snapshots()
          .map((q) {
            final l = q.docs.map((d) => VendorSettlement.fromMap(d.id, d.data())).toList()
              ..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
            return l;
          });
    });

/// Every delivered order of a kitchen — the ones that count for money.
/// Same query shape as the dashboard's (vendorId + createdAt) so it needs no
/// new index; the status filter is applied here.
final vendorDeliveredOrdersProvider = StreamProvider.autoDispose
    .family<List<MealOrder>, String>((ref, vid) {
      return FirebaseFirestore.instance
          .collection('mealOrders')
          .where('vendorId', isEqualTo: vid)
          .orderBy('createdAt', descending: true)
          .limit(1000)
          .snapshots()
          .map((q) => q.docs
              .map((d) => MealOrder.fromMap(d.id, d.data()))
              .where((o) => o.status == MealOrderStatus.delivered)
              .toList());
    });

typedef VendorTotals = ({int orders, double gross, double commission});

VendorTotals vendorTotals(Iterable<MealOrder> orders) {
  var gross = 0.0, commission = 0.0, n = 0;
  for (final o in orders) {
    n++;
    gross += o.totalAmount;
    commission += o.commission;
  }
  return (orders: n, gross: gross, commission: commission);
}

String vendorMoney(double v) => v.toStringAsFixed(2);

enum FinancePeriod { week, month, all }

bool inFinancePeriod(MealOrder o, FinancePeriod p) {
  if (p == FinancePeriod.all) return true;
  final t = o.deliveredAt ?? o.createdAt;
  if (t == null) return false;
  final now = DateTime.now();
  final from = p == FinancePeriod.week
      ? DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6))
      : DateTime(now.year, now.month);
  return !t.isBefore(from);
}

/// The kitchen's «المالية» tab.
class VendorFinanceView extends ConsumerStatefulWidget {
  const VendorFinanceView({super.key, required this.vendorId});

  final String vendorId;

  @override
  ConsumerState<VendorFinanceView> createState() => _VendorFinanceViewState();
}

class _VendorFinanceViewState extends ConsumerState<VendorFinanceView> {
  FinancePeriod _period = FinancePeriod.month;

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(vendorDeliveredOrdersProvider(widget.vendorId));
    final settlements =
        ref.watch(vendorSettlementsProvider(widget.vendorId)).asData?.value ?? const [];

    return orders.when(
      loading: () => const SkeletonListPage(),
      error: (_, _) => Center(
        child: NxEmptyState(
          icon: Icons.cloud_off_rounded,
          message: L.t('Could not load your numbers', 'تعذّر تحميل الأرقام'),
        ),
      ),
      data: (all) {
        final period = vendorTotals(all.where((o) => inFinancePeriod(o, _period)));
        final life = vendorTotals(all);
        final settled = settlements.fold<double>(0, (s, e) => s + e.amount);
        final owed = life.commission - settled;

        return ListView(
          padding: EdgeInsets.fromLTRB(
            NxSpace.gutter,
            NxSpace.lg,
            NxSpace.gutter,
            NxSpace.xxl * 2,
          ),
          children: [
            Wrap(spacing: NxSpace.xs, children: [
              for (final p in FinancePeriod.values)
                NxChoice(
                  label: switch (p) {
                    FinancePeriod.week => L.t('7 days', '٧ أيام'),
                    FinancePeriod.month => L.t('This month', 'هالشهر'),
                    FinancePeriod.all => L.t('All time', 'الكل'),
                  },
                  selected: _period == p,
                  onTap: () => setState(() => _period = p),
                ),
            ]),
            SizedBox(height: NxSpace.md),
            NxCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _row(L.t('Delivered orders', 'طلبات مُسلّمة'), '${period.orders}'),
                _row(L.t('Orders value', 'قيمة الطلبات'), '${vendorMoney(period.gross)} ${L.t('JD', 'د.أ')}'),
                _row(L.t('Cash you collected', 'النقد يلي استلمته'),
                    '${vendorMoney(period.gross)} ${L.t('JD', 'د.أ')}'),
                _row(L.t('NEXUS commission', 'عمولة NEXUS'),
                    '− ${vendorMoney(period.commission)} ${L.t('JD', 'د.أ')}',
                    colour: NxColor.bad),
                const NxDashedLine(),
                SizedBox(height: NxSpace.xs),
                _row(L.t('Your share', 'صافي المطبخ'),
                    '${vendorMoney(period.gross - period.commission)} ${L.t('JD', 'د.أ')}',
                    strong: true, colour: NxColor.good),
              ]),
            ),
            SizedBox(height: NxSpace.md),
            NxCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(L.t('Balance with NEXUS', 'الرصيد مع NEXUS'), style: NxType.heading),
                SizedBox(height: NxSpace.xs),
                _row(L.t('Commission to date', 'العمولة لحد اليوم'), '${vendorMoney(life.commission)} ${L.t('JD', 'د.أ')}'),
                _row(L.t('Settled', 'تمت تسويته'), '${vendorMoney(settled)} ${L.t('JD', 'د.أ')}'),
                _row(
                  owed >= 0 ? L.t('Due to NEXUS', 'مستحق لـ NEXUS') : L.t('Due to you', 'مستحق إلك'),
                  '${vendorMoney(owed.abs())} ${L.t('JD', 'د.أ')}',
                  strong: true,
                  colour: owed > 0.004 ? NxColor.brandInk : NxColor.good,
                ),
              ]),
            ),
            SizedBox(height: NxSpace.lg),
            NxSectionHeader(L.t('Settlements', 'التسويات'), count: settlements.length),
            SizedBox(height: NxSpace.xs),
            if (settlements.isEmpty)
              Text(L.t('No settlements yet', 'ما في تسويات لسا'), style: NxType.caption)
            else
              for (final s in settlements)
                NxCard(
                  margin: EdgeInsets.only(bottom: NxSpace.xs),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                          s.periodFrom.isEmpty ? L.t('Settlement', 'تسوية') : '${s.periodFrom} → ${s.periodTo}',
                          style: NxType.body.copyWith(fontWeight: NxType.strong),
                        ),
                        if (s.note.isNotEmpty) Text(s.note, style: NxType.caption),
                      ]),
                    ),
                    Text('${vendorMoney(s.amount)} ${L.t('JD', 'د.أ')}',
                        style: NxType.body.copyWith(fontWeight: NxType.strong)),
                  ]),
                ),
          ],
        );
      },
    );
  }

  Widget _row(String k, String v, {bool strong = false, Color? colour}) => Padding(
        padding: EdgeInsets.symmetric(vertical: NxSpace.xxs),
        child: Row(children: [
          Expanded(child: Text(k, style: strong ? NxType.heading : NxType.body)),
          Text(v,
              textDirection: TextDirection.ltr,
              style: (strong ? NxType.heading : NxType.body).copyWith(
                fontWeight: NxType.strong,
                color: colour ?? NxColor.ink,
              )),
        ]),
      );
}
