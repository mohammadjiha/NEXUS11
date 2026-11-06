import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../meal_vendors/domain/models/meal_vendor_models.dart';
import '../../../meal_vendors/presentation/screens/vendor_menu_screen.dart'
    show vendorMenuProvider;
import '../../../meal_vendors/presentation/screens/vendor_setup_wizard.dart'
    show cycleLabel, methodLabel;
import '../../../meal_vendors/presentation/widgets/vendor_finance.dart';
import 'sa_kitchen_review_screen.dart';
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
  MealOrderStatus.ready => Ax.goodText,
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

    return Column(children: [
SaHero(
            title: v.name.isEmpty ? '—' : v.name,
            subtitle: [
              switch (v.status) {
                'pending_setup' => 'بيعبّي بياناته',
                'pending_review' => 'بانتظار مراجعتك',
                'rejected' => 'رجعناه للتعديل',
                _ => v.isActive ? 'مفعّل' : 'موقوف',
              },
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
Expanded(child: CustomScrollView(
      slivers: [
        ...switch (_tab) {
          1 => _dishes(dishes),
          2 => _orders(orders),
          _ => _overview(v),
        },
        SliverToBoxAdapter(child: SizedBox(height: 6.h)),
      ],
    )),
]);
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
                  fontSize: 14.sp)),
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
        if (v.status == 'pending_review') ...[
          const SaSectionTitle('طلب تفعيل'),
          SaCard(children: [
            SaTile(
              icon: Icons.fact_check_rounded,
              color: Ax.orangeText,
              title: 'المطبخ خلّص المعالج وبعته للمراجعة',
              trailing: const Icon(Icons.chevron_left_rounded, color: Ax.muted),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SaKitchenReviewScreen(vendorId: v.id),
                ),
              ),
              subtitle: [
                if (v.openTime.isNotEmpty) 'الدوام ${v.openTime}–${v.closeTime}',
                if (v.prepMinutes > 0) 'تحضير ${v.prepMinutes} د',
                if (v.maxOrdersPerDay > 0) 'حد ${v.maxOrdersPerDay} طلب/يوم',
                v.contractAcceptedAt != null ? 'وافق على الشروط ✓' : 'ما وافق على الشروط',
              ].join(' · '),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(3.5.w, 0.6.h, 3.5.w, 1.4.h),
              child: Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Ax.good,
                      padding: EdgeInsets.symmetric(vertical: 1.4.h),
                    ),
                    icon: const Icon(Icons.check_rounded),
                    label: Text('تفعيل',
                        style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900)),
                    onPressed: v.contractAcceptedAt == null
                        ? null
                        : () => _run(
                              () => _doc.update({
                                'status': 'active',
                                'isActive': true,
                                'activatedAt': FieldValue.serverTimestamp(),
                              }),
                              ok: 'انفعّل المطبخ ✅ — صار ظاهر بالسوق',
                            ),
                  ),
                ),
                SizedBox(width: 3.w),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Ax.danger,
                    padding: EdgeInsets.symmetric(vertical: 1.4.h, horizontal: 4.w),
                  ),
                  onPressed: () => _run(
                    () => _doc.update({'status': 'rejected'}),
                    ok: 'رجع للمطبخ للتعديل',
                  ),
                  child: Text('رجّعه للتعديل',
                      style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
                ),
              ]),
            ),
          ]),
        ],
        const SaSectionTitle('التحكم'),
        SaCard(children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.6.h),
            child: Row(children: [
              Expanded(
                child: Text('المطبخ ظاهر ويستقبل طلبات',
                    style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.ink)),
              ),
              SaSwitch(
                value: v.isActive,
                onChanged: (x) => _run(() => _doc.update({
                      'isActive': x,
                      if (x && v.status != 'active' && v.status.isNotEmpty)
                        'status': 'active',
                    })),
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
        const SaSectionTitle('العقد'),
        SaCard(children: [
          SaTile(
            icon: Icons.event_repeat_rounded,
            title: 'دورة التسوية',
            subtitle: cycleLabel(v.settlementCycle),
            onTap: () => _pick('دورة التسوية', 'settlementCycle', v.settlementCycle,
                const {'weekly': 'أسبوعي', 'biweekly': 'كل أسبوعين', 'monthly': 'شهري'}),
          ),
          SaTile(
            icon: Icons.account_balance_rounded,
            title: 'طريقة التسوية',
            subtitle: methodLabel(v.settlementMethod),
            onTap: () => _pick('طريقة التسوية', 'settlementMethod', v.settlementMethod,
                const {'cash': 'نقداً', 'bank': 'تحويل بنكي', 'cliq': 'CliQ'}),
          ),
          SaTile(
            icon: Icons.gavel_rounded,
            title: 'سياسة الإلغاء',
            subtitle: v.cancellationPolicy.isEmpty ? 'الافتراضية' : v.cancellationPolicy,
            onTap: () => _editText('سياسة الإلغاء', 'cancellationPolicy', v.cancellationPolicy),
          ),
          SaTile(
            icon: Icons.verified_rounded,
            color: v.contractAcceptedAt != null ? Ax.goodText : Ax.muted,
            title: v.contractAcceptedAt != null ? 'المطبخ وافق على الشروط' : 'لسا ما وافق',
            subtitle: v.contractAcceptedAt == null
                ? null
                : '${v.contractAcceptedAt!.day}/${v.contractAcceptedAt!.month}/${v.contractAcceptedAt!.year}',
          ),
        ]),
        _SaKitchenFinance(vendorId: _vid),
        const SaSectionTitle('تواصل'),
        SaCard(children: [
          SaTile(
            icon: Icons.phonelink_lock_rounded,
            color: v.ownerPhone.isEmpty ? Ax.warn : Ax.goodText,
            title: 'رقم الدخول (SMS)',
            subtitle: v.ownerPhone.isEmpty
                ? 'مش مربوط — المطبخ بيدخل بالإيميل بس'
                : '\u2066${v.ownerPhone}\u2069',
            onTap: () => _setLoginPhone(v),
          ),
          if (v.phone.isNotEmpty)
            SaTile(
              icon: Icons.call_rounded,
              color: Ax.goodText,
              title: 'اتصل بالمطبخ',
              subtitle: '\u2066${v.phone}\u2069',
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
                            : Image(image: netImage(p.images.first, cacheWidth: decodePxNoContext(13.w)),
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
                                    fontSize: 15.sp,
                                    fontWeight: FontWeight.w800,
                                    color: Ax.ink)),
                            Text(
                              '${_money(p.price)} د.أ · ${p.kind.labelFor(true)}'
                              '${p.calories > 0 ? ' · ${p.calories} سعرة' : ''}',
                              style: TextStyle(fontSize: 13.5.sp, color: Ax.muted),
                            ),
                          ],
                        ),
                      ),
                      SaSwitch(
                        value: p.isActive,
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

  Future<void> _setLoginPhone(MealVendor v) async {
    final c = TextEditingController(text: v.ownerPhone.isNotEmpty ? v.ownerPhone : v.phone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('رقم دخول المطبخ'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: c,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(hintText: '07XXXXXXXX'),
          ),
          SizedBox(height: 1.h),
          Text('المطبخ بيدخل فيه برمز SMS. لازم يكون مش مربوط بحساب ثاني.',
              style: TextStyle(fontSize: 13.sp, color: Ax.muted)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('اربط')),
        ],
      ),
    );
    if (ok != true || c.text.trim().isEmpty) return;
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('setVendorLoginPhone')
          .call({'vendorId': v.id, 'phone': c.text.trim()});
      if (mounted) AppSnackbar.auto(context, 'انربط الرقم ✅');
    } on FirebaseFunctionsException catch (e) {
      if (mounted) AppSnackbar.auto(context, e.message ?? e.code);
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, 'ما زبط: $e');
    }
  }

  Future<void> _pick(String title, String field, String current, Map<String, String> options) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Text(title,
                style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
          ),
          for (final e in options.entries)
            ListTile(
              title: Text(e.value, style: TextStyle(fontSize: 15.sp, color: Ax.ink)),
              trailing: e.key == current
                  ? const Icon(Icons.check_rounded, color: Ax.orange)
                  : null,
              onTap: () => Navigator.pop(ctx, e.key),
            ),
        ]),
      ),
    );
    if (picked == null || picked == current) return;
    await _run(() => _doc.update({field: picked}));
  }

  Future<void> _editText(String label, String field, String current) async {
    final c = TextEditingController(text: current);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: TextField(controller: c, maxLines: 5, maxLength: 1000),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => _doc.update({field: c.text.trim()}));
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
                      fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink),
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
              style: TextStyle(fontSize: 14.sp, color: Ax.inkSoft),
            ),
            Text(
              [
                _when(o.createdAt),
                if (o.address.isNotEmpty) o.address,
              ].join(' · '),
              style: TextStyle(fontSize: 13.5.sp, color: Ax.muted),
            ),
            if (o.allergies.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: 0.4.h),
                child: Text('حساسية: ${o.allergies}',
                    style: TextStyle(fontSize: 13.5.sp, color: Ax.danger)),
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
                    style: TextStyle(fontSize: 14.sp, color: Ax.ink)),
              ),
            if (o.rating > 0)
              Padding(
                padding: EdgeInsets.only(top: 0.4.h),
                child: Text(
                  '${'★' * o.rating}${o.ratingComment.isNotEmpty ? ' — ${o.ratingComment}' : ''}',
                  style: TextStyle(fontSize: 13.5.sp, color: Ax.orangeText),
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
      body: Column(children: [
SaHero(
            title: 'بلاغات الطلبات',
            subtitle: '${list.length} طلب اللاعب بيقول ما وصل',
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
Expanded(child: CustomScrollView(slivers: [
        if (async.isLoading)
          const SliverFillRemaining(
              child: SkeletonListPage())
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
      ])),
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
  final _loginPhone = TextEditingController();
  final _phone = TextEditingController();
  final _policy = TextEditingController();
  String _cycle = 'weekly';
  String _method = 'cash';
  final _desc = TextEditingController();
  final _areas = TextEditingController();
  final _comm = TextEditingController(text: '10');
  final _min = TextEditingController(text: '0');
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _result;

  Future<void> _create() async {
    if (_name.text.trim().isEmpty ||
        (_loginPhone.text.trim().isEmpty && _email.text.trim().isEmpty)) {
      setState(() => _error = 'الاسم ورقم الدخول مطلوبين');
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
            'loginPhone': _loginPhone.text.trim(),
            'email': _email.text.trim(),
            'settlementCycle': _cycle,
            'settlementMethod': _method,
            'cancellationPolicy': _policy.text.trim(),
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
                  controller: _loginPhone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                      labelText: 'رقم دخول المطبخ *',
                      helperText: 'بيدخل فيه برمز SMS — لازم يكون مش مستعمل بحساب تاني')),
              TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                      labelText: 'إيميل (اختياري)',
                      helperText: 'بس إذا بدك دخول بإيميل وكلمة سر كمان')),
              TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'رقم المطبخ للاعبين')),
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
              SizedBox(height: 1.6.h),
              Text('شروط العقد',
                  style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
              SizedBox(height: 0.6.h),
              Wrap(spacing: 2.w, children: [
                for (final e in const {'weekly': 'أسبوعي', 'biweekly': 'كل أسبوعين', 'monthly': 'شهري'}.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _cycle == e.key,
                    selectedColor: Ax.orangeBg,
                    onSelected: (_) => setState(() => _cycle = e.key),
                  ),
              ]),
              Wrap(spacing: 2.w, children: [
                for (final e in const {'cash': 'نقداً', 'bank': 'تحويل بنكي', 'cliq': 'CliQ'}.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _method == e.key,
                    selectedColor: Ax.orangeBg,
                    onSelected: (_) => setState(() => _method = e.key),
                  ),
              ]),
              TextField(
                  controller: _policy,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'سياسة الإلغاء (اختياري)',
                      hintText: 'الطلب بينلغى قبل ما يقبله المطبخ…')),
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
              if ('${r['loginPhone'] ?? ''}'.isNotEmpty)
                _line('رقم الدخول', '\u2066${r['loginPhone']}\u2069', big: true),
              if ('${r['email'] ?? ''}'.isNotEmpty) _line('الإيميل', '${r['email']}'),
              if ('${r['password'] ?? ''}'.isNotEmpty)
                _line('كلمة السر المؤقتة', '${r['password']}', big: true),
              _line('كود المطبخ (بخانة كود النادي)', '${r['joinCode'] ?? '111111'}',
                  big: true),
              SizedBox(height: 1.h),
              Text('المطبخ مخفي عن اللاعبين لحد ما يخلّص المعالج وتفعّله إنت.',
                  style: TextStyle(color: Ax.orangeText, fontSize: 14.sp)),
              SizedBox(height: 2.h),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Ax.orange),
                icon: const Icon(Icons.copy_rounded),
                label: const Text('انسخ الرسالة للمطبخ'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(
                      text: '${r['loginPhone'] ?? ''}'.isNotEmpty
                          ? 'أهلاً! حساب مطبخك على NEXUS جاهز:\n'
                              '1) نزّل تطبيق NEXUS\n'
                              '2) بخانة كود النادي اكتب: ${r['joinCode'] ?? '111111'}\n'
                              '3) اكتب رقمك ${r['loginPhone']} ورح يوصلك رمز SMS\n'
                              '4) عبّي بيانات المطبخ والقائمة ووافق على الشروط وابعتها للمراجعة\n'
                              'أول ما نفعّلها بتصير ظاهر للاعبين.'
                          : 'أهلاً! حساب مطبخك على NEXUS جاهز:\n'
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
      Text(k, style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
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

// ── Money with one kitchen ───────────────────────────────────────────────────
//
// Players pay the kitchen in cash, so the kitchen owes NEXUS the commission
// frozen on each delivered order. «سجّل تسوية» records what it paid; the
// kitchen sees the same list in its own «المالية» tab (read-only there).

class _SaKitchenFinance extends ConsumerWidget {
  const _SaKitchenFinance({required this.vendorId});
  final String vendorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(vendorDeliveredOrdersProvider(vendorId)).asData?.value ?? const [];
    final settlements = ref.watch(vendorSettlementsProvider(vendorId)).asData?.value ?? const [];
    final month = vendorTotals(orders.where((o) => inFinancePeriod(o, FinancePeriod.month)));
    final life = vendorTotals(orders);
    final settled = settlements.fold<double>(0, (s, e) => s + e.amount);
    final owed = life.commission - settled;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SaSectionTitle('المالية'),
      SaCard(children: [
        SaTile(
          icon: Icons.calendar_month_rounded,
          title: 'هالشهر: ${month.orders} طلب · ${vendorMoney(month.gross)} د.أ',
          subtitle: 'عمولتنا ${vendorMoney(month.commission)} د.أ · صافي المطبخ ${vendorMoney(month.gross - month.commission)} د.أ',
        ),
        SaTile(
          icon: Icons.account_balance_wallet_rounded,
          color: owed > 0.004 ? Ax.orangeText : Ax.goodText,
          title: owed >= 0
              ? 'مستحق لـ NEXUS: ${vendorMoney(owed)} د.أ'
              : 'مستحق للمطبخ: ${vendorMoney(-owed)} د.أ',
          subtitle: 'عمولة كل الوقت ${vendorMoney(life.commission)} · انسوّى ${vendorMoney(settled)}',
        ),
        SaTile(
          icon: Icons.add_card_rounded,
          color: Ax.orangeText,
          title: 'سجّل تسوية',
          subtitle: 'مبلغ استلمناه من المطبخ',
          onTap: () => _record(context, owed > 0 ? owed : 0),
        ),
        for (final s in settlements.take(6))
          SaTile(
            icon: Icons.receipt_rounded,
            title: '${vendorMoney(s.amount)} د.أ · ${methodLabel(s.method)}',
            subtitle: [
              if (s.periodFrom.isNotEmpty) '${s.periodFrom} → ${s.periodTo}',
              if (s.note.isNotEmpty) s.note,
            ].join(' · '),
          ),
      ]),
    ]);
  }

  Future<void> _record(BuildContext context, double suggested) async {
    final amount = TextEditingController(text: suggested > 0 ? suggested.toStringAsFixed(2) : '');
    final note = TextEditingController();
    var method = 'cash';
    final now = DateTime.now();
    String key(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('سجّل تسوية'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'المبلغ (د.أ)'),
            ),
            SizedBox(height: 1.h),
            Wrap(spacing: 2.w, children: [
              for (final e in const {'cash': 'نقداً', 'bank': 'بنك', 'cliq': 'CliQ'}.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: method == e.key,
                  selectedColor: Ax.orangeBg,
                  onSelected: (_) => setLocal(() => method = e.key),
                ),
            ]),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظة')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    final n = double.tryParse(amount.text.trim());
    if (ok != true || n == null || n <= 0) return;
    try {
      await FirebaseFirestore.instance.collection('vendorSettlements').add({
        'vendorId': vendorId,
        'amount': n,
        'method': method,
        'note': note.text.trim(),
        'periodFrom': key(DateTime(now.year, now.month)),
        'periodTo': key(now),
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (context.mounted) AppSnackbar.auto(context, 'انسجّلت ✅');
    } catch (e) {
      if (context.mounted) AppSnackbar.auto(context, 'ما زبط: $e');
    }
  }
}
