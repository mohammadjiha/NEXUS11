import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/vendor_avatar.dart';
import 'meal_detail_screen.dart';
import 'meal_market_screen.dart';

/// One kitchen's page: who they are, then what they cook.
///
/// WHY THE MENU IS STILL RANKED IN HERE
/// ────────────────────────────────────
/// Browsing by kitchen is what a person expects from anything that sells food,
/// and it was asked for. But the reason to order from inside a gym app rather
/// than a delivery app does not change because the player walked in through a
/// different door: the app still knows what their coach told them to eat.
///
/// So this page keeps the ranking, scoped to this kitchen. The card that lands
/// closest to today's target is the first one they see, and every card says
/// how far off it is in words. Drop that and this page is a worse menu than
/// the kitchen's own Instagram.
class VendorStorefrontScreen extends ConsumerWidget {
  const VendorStorefrontScreen({super.key, required this.vendor});

  final MealVendor vendor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = ref.watch(mealCalorieTargetProvider).asData?.value ?? 0;
    final menu = ref.watch(vendorMenuProvider(vendor.id));

    return Scaffold(
      backgroundColor: NexusPalette.fill,
      body: CustomScrollView(
        slivers: [
          _cover(context),
          SliverToBoxAdapter(child: _identity(context)),
          menu.when(
            loading: () => const SliverToBoxAdapter(
              child: SkeletonListPage(count: 4),
            ),
            error: (_, _) => SliverToBoxAdapter(
              child: _note(L.t('Could not load the menu',
                  'تعذّر تحميل القائمة')),
            ),
            data: (items) {
              if (items.isEmpty) {
                return SliverToBoxAdapter(
                  child: _note(L.t('This kitchen has nothing listed yet',
                      'هذا المطبخ ما نزّل أصناف لحد الآن')),
                );
              }
              final sorted = [...items];
              if (target > 0) {
                sorted.sort((a, b) =>
                    b.matchScore(target).compareTo(a.matchScore(target)));
              }
              return SliverPadding(
                padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
                sliver: SliverList.builder(
                  itemCount: sorted.length,
                  itemBuilder: (_, i) => _dish(context, sorted[i], target),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // ── Cover ───────────────────────────────────────────────────────────────

  /// The banner, or the kitchen's colour when it has none.
  ///
  /// Not a grey box: a kitchen that has not uploaded a cover is the normal
  /// case, and an empty rectangle at the top of a page reads as something
  /// failing to load. The colour comes from VendorAvatar's own derivation, so
  /// the banner and the logo tile agree instead of clashing.
  Widget _cover(BuildContext context) {
    final has = vendor.coverUrl.trim().isNotEmpty;
    return SliverAppBar(
      pinned: true,
      expandedHeight: 24.h,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      elevation: 0,
      leading: Padding(
        padding: EdgeInsets.all(2.w),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).maybePop(),
          child: Container(
            decoration: BoxDecoration(
              // Sits over a photograph, so it carries its own ground rather
              // than trusting whatever is behind it to be light.
              color: Colors.black.withValues(alpha: 0.45),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(Icons.arrow_back_rounded,
                color: Colors.white, size: 16.sp),
          ),
        ),
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: has
            ? CachedNetworkImage(
                imageUrl: vendor.coverUrl,
                fit: BoxFit.cover,
                placeholder: (_, _) => _coverFallback(),
                errorWidget: (_, _, _) => _coverFallback(),
              )
            : _coverFallback(),
      ),
    );
  }

  Widget _coverFallback() => Container(
        color: VendorAvatar.colourFor(vendor.id).withValues(alpha: 0.85),
        alignment: Alignment.center,
        child: Icon(
          Icons.restaurant_menu_rounded,
          size: 34.sp,
          color: Colors.white.withValues(alpha: 0.35),
        ),
      );

  // ── Who they are ────────────────────────────────────────────────────────

  Widget _identity(BuildContext context) => Container(
        color: Colors.white,
        padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 2.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                VendorAvatar(
                  name: vendor.name,
                  vendorId: vendor.id,
                  logoUrl: vendor.logoUrl,
                  size: 16.w,
                ),
                SizedBox(width: 3.5.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vendor.name,
                        style: TextStyle(
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w900,
                          color: NexusPalette.ink,
                          letterSpacing: -0.6,
                        ),
                      ),
                      if (vendor.description.trim().isNotEmpty) ...[
                        SizedBox(height: 0.4.h),
                        Text(
                          vendor.description,
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            color: NexusPalette.muted,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.6.h),
            // Shown only once somebody has actually rated. ratingAvg is null
            // rather than 0 for exactly this reason — a new kitchen would
            // otherwise display "0.0 ★", which reads as a terrible kitchen
            // instead of an unrated one.
            if (vendor.ratingAvg != null)
              _fact(
                Icons.star_rounded,
                L.t(
                  '${vendor.ratingAvg!.toStringAsFixed(1)} from '
                      '${vendor.ratingCount} ratings',
                  '${vendor.ratingAvg!.toStringAsFixed(1)} من '
                      '${vendor.ratingCount} تقييم',
                ),
              ),
            if (vendor.areas.isNotEmpty)
              _fact(Icons.place_outlined, vendor.areas.join('، ')),
            if (vendor.minOrderAmount > 0)
              _fact(
                Icons.shopping_bag_outlined,
                L.t('Minimum order ${_money(vendor.minOrderAmount)} JD',
                    'حد أدنى للطلب ${_money(vendor.minOrderAmount)} د.أ'),
              ),
            if (normalizePhone(vendor.phone).length > 6)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _call(vendor.phone),
                child: _fact(
                  Icons.phone_rounded,
                  L.t('Call the kitchen', 'اتّصل بالمطبخ'),
                  colour: NexusPalette.brand,
                ),
              ),
          ],
        ),
      );

  Widget _fact(IconData icon, String text, {Color? colour}) => Padding(
        padding: EdgeInsets.only(bottom: 0.8.h),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 15.sp, color: colour ?? NexusPalette.muted),
            SizedBox(width: 2.w),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 13.5.sp,
                  height: 1.5,
                  fontWeight: colour == null ? FontWeight.w400 : FontWeight.w800,
                  color: colour ?? NexusPalette.ink,
                ),
              ),
            ),
          ],
        ),
      );

  Future<void> _call(String phone) async {
    final uri = Uri.parse('tel:${normalizePhone(phone)}');
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  // ── The menu ────────────────────────────────────────────────────────────

  /// A wide card with the dish photo, the way a menu reads.
  ///
  /// The market's flat list uses a compact row because it mixes kitchens and
  /// is scanned; inside one kitchen the player has already chosen where they
  /// are eating from and is now looking at food, so the picture earns its
  /// space.
  Widget _dish(BuildContext context, VendorProduct p, int target) {
    final photo = p.images.isNotEmpty ? p.images.first : '';
    final diff = target > 0 ? p.calories - target : 0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MealDetailScreen(
            product: p,
            vendor: vendor,
            targetCalories: target,
            onOrder: (options, note) {
              Navigator.of(context).pop();
              MealOrderSheet.showFor(
                context,
                product: p,
                vendor: vendor,
                options: options,
                note: note,
              );
            },
          ),
        ),
      ),
      child: Container(
        margin: EdgeInsets.only(bottom: 1.6.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: NexusPalette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (photo.isNotEmpty)
              CachedNetworkImage(
                imageUrl: photo,
                height: 20.h,
                width: double.infinity,
                fit: BoxFit.cover,
                placeholder: (_, _) => Container(
                  height: 20.h,
                  color: NexusPalette.fill,
                ),
                // A listing whose photo 404s must not leave a hole where the
                // name should be — the card collapses to its text form.
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            Padding(
              padding: EdgeInsets.all(4.w),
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
                      SizedBox(width: 2.w),
                      Text(
                        '${_money(p.price)} ${L.t('JD', 'د.أ')}',
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w900,
                          color: NexusPalette.brand,
                        ),
                      ),
                    ],
                  ),
                  if (p.description.trim().isNotEmpty) ...[
                    SizedBox(height: 0.5.h),
                    Text(
                      p.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        color: NexusPalette.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                  SizedBox(height: 1.2.h),
                  Wrap(
                    spacing: 2.w,
                    runSpacing: 0.8.h,
                    children: [
                      _chip('${p.calories}', L.t('kcal', 'سعرة'),
                          NexusPalette.brand),
                      _chip('${_money(p.protein)}g', L.t('protein', 'بروتين'),
                          NexusPalette.protein),
                      _chip(p.kind.labelFor(L.isAr), '', NexusPalette.muted),
                    ],
                  ),
                  if (target > 0) ...[
                    SizedBox(height: 1.2.h),
                    Text(
                      diff.abs() <= 50
                          ? L.t('Matches your plan', 'مطابقة لخطّتك')
                          : diff > 0
                              ? L.t('$diff kcal over your plan',
                                  'أعلى من خطّتك بـ$diff سعرة')
                              : L.t('${-diff} kcal under your plan',
                                  'أقل من خطّتك بـ${-diff} سعرة'),
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w700,
                        color: diff.abs() <= 50
                            ? NexusPalette.good
                            : NexusPalette.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String value, String label, Color colour) => Container(
        padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.5.h),
        decoration: BoxDecoration(
          color: colour.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label.isEmpty ? value : '$value $label',
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w800,
            color: colour,
          ),
        ),
      );

  Widget _note(String text) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 6.h),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.sp, color: NexusPalette.muted),
        ),
      );

  static String _money(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);
}

/// One kitchen's active listings.
///
/// Scoped by vendorId rather than filtering the whole market in the client:
/// a player who opens one kitchen should not pay to download every other
/// kitchen's menu to do it.
final vendorMenuProvider =
    StreamProvider.autoDispose.family<List<VendorProduct>, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('vendorProducts')
      .where('vendorId', isEqualTo: vid)
      .where('isActive', isEqualTo: true)
      .snapshots()
      .map((s) =>
          s.docs.map((d) => VendorProduct.fromMap(d.id, d.data())).toList());
});
