import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/vendor_ticket_pdf.dart';

// ─────────────────────────────────────────────────────────────────────────────
// شاشة التحضير — the kitchen's pass, for cooking rather than for reading.
//
// Instead of opening orders one by one: what to cook in total (8 chicken,
// 4 salads), when each order is due, every allergy in red, a printed ticket
// per order, and one tap to move orders along. Placed orders are NOT here —
// they are accepted on the orders board, where the allergy confirmation is.
//
// Writes are the same ones the orders board makes (status + updatedAt, which
// the rules already allow the kitchen); a weekly bundle's day is marked with
// daysDone.
// ─────────────────────────────────────────────────────────────────────────────

final _prepOrdersProvider = StreamProvider.autoDispose
    .family<List<MealOrder>, String>((ref, vid) {
      return FirebaseFirestore.instance
          .collection('mealOrders')
          .where('vendorId', isEqualTo: vid)
          .orderBy('createdAt', descending: true)
          .limit(200)
          .snapshots()
          .map((q) => q.docs.map((d) => MealOrder.fromMap(d.id, d.data())).toList());
    });

final _prepVendorProvider = StreamProvider.autoDispose.family<MealVendor?, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('vendors')
      .doc(vid)
      .snapshots()
      .map((d) => d.exists ? MealVendor.fromMap(d.id, d.data()!) : null);
});

enum _Stage { all, accepted, preparing, ready }

class VendorPrepScreen extends ConsumerStatefulWidget {
  const VendorPrepScreen({super.key, required this.vendorId});

  final String vendorId;

  @override
  ConsumerState<VendorPrepScreen> createState() => _VendorPrepScreenState();
}

class _VendorPrepScreenState extends ConsumerState<VendorPrepScreen> {
  _Stage _stage = _Stage.all;
  bool _busy = false;

  String get _today => mealVendorDayKey(DateTime.now());

  /// What is on the pass today: normal orders being worked on, plus bundle
  /// orders whose today's dish is not handed over yet.
  List<MealOrder> _active(List<MealOrder> all) {
    final today = _today;
    return all.where((o) {
      const working = {
        MealOrderStatus.accepted,
        MealOrderStatus.preparing,
        MealOrderStatus.ready,
      };
      if (!working.contains(o.status)) return false;
      if (o.isBundle) {
        return o.dayFor(today) != null && !o.daysDone.contains(today);
      }
      return true;
    }).toList()
      ..sort((a, b) => _due(a).compareTo(_due(b)));
  }

  int _prepMinutes = 45;

  DateTime _due(MealOrder o) {
    if (o.isBundle) {
      final n = DateTime.now();
      return DateTime(n.year, n.month, n.day, 13);
    }
    return (o.createdAt ?? DateTime.now()).add(Duration(minutes: _prepMinutes));
  }

  String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _dueLabel(MealOrder o) =>
      o.isBundle ? L.t('Today', 'اليوم') : L.t('Due ${_hhmm(_due(o))}', 'قبل ${_hhmm(_due(o))}');

  /// Dish → portions, across what is still to be cooked.
  Map<String, int> _totals(List<MealOrder> list) {
    final m = <String, int>{};
    for (final o in list) {
      if (o.status == MealOrderStatus.ready) continue;
      final day = o.dayFor(_today);
      if (o.isBundle && day != null) {
        m[day.productName] = (m[day.productName] ?? 0) + 1;
      } else {
        for (final l in o.lines) {
          m[l.productName] = (m[l.productName] ?? 0) + l.quantity;
        }
      }
    }
    final sorted = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return {for (final e in sorted) e.key: e.value};
  }

  Future<void> _setStatus(List<MealOrder> orders, MealOrderStatus next) async {
    if (orders.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final db = FirebaseFirestore.instance;
      final batch = db.batch();
      for (final o in orders) {
        batch.update(db.collection('mealOrders').doc(o.id), {
          'status': next.id,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
      unawaited(HapticFeedback.mediumImpact());
    } catch (_) {
      if (mounted) AppSnackbar.error(context, L.t('Could not update', 'تعذّر التحديث'));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _bundleDayDone(MealOrder o) async {
    try {
      await FirebaseFirestore.instance.collection('mealOrders').doc(o.id).update({
        'daysDone': FieldValue.arrayUnion([_today]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      unawaited(HapticFeedback.mediumImpact());
    } catch (_) {
      if (mounted) AppSnackbar.error(context, L.t('Could not update', 'تعذّر التحديث'));
    }
  }

  Future<void> _print(List<MealOrder> orders, String kitchen) async {
    try {
      await printKitchenTickets(orders, kitchenName: kitchen, dayKey: _today, dueLabel: _dueLabel);
    } catch (_) {
      if (mounted) AppSnackbar.error(context, L.t('Could not print', 'تعذّرت الطباعة'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final vendor = ref.watch(_prepVendorProvider(widget.vendorId)).asData?.value;
    _prepMinutes = (vendor?.prepMinutes ?? 0) > 0 ? vendor!.prepMinutes : 45;
    final all = ref.watch(_prepOrdersProvider(widget.vendorId)).asData?.value ?? const [];
    final active = _active(all);
    final waiting = all.where((o) => o.status == MealOrderStatus.placed).length;
    final accepted = active.where((o) => o.status == MealOrderStatus.accepted).toList();
    final preparing = active.where((o) => o.status == MealOrderStatus.preparing).toList();
    final ready = active.where((o) => o.status == MealOrderStatus.ready).toList();
    final shown = switch (_stage) {
      _Stage.all => active,
      _Stage.accepted => accepted,
      _Stage.preparing => preparing,
      _Stage.ready => ready,
    };
    final totals = _totals(active);
    final allergic = active.where((o) => o.allergies.trim().isNotEmpty).length;

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        // ── Pinned header ──────────────────────────────────────────────────
        Container(
          width: double.infinity,
          color: Ax.hero,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 2.h),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20.sp),
                  ),
                  Expanded(
                    child: Text(L.t('Prep board · today', 'شاشة التحضير · اليوم'),
                        style: TextStyle(color: Colors.white, fontSize: 19.sp, fontWeight: FontWeight.w900)),
                  ),
                  IconButton(
                    tooltip: L.t('Print all', 'اطبع الكل'),
                    onPressed: shown.isEmpty ? null : () => _print(shown, vendor?.name ?? 'NEXUS'),
                    icon: Icon(Icons.print_rounded, color: Colors.white, size: 20.sp),
                  ),
                ]),
                SizedBox(height: 1.h),
                Row(children: [
                  _stat('${accepted.length}', L.t('To start', 'للتحضير')),
                  SizedBox(width: 2.w),
                  _stat('${preparing.length}', L.t('Cooking', 'قيد التحضير')),
                  SizedBox(width: 2.w),
                  _stat('${ready.length}', L.t('Ready', 'جاهز')),
                ]),
              ]),
            ),
          ),
        ),

        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
            children: [
              if (waiting > 0)
                _banner(
                  Icons.notifications_active_rounded,
                  Ax.orangeText,
                  Ax.orangeBg,
                  L.t('$waiting new orders waiting for you to accept on the orders board',
                      '$waiting طلب جديد بانتظار قبولك من شاشة الطلبات'),
                ),
              if (allergic > 0)
                _banner(
                  Icons.warning_amber_rounded,
                  Ax.danger,
                  Ax.dangerBg,
                  L.t('$allergic orders have allergies — check the red tickets',
                      '$allergic طلب فيه حساسية — انتبه للتذاكر الحمرا'),
                ),

              // ── What to cook ─────────────────────────────────────────────
              Text(L.t('To cook now', 'المطلوب تحضيره'),
                  style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
              SizedBox(height: 1.h),
              if (totals.isEmpty)
                Container(
                  padding: EdgeInsets.all(4.w),
                  decoration: Ax.card,
                  child: Text(L.t('Nothing to cook right now', 'ما في شي للتحضير هلأ'),
                      style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
                )
              else
                Container(
                  decoration: Ax.card,
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
                  child: Column(children: [
                    for (final e in totals.entries)
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 0.8.h),
                        child: Row(children: [
                          Container(
                            constraints: BoxConstraints(minWidth: 11.w),
                            padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.6.h),
                            decoration: BoxDecoration(
                              color: Ax.orange,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: Alignment.center,
                            child: Text('${e.value}',
                                style: TextStyle(color: Colors.white, fontSize: 16.sp, fontWeight: FontWeight.w900)),
                          ),
                          SizedBox(width: 3.w),
                          Expanded(
                            child: Text(e.key,
                                style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
                          ),
                        ]),
                      ),
                  ]),
                ),

              SizedBox(height: 2.h),
              // ── Bulk ───────────────────────────────────────────────────────
              Row(children: [
                Expanded(
                  child: _bulk(
                    L.t('Start all (${accepted.where((o) => !o.isBundle).length})',
                        'ابدأ الكل (${accepted.where((o) => !o.isBundle).length})'),
                    Icons.local_fire_department_rounded,
                    () => _setStatus(accepted.where((o) => !o.isBundle).toList(), MealOrderStatus.preparing),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: _bulk(
                    L.t('All cooking → ready', 'كل التحضير ← جاهز'),
                    Icons.check_circle_rounded,
                    () => _setStatus(preparing.where((o) => !o.isBundle).toList(), MealOrderStatus.ready),
                  ),
                ),
              ]),

              SizedBox(height: 2.h),
              Wrap(spacing: 2.w, children: [
                for (final s in _Stage.values)
                  ChoiceChip(
                    label: Text(switch (s) {
                      _Stage.all => L.t('All', 'الكل'),
                      _Stage.accepted => L.t('To start', 'للتحضير'),
                      _Stage.preparing => L.t('Cooking', 'قيد التحضير'),
                      _Stage.ready => L.t('Ready', 'جاهز'),
                    }),
                    labelStyle: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                      color: _stage == s ? Ax.orangeText : Ax.inkSoft,
                    ),
                    selected: _stage == s,
                    selectedColor: Ax.orangeBg,
                    backgroundColor: Colors.white,
                    side: BorderSide(color: _stage == s ? Ax.orange : Ax.line),
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _stage = s),
                  ),
              ]),
              SizedBox(height: 1.2.h),
              for (final o in shown) _ticket(o, vendor?.name ?? 'NEXUS'),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _ticket(MealOrder o, String kitchen) {
    final allergy = o.allergies.trim();
    final day = o.dayFor(_today);
    final (next, label) = switch (o.status) {
      MealOrderStatus.accepted => (MealOrderStatus.preparing, L.t('Start', 'ابدأ التحضير')),
      MealOrderStatus.preparing => (MealOrderStatus.ready, L.t('Ready', 'جاهز')),
      _ => (null, ''),
    };
    return Container(
      margin: EdgeInsets.only(bottom: 1.4.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: allergy.isNotEmpty ? Ax.danger : Ax.line,
          width: allergy.isNotEmpty ? 2 : 1,
        ),
        boxShadow: Ax.cardShadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 0),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.playerName.isEmpty ? '—' : o.playerName,
                    style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
                Text(
                  [
                    _dueLabel(o),
                    o.isPickup ? L.t('Pickup', 'استلام') : L.t('Delivery', 'توصيل'),
                    if (o.isBundle) L.t('Weekly bundle', 'باقة أسبوعية'),
                    o.status.labelFor(L.isAr),
                  ].join(' · '),
                  style: TextStyle(fontSize: 13.sp, color: Ax.muted, fontWeight: FontWeight.w700),
                ),
              ]),
            ),
            IconButton(
              tooltip: L.t('Print ticket', 'اطبع التذكرة'),
              onPressed: () => _print([o], kitchen),
              icon: Icon(Icons.print_outlined, color: Ax.inkSoft, size: 19.sp),
            ),
          ]),
        ),
        if (allergy.isNotEmpty)
          Container(
            margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
            padding: EdgeInsets.all(3.w),
            decoration: BoxDecoration(color: Ax.dangerBg, borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.warning_amber_rounded, color: Ax.danger, size: 18.sp),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  [
                    L.t('Allergy: $allergy', 'حساسية: $allergy'),
                    if (o.allergyMatches.isNotEmpty)
                      L.t('Matches this order: ${o.allergyMatches.join('، ')}',
                          'موجودة بهالطلب: ${o.allergyMatches.join('، ')}'),
                  ].join('\n'),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900, color: Ax.danger, height: 1.4),
                ),
              ),
            ]),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 1.2.h, 4.w, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (day != null)
              _line(1, day.productName, const [], '')
            else
              for (final l in o.lines) _line(l.quantity, l.productName, l.options.map((e) => e.name).toList(), l.note),
            if (o.note.trim().isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: 0.6.h),
                child: Text(L.t('Note: ${o.note}', 'ملاحظة: ${o.note}'),
                    style: TextStyle(fontSize: 13.5.sp, color: Ax.inkSoft)),
              ),
          ]),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 1.4.h, 4.w, 1.5.h),
          child: o.isBundle
              ? _action(L.t('Handed over today', 'سُلّمت اليوم'), Ax.good, () => _bundleDayDone(o))
              : next == null
                  ? Text(
                      o.isPickup
                          ? L.t('Waiting for pickup', 'بانتظار الاستلام')
                          : L.t('Send it out from the orders board', 'ابعته من شاشة الطلبات'),
                      style: TextStyle(fontSize: 13.5.sp, color: Ax.goodText, fontWeight: FontWeight.w800),
                    )
                  : _action(label, next == MealOrderStatus.ready ? Ax.good : Ax.orange,
                      () => _setStatus([o], next)),
        ),
      ]),
    );
  }

  Widget _line(int qty, String name, List<String> options, String note) => Padding(
        padding: EdgeInsets.only(bottom: 0.6.h),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$qty × $name',
              style: TextStyle(fontSize: 15.5.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
          for (final op in options)
            Text('  + $op', style: TextStyle(fontSize: 13.5.sp, color: Ax.inkSoft)),
          if (note.trim().isNotEmpty)
            Text('  ${L.t('Note', 'ملاحظة')}: $note',
                style: TextStyle(fontSize: 13.5.sp, color: Ax.orangeText, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _action(String label, Color c, VoidCallback onTap) => SizedBox(
        height: 5.8.h,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: c,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _busy ? null : onTap,
          child: Text(label, style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900)),
        ),
      );

  Widget _bulk(String label, IconData icon, VoidCallback onTap) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _busy ? null : onTap,
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 1.6.h, horizontal: 2.w),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Ax.line),
            ),
            child: Column(children: [
              Icon(icon, color: Ax.orange, size: 20.sp),
              SizedBox(height: 0.5.h),
              Text(label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
            ]),
          ),
        ),
      );

  Widget _stat(String n, String label) => Expanded(
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.2.h),
          decoration: BoxDecoration(color: Ax.heroRaised, borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            Text(n, style: TextStyle(color: Colors.white, fontSize: 20.sp, fontWeight: FontWeight.w900)),
            Text(label, style: TextStyle(color: Ax.onHeroMuted, fontSize: 12.5.sp, fontWeight: FontWeight.w700)),
          ]),
        ),
      );

  Widget _banner(IconData icon, Color fg, Color bg, String text) => Container(
        margin: EdgeInsets.only(bottom: 1.4.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(icon, color: fg, size: 18.sp),
          SizedBox(width: 2.5.w),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 14.sp, color: fg, fontWeight: FontWeight.w800)),
          ),
        ]),
      );
}
