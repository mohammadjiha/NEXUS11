import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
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

part 'sa_kitchen_screen/sa_order_card.dart';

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

  Future<void> _run(Future<void> Function() f, {String? ok}) async {
    try {
      await f();
      if (mounted) AppSnackbar.auto(context, ok ?? L.t('Done ✅', 'تم ✅'));
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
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
            ? Center(child: Text(L.t("The kitchen doesn't exist", 'المطبخ مش موجود')))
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
                'pending_setup' => L.t('Filling in details', 'بيعبّي بياناته'),
                'pending_review' => L.t('Waiting for your review', 'بانتظار مراجعتك'),
                'rejected' => L.t('Sent back for changes', 'رجعناه للتعديل'),
                _ => v.isActive ? L.t('Active', 'مفعّل') : L.t('Suspended', 'موقوف'),
              },
              L.t('Commission ${_money(v.commissionPercent)}%', 'عمولة ${_money(v.commissionPercent)}%'),
              if (v.ratingAvg != null)
                '⭐ ${v.ratingAvg!.toStringAsFixed(1)} (${v.ratingCount})',
            ].join(' · '),
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            child: Column(children: [
              Row(children: [
                SaHeroStat('${orders.length}', L.t('orders', 'طلب')),
                SizedBox(width: 2.w),
                SaHeroStat('$live', 'شغّال'),
                SizedBox(width: 2.w),
                SaHeroStat(_money(revenue), L.t('Sales JD', 'مبيعات د.أ')),
                SizedBox(width: 2.w),
                SaHeroStat(_money(due), L.t('Our commission', 'عمولتنا')),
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
      seg(0, L.t('Controls', 'التحكم')),
      SizedBox(width: 2.w),
      seg(1, L.t('Dishes ($dishes)', 'الأصناف ($dishes)')),
      SizedBox(width: 2.w),
      seg(2, L.t('Orders ($orders)', 'الطلبات ($orders)')),
    ]);
  }

  // ── Overview ─────────────────────────────────────────────────────────────

  List<Widget> _overview(MealVendor v) => [
    SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      sliver: SliverList.list(children: [
        if (v.status == 'pending_review') ...[
          SaSectionTitle(L.t('Activation request', 'طلب تفعيل')),
          SaCard(children: [
            SaTile(
              icon: Icons.fact_check_rounded,
              color: Ax.orangeText,
              title: L.t('The kitchen finished the wizard and sent it for review', 'المطبخ خلّص المعالج وبعته للمراجعة'),
              trailing: const Icon(Icons.chevron_left_rounded, color: Ax.muted),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SaKitchenReviewScreen(vendorId: v.id),
                ),
              ),
              subtitle: [
                if (v.openTime.isNotEmpty) L.t('Hours ${v.openTime}–${v.closeTime}', 'الدوام ${v.openTime}–${v.closeTime}'),
                if (v.prepMinutes > 0) L.t('Prep ${v.prepMinutes} min', 'تحضير ${v.prepMinutes} د'),
                if (v.maxOrdersPerDay > 0) L.t('Limit ${v.maxOrdersPerDay} orders/day', 'حد ${v.maxOrdersPerDay} طلب/يوم'),
                v.contractAcceptedAt != null ? L.t('Accepted the terms ✓', 'وافق على الشروط ✓') : L.t("Hasn't accepted the terms", 'ما وافق على الشروط'),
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
                    label: Text(L.t('Activate', 'تفعيل'),
                        style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900)),
                    onPressed: v.contractAcceptedAt == null
                        ? null
                        : () => _run(
                              () => _doc.update({
                                'status': 'active',
                                'isActive': true,
                                'activatedAt': FieldValue.serverTimestamp(),
                              }),
                              ok: L.t('Kitchen activated ✅ — it now shows in the market', 'انفعّل المطبخ ✅ — صار ظاهر بالسوق'),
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
                    ok: L.t('Sent back to the kitchen for changes', 'رجع للمطبخ للتعديل'),
                  ),
                  child: Text(L.t('Send back for changes', 'رجّعه للتعديل'),
                      style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
                ),
              ]),
            ),
          ]),
        ],
        SaSectionTitle(L.t('Controls', 'التحكم')),
        SaCard(children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.6.h),
            child: Row(children: [
              Expanded(
                child: Text(L.t('The kitchen is visible and taking orders', 'المطبخ ظاهر ويستقبل طلبات'),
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
            title: L.t('Commission rate', 'نسبة العمولة'),
            subtitle: L.t('${_money(v.commissionPercent)}% — applies to new orders', '${_money(v.commissionPercent)}% — بتنطبق على الطلبات الجديدة'),
            onTap: () => _editNumber(
                L.t('Commission rate (0–100)', 'نسبة العمولة (0–100)'), v.commissionPercent, 'commissionPercent',
                max: 100),
          ),
          SaTile(
            icon: Icons.shopping_bag_rounded,
            title: L.t('Minimum order amount', 'أقل مبلغ للطلب'),
            subtitle: L.t('${_money(v.minOrderAmount)} JD', '${_money(v.minOrderAmount)} د.أ'),
            onTap: () => _editNumber(
                L.t('Minimum order amount (JD)', 'أقل مبلغ للطلب (د.أ)'), v.minOrderAmount, 'minOrderAmount'),
          ),
          SaTile(
            icon: Icons.edit_rounded,
            title: L.t('Name, description, number and areas', 'الاسم والوصف والرقم والمناطق'),
            onTap: () => _editInfo(v),
          ),
        ]),
        SaSectionTitle(L.t('Contract', 'العقد')),
        SaCard(children: [
          SaTile(
            icon: Icons.event_repeat_rounded,
            title: L.t('Settlement cycle', 'دورة التسوية'),
            subtitle: cycleLabel(v.settlementCycle),
            onTap: () => _pick(L.t('Settlement cycle', 'دورة التسوية'), 'settlementCycle', v.settlementCycle,
                {'weekly': L.t('Weekly', 'أسبوعي'), 'biweekly': L.t('Every two weeks', 'كل أسبوعين'), 'monthly': L.t('Monthly', 'شهري')}),
          ),
          SaTile(
            icon: Icons.account_balance_rounded,
            title: L.t('Settlement method', 'طريقة التسوية'),
            subtitle: methodLabel(v.settlementMethod),
            onTap: () => _pick(L.t('Settlement method', 'طريقة التسوية'), 'settlementMethod', v.settlementMethod,
                {'cash': L.t('Cash', 'نقداً'), 'bank': L.t('Bank transfer', 'تحويل بنكي'), 'cliq': 'CliQ'}),
          ),
          SaTile(
            icon: Icons.gavel_rounded,
            title: L.t('Cancellation policy', 'سياسة الإلغاء'),
            subtitle: v.cancellationPolicy.isEmpty ? L.t('Default', 'الافتراضية') : v.cancellationPolicy,
            onTap: () => _editText(L.t('Cancellation policy', 'سياسة الإلغاء'), 'cancellationPolicy', v.cancellationPolicy),
          ),
          SaTile(
            icon: Icons.verified_rounded,
            color: v.contractAcceptedAt != null ? Ax.goodText : Ax.muted,
            title: v.contractAcceptedAt != null ? L.t('The kitchen accepted the terms', 'المطبخ وافق على الشروط') : L.t('Not accepted yet', 'لسا ما وافق'),
            subtitle: v.contractAcceptedAt == null
                ? null
                : '${v.contractAcceptedAt!.day}/${v.contractAcceptedAt!.month}/${v.contractAcceptedAt!.year}',
          ),
        ]),
        _SaKitchenFinance(vendorId: _vid),
        SaSectionTitle(L.t('Contact', 'تواصل')),
        SaCard(children: [
          SaTile(
            icon: Icons.phonelink_lock_rounded,
            color: v.ownerPhone.isEmpty ? Ax.warn : Ax.goodText,
            title: L.t('Sign-in number (SMS)', 'رقم الدخول (SMS)'),
            subtitle: v.ownerPhone.isEmpty
                ? L.t('Not linked — the kitchen signs in by email only', 'مش مربوط — المطبخ بيدخل بالإيميل بس')
                : '\u2066${v.ownerPhone}\u2069',
            onTap: () => _setLoginPhone(v),
          ),
          if (v.phone.isNotEmpty)
            SaTile(
              icon: Icons.call_rounded,
              color: Ax.goodText,
              title: L.t('Call the kitchen', 'اتصل بالمطبخ'),
              subtitle: '\u2066${v.phone}\u2069',
              onTap: () => _call(v.phone),
            ),
          SaTile(
            icon: Icons.copy_rounded,
            title: L.t('Copy the kitchen ID', 'انسخ معرّف المطبخ'),
            subtitle: _vid,
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: _vid));
              if (mounted) AppSnackbar.auto(context, L.t('Copied ✅', 'انسخ ✅'));
            },
          ),
        ]),
        SaSectionTitle(L.t('Danger zone', 'منطقة الخطر')),
        SaCard(children: [
          SaTile(
            icon: Icons.delete_forever_rounded,
            color: Ax.danger,
            title: L.t('Delete kitchen', 'حذف المطبخ'),
            subtitle: L.t('Blocks its sign-in and removes it from the market — old orders stay', 'بيوقف دخوله وبيشيله من السوق — طلباته القديمة بتضل'),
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
          ? SliverToBoxAdapter(
              child: Center(child: Text(L.t('No dishes yet', 'ما في أصناف لسا'))))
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
                                errorBuilder: (_, _, _) => SizedBox(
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
                              L.t("${_money(p.price)} JD · ${p.kind.labelFor(false)}${p.calories > 0 ? ' · ${p.calories} kcal' : ''}", '${_money(p.price)} د.أ · ${p.kind.labelFor(true)}'
                              '${p.calories > 0 ? ' · ${p.calories} سعرة' : ''}'),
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
          ? SliverToBoxAdapter(child: Center(child: Text(L.t('No orders yet', 'ما في طلبات لسا'))))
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
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Save', 'حفظ'))),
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
        title: Text(L.t('Kitchen sign-in number', 'رقم دخول المطبخ')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: c,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(hintText: '07XXXXXXXX'),
          ),
          SizedBox(height: 1.h),
          Text(L.t('The kitchen signs in with it by SMS code. It must not be linked to another account.', 'المطبخ بيدخل فيه برمز SMS. لازم يكون مش مربوط بحساب ثاني.'),
              style: TextStyle(fontSize: 13.sp, color: Ax.muted)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Link', 'اربط'))),
        ],
      ),
    );
    if (ok != true || c.text.trim().isEmpty) return;
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('setVendorLoginPhone')
          .call({'vendorId': v.id, 'phone': c.text.trim()});
      if (mounted) AppSnackbar.auto(context, L.t('Number linked ✅', 'انربط الرقم ✅'));
    } on FirebaseFunctionsException catch (e) {
      if (mounted) AppSnackbar.auto(context, e.message ?? e.code);
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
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
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Save', 'حفظ'))),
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
        title: Text(L.t('Kitchen details', 'بيانات المطبخ')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: n, decoration: InputDecoration(labelText: L.t('Name', 'الاسم'))),
            TextField(
                controller: d,
                maxLines: 2,
                decoration: InputDecoration(labelText: L.t('Description', 'الوصف'))),
            TextField(
                controller: p,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: L.t('Phone', 'الهاتف'))),
            TextField(
                controller: a,
                decoration: InputDecoration(
                    labelText: L.t('Areas', 'المناطق'), helperText: L.t('Separate with commas', 'افصل بينها بفاصلة'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Save', 'حفظ'))),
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
        title: Text(L.t('Delete kitchen', 'حذف المطبخ')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(L.t('Type the kitchen name «${v.name}» to confirm.', 'اكتب اسم المطبخ «${v.name}» للتأكيد.')),
          TextField(controller: c),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Delete', 'احذف'), style: const TextStyle(color: Ax.danger)),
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
      AppSnackbar.auto(context, L.t('Kitchen deleted', 'انحذف المطبخ'));
      Navigator.of(context).maybePop();
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      AppSnackbar.auto(
          context,
          e.code == 'failed-precondition'
              ? L.t("The name doesn't match — nothing was deleted", 'الاسم مش مطابق — ما انحذف شي')
              : L.t("Didn't work: ${e.message}", 'ما زبط: ${e.message}'));
    }
  }
}

// ── An order, as a card (used on the kitchen page and the disputes list) ────
