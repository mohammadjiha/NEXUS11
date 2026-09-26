import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../user/models/user_model.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/vendor_avatar.dart';
import 'meal_detail_screen.dart';
import 'vendor_storefront_screen.dart';

/// Prepared meals, ranked against the player's own calorie target.
///
/// WHY THIS IS NOT A FOOD-DELIVERY LIST
/// ────────────────────────────────────
/// A kitchen anywhere can list meals. The only reason to order one from
/// inside a gym app is that the app knows what the player is supposed to eat —
/// a coach wrote it down, in calories, this week.
///
/// So the menu is not sorted by price or by newest. It is sorted by how close
/// each listing lands to that number, and every card says how close in words
/// the player does not have to do arithmetic on. Remove that and this is a
/// worse Talabat with fewer restaurants.
///
/// WHAT THE PLAYER GIVES UP BY ORDERING
/// ────────────────────────────────────
/// Their name, phone and address reach the kitchen — nothing else, and the
/// sheet says so before they confirm rather than in a policy nobody opens. It
/// is a real disclosure: the kitchen is a company outside the gym, and a
/// member should know that before their home address travels to one.
///
/// TWO WAYS IN, AND WHY BOTH
/// ─────────────────────────
/// The kitchens tab is what anyone expects from something that sells food:
/// pick a place, then look at its menu. It opens first because that is the
/// familiar move.
///
/// The second tab is the one that cannot be copied. Every kitchen could put
/// its menu on any delivery app tomorrow; none of them know what this player's
/// coach wrote down this week. Folding that into "browse by kitchen" would
/// have quietly deleted the only reason to order from here — so it keeps its
/// own tab, ranked across every kitchen at once.
class MealMarketScreen extends ConsumerStatefulWidget {
  const MealMarketScreen({super.key});

  @override
  ConsumerState<MealMarketScreen> createState() => _MealMarketScreenState();
}

class _MealMarketScreenState extends ConsumerState<MealMarketScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        title: Text(
          L.t('Prepared meals', 'وجبات جاهزة'),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w900,
            color: NexusPalette.ink,
            letterSpacing: -0.5,
          ),
        ),
        actions: [
          // The only way into order history that does not depend on a
          // notification arriving. A player who dismissed the push, or is on
          // a device where notifications are off, still has to be able to
          // confirm a delivery — otherwise their answer is decided for them
          // by the 24-hour timeout every time.
          IconButton(
            tooltip: L.t('My orders', 'طلباتي'),
            onPressed: () => context.push('/my_meal_orders'),
            icon: Icon(
              Icons.receipt_long_rounded,
              size: 20.sp,
              color: NexusPalette.ink,
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(5.h),
          child: Row(
            children: [
              _tabButton(0, L.t('Kitchens', 'المطابخ')),
              _tabButton(1, L.t('Fits your plan', 'يناسب خطتك')),
            ],
          ),
        ),
      ),
      body: _tab == 0 ? _kitchensTab() : _rankedTab(),
    );
  }

  Widget _tabButton(int index, String label) {
    final on = _tab == index;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _tab = index),
        child: Container(
          padding: EdgeInsets.only(bottom: 1.2.h),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: on ? NexusPalette.brand : NexusPalette.line,
                width: on ? 2.5 : 1,
              ),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.5.sp,
              fontWeight: FontWeight.w800,
              // The unselected side is a choice, not a caption — the same
              // contrast rule the community tabs settled on. Caption grey at
              // 2.3:1 reads as disabled.
              color: on ? NexusPalette.ink : const Color(0xFF3A3A3C),
            ),
          ),
        ),
      ),
    );
  }

  // ── Tab 1: kitchens ─────────────────────────────────────────────────────

  Widget _kitchensTab() {
    final kitchens = ref.watch(_kitchensProvider);
    return kitchens.when(
      loading: () => const SkeletonListPage(count: 4),
      error: (_, _) => _empty(
        Icons.error_outline_rounded,
        L.t('Could not load kitchens', 'تعذّر تحميل المطابخ'),
      ),
      data: (list) {
        if (list.isEmpty) {
          return _empty(
            Icons.storefront_outlined,
            L.t(
              'No kitchens are delivering yet',
              'ما في مطابخ بتوصّل لحد الآن',
            ),
          );
        }
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 10.h),
          itemCount: list.length,
          itemBuilder: (_, i) => _kitchenCard(list[i]),
        );
      },
    );
  }

  Widget _kitchenCard(_KitchenRow k) {
    final v = k.vendor;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VendorStorefrontScreen(vendor: v),
        ),
      ),
      child: Container(
        margin: EdgeInsets.only(bottom: 1.8.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: NexusPalette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 14.h,
              width: double.infinity,
              child: v.coverUrl.trim().isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: v.coverUrl,
                      fit: BoxFit.cover,
                      placeholder: (_, _) => _coverTint(v.id),
                      errorWidget: (_, _, _) => _coverTint(v.id),
                    )
                  : _coverTint(v.id),
            ),
            Padding(
              padding: EdgeInsets.all(4.w),
              child: Row(
                children: [
                  VendorAvatar(
                    name: v.name,
                    vendorId: v.id,
                    logoUrl: v.logoUrl,
                    size: 13.w,
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          v.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16.5.sp,
                            fontWeight: FontWeight.w900,
                            color: NexusPalette.ink,
                            letterSpacing: -0.4,
                          ),
                        ),
                        if (v.description.trim().isNotEmpty) ...[
                          SizedBox(height: 0.2.h),
                          Text(
                            v.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5.sp,
                              color: NexusPalette.muted,
                            ),
                          ),
                        ],
                        SizedBox(height: 0.6.h),
                        // Counts, not adjectives. "12 items · from 4 JD" is
                        // what decides whether a kitchen is worth opening;
                        // "great food" is what every kitchen would write.
                        //
                        // The rating joins the same line rather than getting
                        // its own row, and it is ABSENT — not zero, not "no
                        // rating yet" — for a kitchen nobody has rated. A new
                        // kitchen should not be made to wear a blank score
                        // that reads as a bad one.
                        Text(
                          [
                            if (v.ratingAvg != null)
                              '★ ${v.ratingAvg!.toStringAsFixed(1)} (${v.ratingCount})',
                            L.t('${k.itemCount} items', '${k.itemCount} صنف'),
                            if (k.cheapest > 0)
                              L.t(
                                'from ${_money(k.cheapest)} JD',
                                'من ${_money(k.cheapest)} د.أ',
                              ),
                            if (v.areas.isNotEmpty) v.areas.first,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w700,
                            color: NexusPalette.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 15.sp,
                    color: NexusPalette.brand,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _coverTint(String vendorId) => Container(
    color: VendorAvatar.colourFor(vendorId).withValues(alpha: 0.85),
    alignment: Alignment.center,
    child: Icon(
      Icons.restaurant_menu_rounded,
      size: 26.sp,
      color: Colors.white.withValues(alpha: 0.35),
    ),
  );

  static String _money(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

  // ── Tab 2: ranked against the plan ──────────────────────────────────────

  Widget _rankedTab() {
    final target = ref.watch(mealCalorieTargetProvider);
    final menu = ref.watch(_marketProvider);
    return menu.when(
      loading: () => const SkeletonListPage(count: 5),
      error: (_, _) => _empty(
        Icons.error_outline_rounded,
        L.t('Could not load the menu', 'تعذّر تحميل القائمة'),
      ),
      data: (rows) {
        if (rows.isEmpty) {
          return _empty(
            Icons.storefront_outlined,
            L.t(
              'No kitchens are delivering yet',
              'ما في مطابخ بتوصّل لحد الآن',
            ),
          );
        }
        final kcal = target.asData?.value ?? 0;
        final sorted = [...rows];
        if (kcal > 0) {
          sorted.sort(
            (a, b) => b.product
                .matchScore(kcal)
                .compareTo(a.product.matchScore(kcal)),
          );
        }
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 10.h),
          itemCount: sorted.length + (kcal > 0 ? 1 : 0),
          itemBuilder: (_, i) {
            if (kcal > 0 && i == 0) return _targetBanner(kcal);
            final row = sorted[i - (kcal > 0 ? 1 : 0)];
            return _card(context, row, kcal);
          },
        );
      },
    );
  }

  Widget _targetBanner(int kcal) => Container(
    margin: EdgeInsets.only(bottom: 2.h),
    padding: EdgeInsets.all(4.w),
    decoration: BoxDecoration(
      color: NexusPalette.brand.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(3.w),
    ),
    child: Row(
      children: [
        Icon(Icons.flag_rounded, size: 18.sp, color: NexusPalette.brand),
        SizedBox(width: 3.w),
        Expanded(
          child: Text(
            L.t(
              'Sorted against your plan — $kcal kcal a day',
              'مرتّبة حسب خطّتك — $kcal سعرة باليوم',
            ),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w700,
              color: NexusPalette.ink,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _card(BuildContext context, _MarketRow row, int kcal) {
    final p = row.product;
    final score = kcal > 0 ? p.matchScore(kcal) : 0.0;
    final diff = kcal > 0 ? p.calories - kcal : 0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // The card opens the detail screen, not the order sheet. Ordering used
      // to be one tap from a list row carrying four facts — no macros beyond
      // protein, no ingredients, no allergens, and nothing at all about the
      // company the player was about to give their home address to. The sheet
      // is still one tap away, from a screen that has answered those first.
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MealDetailScreen(
            product: p,
            vendor: row.vendor,
            targetCalories: kcal,
            // Pop the detail first, so backing out of the sheet does not
            // leave the player staring at the page they just ordered from
            // with no sign anything happened.
            onOrder: (options, note) {
              Navigator.of(context).pop();
              MealOrderSheet.showFor(
                context,
                product: row.product,
                vendor: row.vendor,
                options: options,
                note: note,
              );
            },
          ),
        ),
      ),
      child: Container(
        margin: EdgeInsets.only(bottom: 1.6.h),
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: NexusPalette.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: NexusPalette.ink,
                    ),
                  ),
                ),
                Text(
                  '${p.price.toStringAsFixed(0)} ${L.t('JD', 'د.أ')}',
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: NexusPalette.brand,
                  ),
                ),
              ],
            ),
            SizedBox(height: 0.6.h),
            // The kitchen, with its mark. A name in grey text made every row
            // look like it came from the same place; a logo is the fastest
            // way to tell two kitchens apart while scrolling.
            Row(
              children: [
                VendorAvatar(
                  name: row.vendorName,
                  vendorId: row.vendor.id,
                  logoUrl: row.vendor.logoUrl,
                  size: 6.w,
                  radiusFactor: 0.3,
                ),
                SizedBox(width: 2.w),
                Expanded(
                  child: Text(
                    '${row.vendorName} · ${p.kind.labelFor(L.isAr)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      color: NexusPalette.muted,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.2.h),
            Row(
              children: [
                _chip('${p.calories}', L.t('kcal', 'سعرة'), NexusPalette.brand),
                SizedBox(width: 2.w),
                _chip(
                  '${p.protein.toStringAsFixed(0)}g',
                  L.t('protein', 'بروتين'),
                  NexusPalette.protein,
                ),
              ],
            ),
            if (kcal > 0) ...[
              SizedBox(height: 1.2.h),
              // Said in words, not as a percentage. "92% match" means nothing
              // to somebody holding a plan; "180 kcal over" is actionable.
              Row(
                children: [
                  Icon(
                    score >= 0.9
                        ? Icons.check_circle_rounded
                        : Icons.info_outline_rounded,
                    size: 15.sp,
                    color: score >= 0.9
                        ? NexusPalette.good
                        : NexusPalette.muted,
                  ),
                  SizedBox(width: 1.5.w),
                  Text(
                    diff.abs() <= 50
                        ? L.t('Matches your plan', 'مطابقة لخطّتك')
                        : diff > 0
                        ? L.t(
                            '$diff kcal over your plan',
                            'أعلى من خطّتك بـ$diff سعرة',
                          )
                        : L.t(
                            '${-diff} kcal under your plan',
                            'أقل من خطّتك بـ${-diff} سعرة',
                          ),
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w600,
                      color: score >= 0.9
                          ? NexusPalette.good
                          : NexusPalette.muted,
                    ),
                  ),
                ],
              ),
            ],
            if (p.allergens.isNotEmpty) ...[
              SizedBox(height: 1.h),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 15.sp,
                    color: NexusPalette.bad,
                  ),
                  SizedBox(width: 1.5.w),
                  Expanded(
                    child: Text(
                      p.allergens.join('، '),
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        color: NexusPalette.bad,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chip(String v, String label, Color c) => Container(
    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.6.h),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(2.4.w),
    ),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: v,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w900,
              color: c,
            ),
          ),
          TextSpan(
            text: ' $label',
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
              color: c.withValues(alpha: 0.75),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _empty(IconData icon, String text) => Center(
    child: Padding(
      padding: EdgeInsets.all(8.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 30.sp, color: NexusPalette.line),
          SizedBox(height: 1.5.h),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15.sp, color: NexusPalette.muted),
          ),
        ],
      ),
    ),
  );
}

// ── Order sheet ─────────────────────────────────────────────────────────────

/// WHY THIS TAKES TWO MODELS AND NOT A _MarketRow
/// ──────────────────────────────────────────────
/// It used to take the row, which put a library-private type in a public
/// widget's API — the analyzer's `library_private_types_in_public_api`, and a
/// fair complaint: a caller outside this file could see the class and could
/// not name its argument. _MarketRow exists to pair a listing with its kitchen
/// for the LIST; the sheet only ever wanted the two halves.
class MealOrderSheet extends ConsumerStatefulWidget {
  const MealOrderSheet({
    super.key,
    required this.product,
    required this.vendor,
    this.options = const [],
    this.itemNote = '',
  });

  final VendorProduct product;
  final MealVendor vendor;

  /// Chosen on the detail screen, carried through so the sheet prices and the
  /// order records exactly what the player ticked.
  final List<ProductOption> options;

  /// "No onions" — about this dish, not about the order. Kept separate from
  /// the delivery note below, which is about finding the door.
  final String itemNote;

  /// Opens the sheet from anywhere — the market list, the kitchen's page, or
  /// the detail screen. One entry point, so the commission maths and the
  /// disclosure about what the kitchen receives are never reimplemented by a
  /// second caller.
  ///
  /// There was a second entry taking a _MarketRow, kept "for compatibility"
  /// with the one call site inside this file. It put a library-private type
  /// on a public class — the analyzer's last remaining complaint — in
  /// exchange for saving two lines at that call site. Deleted rather than
  /// hidden: an API whose only user is the file that declares it is not an
  /// API.
  static Future<void> showFor(
    BuildContext context, {
    required VendorProduct product,
    required MealVendor vendor,
    List<ProductOption> options = const [],
    String note = '',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MealOrderSheet(
        product: product,
        vendor: vendor,
        options: options,
        itemNote: note,
      ),
    );
  }

  @override
  ConsumerState<MealOrderSheet> createState() => MealOrderSheetState();
}

class MealOrderSheetState extends ConsumerState<MealOrderSheet> {
  final _address = TextEditingController();
  final _note = TextEditingController();
  int _qty = 1;
  DateTime _start = DateTime.now().add(const Duration(days: 1));
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final total = p.price * _qty;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: 88.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListView(
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 3.h),
          children: [
            Text(
              p.name,
              style: TextStyle(
                fontSize: 19.sp,
                fontWeight: FontWeight.w900,
                color: NexusPalette.ink,
                letterSpacing: -0.5,
              ),
            ),
            Text(
              widget.vendor.name,
              style: TextStyle(fontSize: 14.sp, color: NexusPalette.muted),
            ),
            if (p.ingredients.trim().isNotEmpty) ...[
              SizedBox(height: 1.4.h),
              Text(
                p.ingredients,
                style: TextStyle(
                  fontSize: 14.sp,
                  color: NexusPalette.ink,
                  height: 1.5,
                ),
              ),
            ],
            SizedBox(height: 2.h),

            Row(
              children: [
                Text(
                  L.t('Quantity', 'الكمية'),
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w700,
                    color: NexusPalette.ink,
                  ),
                ),
                const Spacer(),
                _step(
                  Icons.remove_rounded,
                  () => setState(() => _qty = (_qty - 1).clamp(1, 50)),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4.w),
                  child: Text(
                    '$_qty',
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w900,
                      color: NexusPalette.ink,
                    ),
                  ),
                ),
                _step(
                  Icons.add_rounded,
                  () => setState(() => _qty = (_qty + 1).clamp(1, 50)),
                ),
              ],
            ),
            SizedBox(height: 1.6.h),

            if (p.durationDays > 1) ...[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _pickStart,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 4.w,
                    vertical: 1.6.h,
                  ),
                  decoration: BoxDecoration(
                    color: NexusPalette.fill,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.event_rounded,
                        size: 17.sp,
                        color: NexusPalette.muted,
                      ),
                      SizedBox(width: 3.w),
                      Text(
                        L.t('Starts ${_fmt(_start)}', 'يبدأ ${_fmt(_start)}'),
                        style: TextStyle(
                          fontSize: 15.sp,
                          color: NexusPalette.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 1.6.h),
            ],

            _field(
              _address,
              L.t('Delivery address', 'عنوان التوصيل'),
              lines: 2,
            ),
            _field(
              _note,
              L.t('Note for the kitchen (optional)', 'ملاحظة للمطبخ (اختياري)'),
            ),

            // Said before they confirm, not buried in terms. The kitchen is a
            // company outside the gym, and a member should know what reaches
            // it before their home address does.
            Container(
              padding: EdgeInsets.all(3.5.w),
              decoration: BoxDecoration(
                color: NexusPalette.fill,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 16.sp,
                    color: NexusPalette.muted,
                  ),
                  SizedBox(width: 2.5.w),
                  Expanded(
                    child: Text(
                      L.t(
                        'The kitchen sees your name, phone and address — '
                            'nothing else from your account.',
                        'المطبخ بيشوف اسمك ورقمك وعنوانك — ولا شي غير هيك من حسابك.',
                      ),
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        color: NexusPalette.muted,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (_error != null) ...[
              SizedBox(height: 1.2.h),
              Text(
                _error!,
                style: TextStyle(fontSize: 14.sp, color: NexusPalette.bad),
              ),
            ],

            SizedBox(height: 2.h),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _sending ? null : _place,
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 1.9.h),
                decoration: BoxDecoration(
                  color: _sending ? NexusPalette.faint : NexusPalette.brand,
                  borderRadius: BorderRadius.circular(99),
                ),
                alignment: Alignment.center,
                child: Text(
                  _sending
                      ? L.t('Sending…', 'جاري الإرسال…')
                      : L.t(
                          'Order · ${total.toStringAsFixed(0)} JD',
                          'اطلب · ${total.toStringAsFixed(0)} د.أ',
                        ),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            SizedBox(height: 1.h),
            Text(
              L.t('Payment on delivery', 'الدفع عند الاستلام'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: now,
      lastDate: now.add(const Duration(days: 120)),
    );
    if (picked != null) setState(() => _start = picked);
  }

  Future<void> _place() async {
    final me = ref.read(_meProvider).asData?.value;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final address = _address.text.trim();

    if (uid == null || me == null) {
      setState(() => _error = L.t('Please sign in again', 'سجّل دخولك مجدداً'));
      return;
    }
    if (address.isEmpty) {
      setState(
        () =>
            _error = L.t('Delivery address is required', 'عنوان التوصيل مطلوب'),
      );
      return;
    }
    // The kitchen cannot look a phone up — the order is all it gets — so an
    // order without one is an order nobody can deliver.
    final phone = (me.phone ?? '').trim();
    if (phone.isEmpty) {
      setState(
        () => _error = L.t(
          'Add a phone number to your profile first',
          'ضيف رقم هاتف لحسابك أولاً',
        ),
      );
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
    });

    final p = widget.product;
    // One line, because this sheet orders one listing directly. The cart
    // builds its own lines and calls the same writer — the order document
    // does not know or care which path filled it.
    final line = MealOrderLine(
      productId: p.id,
      productName: p.name,
      productImage: p.images.isNotEmpty ? p.images.first : '',
      kind: p.kind,
      durationDays: p.durationDays,
      calories: p.calories,
      unitPrice: p.price,
      quantity: _qty,
      options: widget.options,
      note: widget.itemNote,
    );
    final total = line.lineTotal;
    final order = MealOrder(
      id: '',
      vendorId: p.vendorId,
      uid: uid,
      playerName: [
        me.firstName,
        me.lastName,
      ].where((s) => (s ?? '').trim().isNotEmpty).join(' ').trim(),
      phone: phone,
      address: address,
      note: _note.text.trim(),
      // Copied from the profile, not asked for again. An allergy re-typed per
      // order is an allergy that is right every time except the once somebody
      // is in a hurry — and that once is the whole point of asking.
      allergies: (me.allergies).trim(),
      lines: [line],
      totalAmount: total,
      // Frozen from the vendor's current rate. Read here, at the moment of
      // sale, so renegotiating it later cannot restate this order's books.
      commission: total * widget.vendor.commissionPercent / 100,
      status: MealOrderStatus.placed,
      startDate: p.durationDays > 1 ? _start : null,
    );

    try {
      await FirebaseFirestore.instance
          .collection('mealOrders')
          .add(order.toMap());
      if (mounted) {
        Navigator.pop(context);
        AppSnackbar.success(
          context,
          L.t('Order sent to the kitchen', 'وصل الطلب للمطبخ'),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = L.t('Could not send the order', 'تعذّر إرسال الطلب');
        });
      }
    }
  }

  Widget _step(IconData icon, VoidCallback onTap) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      width: 9.w,
      height: 9.w,
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(2.4.w),
      ),
      child: Icon(icon, size: 16.sp, color: NexusPalette.ink),
    ),
  );

  Widget _field(TextEditingController c, String label, {int lines = 1}) =>
      Padding(
        padding: EdgeInsets.only(bottom: 1.6.h),
        child: TextField(
          controller: c,
          maxLines: lines,
          style: TextStyle(fontSize: 15.sp, color: NexusPalette.ink),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: TextStyle(fontSize: 14.sp, color: NexusPalette.muted),
            filled: true,
            fillColor: NexusPalette.fill,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      );

  static String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

// ── Data ────────────────────────────────────────────────────────────────────

/// A listing plus the bits of its kitchen the player needs to judge it.
/// A listing paired with the kitchen selling it.
///
/// WHY THE WHOLE VENDOR AND NOT TWO FIELDS OF IT
/// ─────────────────────────────────────────────
/// This used to copy out `name` and `commissionPercent` and drop the rest,
/// which meant the detail screen could not show a logo, a delivery area or a
/// minimum order without fetching the kitchen a second time — for a document
/// the provider below had already built and thrown away.
///
/// The two old fields stay as getters so every call site reads the same.
class _MarketRow {
  const _MarketRow({required this.product, required this.vendor});

  final VendorProduct product;
  final MealVendor vendor;

  String get vendorName => vendor.name;
  double get commissionPercent => vendor.commissionPercent;
}

final _meProvider = StreamProvider.autoDispose<UserModel?>((ref) {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return Stream.value(null);
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .snapshots()
      .map(
        (d) => d.exists ? UserModel.fromMap({...d.data()!, 'uid': d.id}) : null,
      );
});

/// The player's daily calorie target, from the coach's plan.
///
/// Zero when there is no plan, and the screen then drops the ranking entirely
/// rather than sorting against a made-up number — a menu ordered by a target
/// nobody set is worse than one in no order at all, because it looks
/// deliberate.
final mealCalorieTargetProvider = StreamProvider.autoDispose<int>((ref) {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return Stream.value(0);
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      // users/{uid}/coachNutritionPlan/current — verified against
      // coach_nutrition_repository, not assumed. The first draft guessed
      // appData/coach_nutrition_plan, which exists nowhere: it would have
      // returned 0 forever and silently disabled the ranking, with the screen
      // looking entirely healthy.
      .collection('coachNutritionPlan')
      .doc('current')
      .snapshots()
      .map((d) => (d.data()?['totalCalories'] as num?)?.toInt() ?? 0);
});

/// Every active listing from every active kitchen.
///
/// Two reads, not one per product: vendors are few, and joining in the client
/// avoids denormalising the kitchen's name onto every listing — which would
/// go stale the day a kitchen is renamed.
/// A kitchen plus the two numbers that decide whether it is worth opening.
class _KitchenRow {
  const _KitchenRow({
    required this.vendor,
    required this.itemCount,
    required this.cheapest,
  });

  final MealVendor vendor;
  final int itemCount;
  final double cheapest;
}

/// Every kitchen that is switched on AND has something to sell.
///
/// WHY A KITCHEN WITH AN EMPTY MENU IS HIDDEN
/// ──────────────────────────────────────────
/// It would otherwise sit in the list looking open, take a tap, and show
/// "nothing listed yet". That is a dead end dressed as a choice — and the
/// first one a player meets, since a kitchen's first day is exactly when its
/// menu is empty.
///
/// Sorted by how much they have, most first. Not by name, which would freeze
/// the order alphabetically forever, and not by newest, which would reward
/// signing up rather than cooking.
final _kitchensProvider = StreamProvider.autoDispose<List<_KitchenRow>>((ref) {
  final db = FirebaseFirestore.instance;
  return db.collection('vendors').snapshots().asyncMap((vs) async {
    final vendors = {
      for (final d in vs.docs)
        if (d.data()['isActive'] != false)
          d.id: MealVendor.fromMap(d.id, d.data()),
    };
    if (vendors.isEmpty) return <_KitchenRow>[];

    final ps = await db
        .collection('vendorProducts')
        .where('isActive', isEqualTo: true)
        .get();

    final counts = <String, int>{};
    final cheapest = <String, double>{};
    for (final d in ps.docs) {
      final p = VendorProduct.fromMap(d.id, d.data());
      // A listing whose kitchen is paused must not count towards a kitchen
      // that is open — nor resurrect the paused one into the list.
      if (!vendors.containsKey(p.vendorId)) continue;
      counts[p.vendorId] = (counts[p.vendorId] ?? 0) + 1;
      final c = cheapest[p.vendorId];
      if (c == null || p.price < c) cheapest[p.vendorId] = p.price;
    }

    final rows = vendors.values
        .where((v) => (counts[v.id] ?? 0) > 0)
        .map(
          (v) => _KitchenRow(
            vendor: v,
            itemCount: counts[v.id] ?? 0,
            cheapest: cheapest[v.id] ?? 0,
          ),
        )
        .toList();
    rows.sort((a, b) => b.itemCount.compareTo(a.itemCount));
    return rows;
  });
});

final _marketProvider = StreamProvider.autoDispose<List<_MarketRow>>((ref) {
  final db = FirebaseFirestore.instance;
  return db.collection('vendors').snapshots().asyncMap((vs) async {
    final vendors = {
      for (final d in vs.docs)
        if (d.data()['isActive'] != false)
          d.id: MealVendor.fromMap(d.id, d.data()),
    };
    if (vendors.isEmpty) return <_MarketRow>[];

    final ps = await db
        .collection('vendorProducts')
        .where('isActive', isEqualTo: true)
        .get();

    return ps.docs
        .map((d) => VendorProduct.fromMap(d.id, d.data()))
        // A listing whose kitchen was switched off must vanish with it,
        // otherwise pausing a vendor leaves its menu orderable.
        .where((p) => vendors.containsKey(p.vendorId))
        .map((p) => _MarketRow(product: p, vendor: vendors[p.vendorId]!))
        .toList();
  });
});
