import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../meal_vendors/domain/models/meal_vendor_models.dart';
import '../../../meal_vendors/presentation/screens/vendor_setup_wizard.dart'
    show cycleLabel, methodLabel;
import '../../../meal_vendors/presentation/screens/vendor_storefront_screen.dart'
    show VendorStorefrontScreen;
import 'sa_ui.dart';

// ─────────────────────────────────────────────────────────────────────────────
// طلبات تفعيل المطابخ — for the Super Admin.
//
// A kitchen created by us stays hidden (pending_setup) until it finishes the
// 5-step wizard in the app and sends it (pending_review). Here: everything it
// submitted — profile, delivery, hours and capacity, the whole menu with
// macros and allergens, and the terms it accepted — with two decisions:
// «تفعيل» (status active + isActive) or «رجّعه للتعديل» with a note the
// kitchen reads in its wizard. The web panel's vendors page makes the same
// two writes.
// ─────────────────────────────────────────────────────────────────────────────

final _onboardingProvider = StreamProvider.autoDispose<List<MealVendor>>((ref) {
  return FirebaseFirestore.instance
      .collection('vendors')
      .where('status', whereIn: ['pending_review', 'pending_setup', 'rejected'])
      .snapshots()
      .map((q) => q.docs.map((d) => MealVendor.fromMap(d.id, d.data())).toList());
});

final _reviewVendorProvider = StreamProvider.autoDispose.family<MealVendor?, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('vendors')
      .doc(vid)
      .snapshots()
      .map((d) => d.exists ? MealVendor.fromMap(d.id, d.data()!) : null);
});

/// Every dish, visible or not — the review is about what the kitchen will
/// sell, drafts included.
final _allDishesProvider = StreamProvider.autoDispose.family<List<VendorProduct>, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('vendorProducts')
      .where('vendorId', isEqualTo: vid)
      .snapshots()
      .map((q) => q.docs.map((d) => VendorProduct.fromMap(d.id, d.data())).toList());
});

String _dayAr(int d) => {
      1: L.t('Monday', 'الاثنين'), 2: L.t('Tuesday', 'الثلاثاء'), 3: L.t('Wednesday', 'الأربعاء'), 4: L.t('Thursday', 'الخميس'), 5: L.t('Friday', 'الجمعة'), 6: L.t('Saturday', 'السبت'), 7: L.t('Sunday', 'الأحد'),
    }[d] ??
    '$d';

// ── The list ────────────────────────────────────────────────────────────────

class SaKitchenReviewListScreen extends ConsumerWidget {
  const SaKitchenReviewListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(_onboardingProvider).asData?.value ?? const [];
    final waiting = all.where((v) => v.status == 'pending_review').toList();
    final filling = all.where((v) => v.status != 'pending_review').toList();
    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        SaHero(
          title: L.t('Kitchen activation requests', 'طلبات تفعيل المطابخ'),
          subtitle: L.t('${waiting.length} waiting for you · ${filling.length} still filling in', '${waiting.length} بانتظارك · ${filling.length} لسا بيعبّوا'),
          trailing: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 4.h),
            children: [
              SaSectionTitle(L.t('Waiting for your review', 'بانتظار مراجعتك')),
              if (waiting.isEmpty)
                Container(
                  padding: EdgeInsets.all(4.w),
                  decoration: Ax.card,
                  child: Text(L.t('No requests right now ✅', 'ما في طلبات هلأ ✅'), style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
                )
              else
                SaCard(children: [
                  for (final v in waiting)
                    SaTile(
                      icon: Icons.fact_check_rounded,
                      color: Ax.orangeText,
                      title: v.name.isEmpty ? v.id : v.name,
                      subtitle: v.contractAcceptedAt != null ? L.t('Accepted the terms · tap to review', 'وافق على الشروط · اضغط للمراجعة') : L.t("Hasn't accepted the terms", 'ما وافق على الشروط'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => SaKitchenReviewScreen(vendorId: v.id)),
                      ),
                    ),
                ]),
              if (filling.isNotEmpty) ...[
                SaSectionTitle(L.t('Still filling in their details', 'لسا بيعبّوا بياناتهم')),
                SaCard(children: [
                  for (final v in filling)
                    SaTile(
                      icon: v.status == 'rejected' ? Icons.undo_rounded : Icons.hourglass_top_rounded,
                      color: Ax.muted,
                      title: v.name.isEmpty ? v.id : v.name,
                      subtitle: v.status == 'rejected' ? L.t('Sent back for changes', 'رجع للتعديل') : L.t('Filling in the wizard', 'بيعبّي المعالج'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => SaKitchenReviewScreen(vendorId: v.id)),
                      ),
                    ),
                ]),
              ],
            ],
          ),
        ),
      ]),
    );
  }
}

// ── One kitchen ─────────────────────────────────────────────────────────────

class SaKitchenReviewScreen extends ConsumerStatefulWidget {
  const SaKitchenReviewScreen({super.key, required this.vendorId});
  final String vendorId;

  @override
  ConsumerState<SaKitchenReviewScreen> createState() => _SaKitchenReviewScreenState();
}

class _SaKitchenReviewScreenState extends ConsumerState<SaKitchenReviewScreen> {
  bool _busy = false;

  DocumentReference<Map<String, dynamic>> get _doc =>
      FirebaseFirestore.instance.collection('vendors').doc(widget.vendorId);

  Future<void> _activate() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Activate the kitchen?', 'تفعيل المطبخ؟')),
        content: Text(L.t('It becomes visible to players and takes orders, and they get a notification.', 'رح يصير ظاهر للاعبين ويستقبل طلبات، وبيوصله إشعار.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Activate', 'فعّل'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _doc.update({
        'status': 'active',
        'isActive': true,
        'activatedAt': FieldValue.serverTimestamp(),
        'reviewNote': FieldValue.delete(),
      });
      if (!mounted) return;
      AppSnackbar.auto(context, L.t('Kitchen activated ✅ — it now shows in the market', 'انفعّل المطبخ ✅ — صار ظاهر بالسوق'));
      Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sendBack() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Send back for changes', 'رجّعه للتعديل')),
        content: TextField(
          controller: c,
          maxLines: 4,
          maxLength: 500,
          decoration: InputDecoration(hintText: L.t('What do they need to change? (shown to them in the app)', 'شو لازم يعدّل؟ (بتظهرله بالتطبيق)')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Send', 'ابعت'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _doc.update({
        'status': 'rejected',
        'reviewNote': c.text.trim(),
        'reviewedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      AppSnackbar.auto(context, L.t('Sent back to the kitchen for changes', 'رجع للمطبخ للتعديل'));
      Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(_reviewVendorProvider(widget.vendorId)).asData?.value;
    final dishes = ref.watch(_allDishesProvider(widget.vendorId)).asData?.value ?? const [];
    if (v == null) {
      return const Scaffold(
        backgroundColor: Ax.ground,
        body: Center(child: CircularProgressIndicator(color: Ax.orange)),
      );
    }
    final visible = dishes.where((d) => d.isActive).length;
    final canActivate = v.contractAcceptedAt != null && visible > 0;
    final accepted = v.contractAcceptedAt;

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        SaHero(
          title: v.name.isEmpty ? v.id : v.name,
          subtitle: switch (v.status) {
            'pending_review' => L.t('Waiting for your review', 'بانتظار مراجعتك'),
            'rejected' => L.t('Sent back for changes', 'رجع للتعديل'),
            'pending_setup' => L.t('Filling in the wizard', 'بيعبّي المعالج'),
            _ => v.isLive ? L.t('Active', 'مفعّل') : L.t('Suspended', 'موقوف'),
          },
          trailing: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          child: Row(children: [
            SaHeroStat('${dishes.length}', L.t('dishes', 'صنف')),
            SizedBox(width: 2.w),
            SaHeroStat('$visible', 'ظاهر'),
            SizedBox(width: 2.w),
            SaHeroStat('${v.commissionPercent.toStringAsFixed(0)}%', L.t('commission', 'عمولة')),
          ]),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 4.h),
            children: [
              if (v.coverUrl.isNotEmpty || v.logoUrl.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(children: [
                    if (v.coverUrl.isNotEmpty)
                      CachedNetworkImage(imageUrl: v.coverUrl, height: 18.h, width: double.infinity, fit: BoxFit.cover)
                    else
                      Container(height: 12.h, color: Ax.heroRaised),
                    if (v.logoUrl.isNotEmpty)
                      Positioned(
                        bottom: 10,
                        right: 10,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: CachedNetworkImage(imageUrl: v.logoUrl, width: 16.w, height: 16.w, fit: BoxFit.cover),
                        ),
                      ),
                  ]),
                ),
              if (v.status == 'rejected' && v.reviewNote.isNotEmpty) ...[
                SizedBox(height: 1.h),
                _note(L.t('Your last note: «${v.reviewNote}»', 'ملاحظتك الأخيرة: «${v.reviewNote}»')),
              ],
              SaSectionTitle(L.t('Kitchen', 'المطبخ')),
              SaCard(children: [
                _row(L.t('About', 'النبذة'), v.description.isEmpty ? '—' : v.description),
                _row(L.t('Number for players', 'رقم اللاعبين'), v.phone.isEmpty ? '—' : '\u2066${v.phone}\u2069'),
                _row(L.t('Sign-in number', 'رقم الدخول'), v.ownerPhone.isEmpty ? L.t('Not linked', 'مش مربوط') : '\u2066${v.ownerPhone}\u2069'),
                _row(L.t('Delivery', 'التوصيل'), v.deliveryEnabled ? L.t("Yes · ${v.areas.isEmpty ? '—' : v.areas.join(', ')}", 'نعم · ${v.areas.isEmpty ? '—' : v.areas.join('، ')}') : L.t('No', 'لا')),
                _row(L.t('Pickup', 'الاستلام'), v.pickupEnabled ? L.t('Yes · ${v.pickupAddress}', 'نعم · ${v.pickupAddress}') : L.t('No', 'لا')),
                _row(L.t('Minimum order', 'أقل طلب'), L.t('${v.minOrderAmount.toStringAsFixed(0)} JD', '${v.minOrderAmount.toStringAsFixed(0)} د.أ')),
              ]),
              SaSectionTitle(L.t('Hours and capacity', 'الدوام والطاقة')),
              SaCard(children: [
                _row(L.t('Days', 'الأيام'), v.openDays.isEmpty ? L.t('Every day', 'كل الأيام') : v.openDays.map(_dayAr).join(L.t(', ', '، '))),
                _row(L.t('Hours', 'الساعات'), '${v.openTime.isEmpty ? '—' : v.openTime} – ${v.closeTime.isEmpty ? '—' : v.closeTime}'),
                _row(L.t('Last order', 'آخر طلب'), v.cutoffTime.isEmpty ? L.t('Until closing', 'لحد السكّر') : v.cutoffTime),
                _row(L.t('Prep', 'التحضير'), L.t('${v.prepMinutes} min', '${v.prepMinutes} دقيقة')),
                _row(L.t('Max orders a day', 'أقصى طلبات باليوم'), v.maxOrdersPerDay == 0 ? L.t('No limit', 'بلا حد') : '${v.maxOrdersPerDay}'),
              ]),
              SaSectionTitle(L.t('Contract', 'العقد')),
              SaCard(children: [
                _row(L.t('Commission', 'العمولة'), '${v.commissionPercent.toStringAsFixed(0)}%'),
                _row(L.t('Settlement', 'التسوية'), '${cycleLabel(v.settlementCycle)} · ${methodLabel(v.settlementMethod)}'),
                _row(L.t('Cancellation', 'الإلغاء'), v.cancellationPolicy.isEmpty ? L.t('Default', 'الافتراضية') : v.cancellationPolicy),
                _row(L.t('Acceptance', 'الموافقة'), accepted == null ? L.t('❌ Not accepted', '❌ ما وافق') : '✅ ${accepted.day}/${accepted.month}/${accepted.year}'),
              ]),
              SaSectionTitle(L.t('Menu (${dishes.length})', 'القائمة (${dishes.length})')),
              if (dishes.isEmpty)
                _note(L.t('No dishes', 'ما في أصناف'))
              else
                SaCard(children: [for (final d in dishes) _dish(d)]),
              SizedBox(height: 1.6.h),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Ax.ink,
                  padding: EdgeInsets.symmetric(vertical: 1.5.h),
                  side: const BorderSide(color: Ax.line),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.visibility_rounded),
                label: Text(L.t('View their page as a player', 'شوف صفحته متل اللاعب'), style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800)),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => VendorStorefrontScreen(vendor: v)),
                ),
              ),
              if (v.status == 'pending_review' || v.status == 'rejected' || v.status == 'pending_setup') ...[
                SizedBox(height: 2.h),
                if (!canActivate)
                  _note(accepted == null
                      ? L.t("You can't activate it before they accept the terms.", 'ما بتقدر تفعّله قبل ما يوافق على الشروط.')
                      : L.t("You can't activate it until they have at least one visible dish.", 'ما بتقدر تفعّله قبل ما يكون عنده صنف واحد ظاهر على الأقل.')),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Ax.good,
                        padding: EdgeInsets.symmetric(vertical: 1.6.h),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.check_rounded),
                      label: Text(L.t('Activate', 'تفعيل'), style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900)),
                      onPressed: _busy || !canActivate ? null : _activate,
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Ax.danger,
                        padding: EdgeInsets.symmetric(vertical: 1.6.h),
                        side: const BorderSide(color: Ax.danger),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.undo_rounded),
                      label: Text(L.t('Send back for changes', 'رجّعه للتعديل'), style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800)),
                      onPressed: _busy ? null : _sendBack,
                    ),
                  ),
                ]),
              ],
            ],
          ),
        ),
      ]),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 30.w,
            child: Text(k, style: TextStyle(fontSize: 13.5.sp, color: Ax.muted, fontWeight: FontWeight.w700)),
          ),
          Expanded(
            child: Text(v, style: TextStyle(fontSize: 14.5.sp, color: Ax.ink, fontWeight: FontWeight.w800, height: 1.4)),
          ),
        ]),
      );

  Widget _dish(VendorProduct d) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(
                '${d.name}${d.portion.isEmpty ? '' : ' (${d.portion})'}',
                style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w900, color: Ax.ink),
              ),
            ),
            SaPill(
              d.isDraft
                  ? L.t('Draft', 'مسودة')
                  : d.needsReview
                      ? L.t('Waiting for confirmation', 'بانتظار تأكيد')
                      : (d.isActive ? L.t('Visible', 'ظاهر') : L.t('Hidden', 'مخفي')),
              color: d.isActive ? Ax.goodText : Ax.muted,
            ),
          ]),
          Text(
            L.t('${d.price.toStringAsFixed(2)} JD · ${d.calories} kcal · P ${d.protein.toStringAsFixed(0)} / C ${d.carbs.toStringAsFixed(0)} / F ${d.fat.toStringAsFixed(0)}', '${d.price.toStringAsFixed(2)} د.أ · ${d.calories} سعرة · ب ${d.protein.toStringAsFixed(0)} / ك ${d.carbs.toStringAsFixed(0)} / د ${d.fat.toStringAsFixed(0)}'),
            style: TextStyle(fontSize: 13.sp, color: Ax.muted),
          ),
          if (d.allergens.isNotEmpty)
            Text(L.t("Allergens: ${d.allergens.join(', ')}", 'حساسية: ${d.allergens.join('، ')}'),
                style: TextStyle(fontSize: 13.sp, color: Ax.warn, fontWeight: FontWeight.w800)),
        ]),
      );

  Widget _note(String t) => Container(
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(color: Ax.orangeBg, borderRadius: BorderRadius.circular(12)),
        child: Text(t, style: TextStyle(fontSize: 13.5.sp, color: Ax.orangeText, fontWeight: FontWeight.w800)),
      );
}
