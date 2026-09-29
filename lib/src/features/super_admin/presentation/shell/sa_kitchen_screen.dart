import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../meal_vendors/domain/models/meal_vendor_models.dart';
import '../../../meal_vendors/presentation/screens/vendor_menu_screen.dart'
    show vendorMenuProvider;
import 'sa_ui.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Kitchens, for the Super Admin: one page per kitchen, the disputes across all
// of them, and creating a new one. Every write here is one the rules already
// allow a super admin (vendors, vendorProducts, mealOrders: write if
// isSuperAdmin()) or a callable that checks the super admin role itself.
// ─────────────────────────────────────────────────────────────────────────────

final _saVendorProvider = StreamProvider.autoDispose
    .family<MealVendor?, String>((ref, vid) {
      return FirebaseFirestore.instance
          .collection('vendors')
          .doc(vid)
          .snapshots()
          .map((d) => d.exists ? MealVendor.fromMap(d.id, d.data()!) : null);
    });

/// Same query as the kitchen's own board (its composite index already exists).
final _saVendorOrdersProvider = StreamProvider.autoDispose
    .family<List<MealOrder>, String>((ref, vid) {
      return FirebaseFirestore.instance
          .collection('mealOrders')
          .where('vendorId', isEqualTo: vid)
          .orderBy('createdAt', descending: true)
          .limit(200)
          .snapshots()
          .map((q) => q.docs.map((d) => MealOrder.fromMap(d.id, d.data())).toList());
    });

/// Every open dispute, all kitchens. A single equality — no index needed.
final saDisputesProvider = StreamProvider.autoDispose<List<MealOrder>>((ref) {
  return FirebaseFirestore.instance
      .collection('mealOrders')
      .where('receipt', isEqualTo: 'disputed')
      .limit(100)
      .snapshots()
      .map((q) => q.docs.map((d) => MealOrder.fromMap(d.id, d.data())).toList()
        ..sort((a, b) => (b.receiptAt ?? DateTime(0)).compareTo(a.receiptAt ?? DateTime(0))));
});

String _money(double v) =>
    v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);

String _when(DateTime? d) => d == null
    ? ''
    : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

Color _statusColor(MealOrderStatus s) => switch (s) {
  MealOrderStatus.placed => Ax.orangeText,
  MealOrderStatus.accepted || MealOrderStatus.preparing => Ax.blueText,
  MealOrderStatus.outForDelivery => Ax.blueText,
  MealOrderStatus.delivered => Ax.goodText,
  MealOrderStatus.cancelled => Ax.muted,
};

Future<void> _call(String phone) async {
  final p = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (p.isEmpty) return;
  await launchUrl(Uri.parse('tel:$p'));
}

// ── One kitchen ──────────────────────────────────────────────────────────────

class SaKitchenScreen extends ConsumerStatefulWidget {
  const SaKitchenScreen({super.key, required this.vendorId});
  final String vendorId;

  @override
  ConsumerState<SaKitchenScreen> createState() => _SaKitchenScreenState();
}

class _SaKitchenScreenState extends ConsumerState<SaKitchenScreen> {
  int _tab = 0; // 0 overview, 1 dishes, 2 orders

  String get _vid => widget.vendorId;
  DocumentReference<Map<String, dynamic>> get _doc =>
      FirebaseFirestore.instance.collection('vendors').doc(_vid);

  Future<void> _run(Future<void> Function() f, {String ok = 'تم ✅'}) async {
    try {
      await f();
      if (mounted) AppSnackbar.auto(context, ok);
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, 'ما زبط: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_saVendorProvider(_vid));
    return Scaffold(
      backgroundColor: Ax.ground,
      body: async.when(
        loading: () =>
            const Center(child: CircularProgressIndicator(color: Ax.orange)),
        error: (e, _) => Center(child: Text('$e')),
        data: (v) => v == null
            ? const Center(child: Text('المطبخ مش موجود'))
            : _body(v),
      ),
    );
  }

  Widget _body(MealVendor v) {
    final orders = ref.watch(_saVendorOrdersProvider(_vid)).asData?.value ?? const [];
    final dishes = ref.watch(vendorMenuProvider(_vid)).asData?.value ?? const [];
    final delivered = orders.where((o) => o.status == MealOrderStatus.delivered);
    final revenue = delivered.fold<double>(0, (s, o) => s + o.totalAmount);
    final due = delivered.fold<double>(0, (s, o) => s + o.commission);
    final live = orders
        .where((o) =>
            o.status != MealOrderStatus.delivered &&
            o.status != MealOrderStatus.cancelled)
        .length;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SaHero(
            title: v.name.isEmpty ? '—' : v.name,
            subtitle: [
              v.isActive ? 'مفعّل' : 'موقوف',
              'عمولة ${_money(v.commissionPercent)}%',
              if (v.ratingAvg != null)
                '⭐ ${v.ratingAvg!.toStringAsFixed(1)} (${v.ratingCount})',
            ].join(' · '),
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            child: Column(children: [
              Row(children: [
                SaHeroStat('${orders.length}', 'طلب'),
                SizedBox(width: 2.w),
                SaHeroStat('$live', 'شغّال'),
                SizedBox(width: 2.w),
                SaHeroStat(_money(revenue), 'مبيعات د.أ'),
                SizedBox(width: 2.w),
                SaHeroStat(_money(due), 'عمولتنا'),
              ]),
              SizedBox(height: 1.6.h),
              _segments(dishes.length, orders.length),
            ]),
          ),
        ),
        ...switch (_tab) {
          1 => _dishes(dishes),
          2 => _orders(orders),
          _ => _overview(v),
        },
        SliverToBoxAdapter(child: SizedBox(height: 6.h)),
      ],
    );
  }

  Widget _segments(int dishes, int orders) {
    Widget seg(int i, String t) => Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tab = i),
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.h),
          decoration: BoxDecoration(
            color: _tab == i ? Ax.orange : Ax.heroRaised,
            borderRadius: BorderRadius.circular(3.w),
          ),
          alignment: Alignment.center,
          child: Text(t,
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5.sp)),
        ),
      ),
    );
    return Row(children: [
      seg(0, 'التحكم'),
      SizedBox(width: 2.w),
      seg(1, 'الأصناف ($dishes)'),
      SizedBox(width: 2.w),
      seg(2, 'الطلبات ($orders)'),
    ]);
  }

  // ── Overview ─────────────────────────────────────────────────────────────

  List<Widget> _overview(MealVendor v) => [
    SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      sliver: SliverList.list(children: [
        const SaSectionTitle('التحكم'),
        SaCard(children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.6.h),
            child: Row(children: [
              Expanded(
                child: Text('المطبخ ظاهر ويستقبل طلبات',
                    style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.ink)),
              ),
              Switch.adaptive(
                value: v.isActive,
                activeTrackColor: Ax.orange,
                onChanged: (x) => _run(() => _doc.update({'isActive': x})),
              ),
            ]),
          ),
          SaTile(
            icon: Icons.percent_rounded,
            color: Ax.orangeText,
            title: 'نسبة العمولة',
            subtitle: '${_money(v.commissionPercent)}% — بتنطبق على الطلبات الجديدة',
            onTap: () => _editNumber(
                'نسبة العمولة (0–100)', v.commissionPercent, 'commissionPercent',
                max: 100),
          ),
          SaTile(
            icon: Icons.shopping_bag_rounded,
            title: 'أقل مبلغ للطلب',
            subtitle: '${_money(v.minOrderAmount)} د.أ',
            onTap: () => _editNumber(
                'أقل مبلغ للطلب (د.أ)', v.minOrderAmount, 'minOrderAmount'),
          ),
          SaTile(
            icon: Icons.edit_rounded,
            title: 'الاسم والوصف والرقم والمناطق',
            onTap: () => _editInfo(v),
          ),
        ]),
        const SaSectionTitle('تواصل'),
        SaCard(children: [
          if (v.phone.isNotEmpty)
            SaTile(
              icon: Icons.call_rounded,
              color: Ax.goodText,
              title: 'اتصل بالمطبخ',
              subtitle: '⁦${v.phone}⁩',
              onTap: () => _call(v.phone),
            ),
          SaTile(
            icon: Icons.copy_rounded,
            title: 'انسخ معرّف المطبخ',
            subtitle: _vid,
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: _vid));
              if (mounted) AppSnackbar.auto(context, 'انسخ ✅');
            },
          ),
        ]),
        const SaSectionTitle('منطقة الخطر'),
        SaCard(children: [
          SaTile(
            icon: Icons.delete_forever_rounded,
            color: Ax.danger,
            title: 'حذف المطبخ',
            subtitle: 'بيوقف دخوله وبيشيله من السوق — طلباته القديمة بتضل',
            onTap: () => _delete(v),
          ),
        ]),
      ]),
    ),
  ];

  // ── Dishes ───────────────────────────────────────────────────────────────

  List<Widget> _dishes(List<VendorProduct> dishes) => [
    SliverPadding(
      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
      sliver: dishes.isEmpty
          ? const SliverToBoxAdapter(
              child: Center(child: Text('ما في أصناف لسا')))
          : SliverList.builder(
              itemCount: dishes.length,
              itemBuilder: (_, i) {
                final p = dishes[i];
                return Padding(
                  padding: EdgeInsets.only(bottom: 1.h),
                  child: Container(
                    decoration: Ax.card,
                    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                    child: Row(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2.5.w),
                        child: p.images.isEmpty
                            ? Container(
                                width: 13.w,
                                height: 13.w,
                                color: Ax.ground,
                                child: const Icon(Icons.restaurant_rounded,
                                    color: Ax.faint),
                              )
                            : Image.network(p.images.first,
                                width: 13.w, height: 13.w, fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => SizedBox(
                                    width: 13.w, height: 13.w)),
                      ),
                      SizedBox(width: 3.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.name,
                                style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w800,
                                    color: Ax.ink)),
                            Text(
                              '${_money(p.price)} د.أ · ${p.kind.labelFor(true)}'
                              '${p.calories > 0 ? ' · ${p.calories} سعرة' : ''}',
                              style: TextStyle(fontSize: 12.sp, color: Ax.muted),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: p.isActive,
                        activeTrackColor: Ax.orange,
                        onChanged: (x) => _run(() => FirebaseFirestore.instance
                            .collection('vendorProducts')
                            .doc(p.id)
                            .update({'isActive': x})),
                      ),
                    ]),
                  ),
                );
              },
            ),
    ),
  ];

  // ── Orders ───────────────────────────────────────────────────────────────

  List<Widget> _orders(List<MealOrder> orders) => [
    SliverPadding(
      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
      sliver: orders.isEmpty
          ? const SliverToBoxAdapter(child: Center(child: Text('ما في طلبات لسا')))
          : SliverList.builder(
              itemCount: orders.length,
              itemBuilder: (_, i) => SaOrderCard(order: orders[i]),
            ),
    ),
  ];

  // ── Dialogs ──────────────────────────────────────────────────────────────

  Future<void> _editNumber(String label, double current, String field,
      {double? max}) async {
    final c = TextEditingController(text: _money(current));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    final n = double.tryParse(c.text.trim());
    if (ok != true || n == null || n < 0 || (max != null && n > max)) return;
    await _run(() => _doc.update({field: n}));
  }

  Future<void> _editInfo(MealVendor v) async {
    final n = TextEditingController(text: v.name);
    final d = TextEditingController(text: v.description);
    final p = TextEditingController(text: v.phone);
    final a = TextEditingController(text: v.areas.join('، '));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('بيانات المطبخ'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: n, decoration: const InputDecoration(labelText: 'الاسم')),
            TextField(
                controller: d,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'الوصف')),
            TextField(
                controller: p,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'الهاتف')),
            TextField(
                controller: a,
                decoration: const InputDecoration(
                    labelText: 'المناطق', helperText: 'افصل بينها بفاصلة')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true || n.text.trim().isEmpty) return;
    await _run(() => _doc.update({
          'name': n.text.trim(),
          'description': d.text.trim(),
          'phone': p.text.trim(),
          'areas': a.text
              .split(RegExp('[,،]'))
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(),
        }));
  }

  /// Same callable and same safeguard as the web panel: the kitchen's name
  /// has to be typed, and the function checks it again.
  Future<void> _delete(MealVendor v) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف المطبخ'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('اكتب اسم المطبخ «${v.name}» للتأكيد.'),
          TextField(controller: c),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('احذف', style: TextStyle(color: Ax.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('deleteMealVendor')
          .call({'vendorId': _vid, 'confirmName': c.text.trim()});
      if (!mounted) return;
      AppSnackbar.auto(context, 'انحذف المطبخ');
      Navigator.of(context).maybePop();
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      AppSnackbar.auto(
          context,
          e.code == 'failed-precondition'
              ? 'الاسم مش مطابق — ما انحذف شي'
              : 'ما زبط: ${e.message}');
    }
  }
}

// ── An order, as a card (used on the kitchen page and the disputes list) ────

class SaOrderCard extends StatelessWidget {
  const SaOrderCard({super.key, required this.order, this.kitchenName});
  final MealOrder order;
  final String? kitchenName;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final disputed = o.receipt == MealReceipt.disputed;
    return Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: Container(
        decoration: Ax.card,
        padding: EdgeInsets.all(3.5.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(
                  kitchenName ?? o.playerName,
                  style: TextStyle(
                      fontSize: 14.sp, fontWeight: FontWeight.w900, color: Ax.ink),
                ),
              ),
              SaPill(
                disputed ? 'بلاغ: ما وصل' : o.status.labelFor(true),
                color: disputed ? Ax.danger : _statusColor(o.status),
              ),
            ]),
            SizedBox(height: 0.4.h),
            Text(
              [
                if (kitchenName != null) o.playerName,
                o.summaryFor(true),
                '${_money(o.totalAmount)} د.أ',
              ].join(' · '),
              style: TextStyle(fontSize: 12.5.sp, color: Ax.inkSoft),
            ),
            Text(
              [
                _when(o.createdAt),
                if (o.address.isNotEmpty) o.address,
              ].join(' · '),
              style: TextStyle(fontSize: 11.5.sp, color: Ax.muted),
            ),
            if (o.allergies.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: 0.4.h),
                child: Text('حساسية: ${o.allergies}',
                    style: TextStyle(fontSize: 12.sp, color: Ax.danger)),
              ),
            if (disputed && o.disputeNote.isNotEmpty)
              Container(
                width: double.infinity,
                margin: EdgeInsets.only(top: 0.8.h),
                padding: EdgeInsets.all(2.5.w),
                decoration: BoxDecoration(
                  color: Ax.dangerBg,
                  borderRadius: BorderRadius.circular(2.5.w),
                ),
                child: Text('«${o.disputeNote}»',
                    style: TextStyle(fontSize: 12.5.sp, color: Ax.ink)),
              ),
            if (o.rating > 0)
              Padding(
                padding: EdgeInsets.only(top: 0.4.h),
                child: Text(
                  '${'★' * o.rating}${o.ratingComment.isNotEmpty ? ' — ${o.ratingComment}' : ''}',
                  style: TextStyle(fontSize: 12.sp, color: Ax.orangeText),
                ),
              ),
            if (o.phone.isNotEmpty || disputed) ...[
              SizedBox(height: 0.8.h),
              Wrap(spacing: 2.w, runSpacing: 0.6.h, children: [
                if (o.phone.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => _call(o.phone),
                    icon: const Icon(Icons.call_rounded, size: 18),
                    label: const Text('اتصل باللاعب'),
                  ),
                if (disputed) ...[
                  OutlinedButton(
                    onPressed: () => _resolve(context, delivered: true),
                    child: const Text('طلع واصل'),
                  ),
                  OutlinedButton(
                    onPressed: () => _resolve(context, delivered: false),
                    style: OutlinedButton.styleFrom(foregroundColor: Ax.danger),
                    child: const Text('ما وصل — ألغِ الطلب'),
                  ),
                ],
              ]),
            ],
          ],
        ),
      ),
    );
  }

  /// Settles a dispute with the values the order already knows:
  /// - it did arrive → receipt `confirmed` (as if the player had confirmed;
  ///   the player can then rate it).
  /// - it never arrived → status `cancelled`, so it drops out of the kitchen's
  ///   sales and our commission, which only count `delivered`.
  Future<void> _resolve(BuildContext context, {required bool delivered}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(delivered ? 'الطلب وصل؟' : 'إلغاء الطلب؟'),
        content: Text(delivered
            ? 'البلاغ بيتسكّر والطلب بيحسب واصل.'
            : 'الطلب بيصير ملغى وبيطلع من مبيعات المطبخ وعمولتنا. رجّع المصاري للاعب إذا كان دافع.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد')),
        ],
      ),
    );
    if (ok != true) return;
    final ref = FirebaseFirestore.instance.collection('mealOrders').doc(order.id);
    try {
      await ref.update(delivered
          ? {
              'receipt': 'confirmed',
              'receiptAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
              'resolvedBy': 'super_admin',
            }
          : {
              'status': 'cancelled',
              'updatedAt': FieldValue.serverTimestamp(),
              'resolvedBy': 'super_admin',
            });
      if (context.mounted) AppSnackbar.auto(context, 'تم ✅');
    } catch (e) {
      if (context.mounted) AppSnackbar.auto(context, 'ما زبط: $e');
    }
  }
}

// ── Disputes, all kitchens ───────────────────────────────────────────────────

class SaDisputesScreen extends ConsumerWidget {
  const SaDisputesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(saDisputesProvider);
    final vendors = ref.watch(saVendorsProvider).asData?.value ?? const [];
    final nameOf = {for (final v in vendors) v['id'] as String: v['name'] as String? ?? ''};
    // A cancelled order has been settled even though receipt stays disputed.
    final list = (async.asData?.value ?? const <MealOrder>[])
        .where((o) => o.status != MealOrderStatus.cancelled)
        .toList();
    return Scaffold(
      backgroundColor: Ax.ground,
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: SaHero(
            title: 'بلاغات الطلبات',
            subtitle: '${list.length} طلب اللاعب بيقول ما وصل',
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
        if (async.isLoading)
          const SliverFillRemaining(
              child: Center(child: CircularProgressIndicator(color: Ax.orange)))
        else if (list.isEmpty)
          const SliverFillRemaining(child: Center(child: Text('ما في بلاغات ✅')))
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
            sliver: SliverList.builder(
              itemCount: list.length,
              itemBuilder: (_, i) => SaOrderCard(
                order: list[i],
                kitchenName: nameOf[list[i].vendorId] ?? list[i].vendorId,
              ),
            ),
          ),
      ]),
    );
  }
}

// ── New kitchen ──────────────────────────────────────────────────────────────

class SaNewKitchenSheet extends StatefulWidget {
  const SaNewKitchenSheet({super.key});

  @override
  State<SaNewKitchenSheet> createState() => _SaNewKitchenSheetState();
}

class _SaNewKitchenSheetState extends State<SaNewKitchenSheet> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _desc = TextEditingController();
  final _areas = TextEditingController();
  final _comm = TextEditingController(text: '10');
  final _min = TextEditingController(text: '0');
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _result;

  Future<void> _create() async {
    if (_name.text.trim().isEmpty || _email.text.trim().isEmpty) {
      setState(() => _error = 'الاسم والإيميل مطلوبين');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('createMealVendor')
          .call({
            'name': _name.text.trim(),
            'email': _email.text.trim(),
            'phone': _phone.text.trim(),
            'description': _desc.text.trim(),
            'areas': _areas.text
                .split(RegExp('[,،]'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList(),
            'commissionPercent': double.tryParse(_comm.text.trim()) ?? 0,
            'minOrderAmount': double.tryParse(_min.text.trim()) ?? 0,
          });
      setState(() => _result = Map<String, dynamic>.from(res.data as Map));
    } on FirebaseFunctionsException catch (e) {
      setState(() => _error = e.message ?? e.code);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      padding: EdgeInsets.fromLTRB(
          5.w, 2.4.h, 5.w, MediaQuery.of(context).viewInsets.bottom + 3.h),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(r == null ? 'مطبخ جديد' : 'انعمل المطبخ ✅',
                style: TextStyle(
                    fontSize: 18.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            SizedBox(height: 1.6.h),
            if (r == null) ...[
              TextField(controller: _name, decoration: const InputDecoration(labelText: 'اسم المطبخ *')),
              TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                      labelText: 'إيميل الدخول *',
                      helperText: 'لازم يكون مش مستعمل بأي حساب تاني')),
              TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'الهاتف')),
              TextField(controller: _desc, decoration: const InputDecoration(labelText: 'الوصف')),
              TextField(
                  controller: _areas,
                  decoration: const InputDecoration(labelText: 'المناطق (بفاصلة)')),
              Row(children: [
                Expanded(
                  child: TextField(
                      controller: _comm,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'العمولة %')),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: TextField(
                      controller: _min,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'أقل طلب د.أ')),
                ),
              ]),
              if (_error != null)
                Padding(
                  padding: EdgeInsets.only(top: 1.h),
                  child: Text(_error!, style: const TextStyle(color: Ax.danger)),
                ),
              SizedBox(height: 2.h),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Ax.orange,
                  padding: EdgeInsets.symmetric(vertical: 1.6.h),
                ),
                onPressed: _busy ? null : _create,
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Text('إنشاء'),
              ),
            ] else ...[
              _line('الإيميل', '${r['email'] ?? ''}'),
              _line('كلمة السر المؤقتة', '${r['password'] ?? ''}', big: true),
              _line('كود المطبخ (بخانة كود النادي)', '${r['joinCode'] ?? '111111'}',
                  big: true),
              SizedBox(height: 1.h),
              Text('انسخ كلمة السر هلأ — ما رح تظهر مرة تانية.',
                  style: TextStyle(color: Ax.orangeText, fontSize: 12.5.sp)),
              SizedBox(height: 2.h),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Ax.orange),
                icon: const Icon(Icons.copy_rounded),
                label: const Text('انسخ الرسالة للمطبخ'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(
                      text: 'أهلاً! حساب مطبخك على NEXUS جاهز:\n'
                          '1) نزّل تطبيق NEXUS\n'
                          '2) بخانة كود النادي اكتب: ${r['joinCode'] ?? '111111'}\n'
                          '3) الإيميل: ${r['email'] ?? ''}\n'
                          '4) كلمة السر المؤقتة: ${r['password'] ?? ''}\n'
                          'رح يطلب منك تغيّرها أول ما تدخل.'));
                  if (context.mounted) AppSnackbar.auto(context, 'انسخت ✅');
                },
              ),
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('تمام')),
            ],
          ],
        ),
      ),
    );
  }

  Widget _line(String k, String v, {bool big = false}) => Padding(
    padding: EdgeInsets.only(bottom: 1.h),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(k, style: TextStyle(fontSize: 12.sp, color: Ax.muted)),
      SelectableText(v,
          style: TextStyle(
            fontSize: big ? 20.sp : 14.sp,
            fontWeight: FontWeight.w900,
            letterSpacing: big ? 1.5 : 0,
            color: Ax.ink,
          )),
    ]),
  );
}
