import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/meal_cart.dart';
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
      backgroundColor: Hp.ground,
      bottomNavigationBar: const MealCartBar(),
      body: CustomScrollView(
        slivers: [
          _cover(context),
          SliverToBoxAdapter(child: _identity(context)),
          menu.when(
            loading: () =>
                const SliverToBoxAdapter(child: SkeletonListPage(count: 4)),
            error: (_, _) => SliverToBoxAdapter(
              child: _note(
                Icons.error_outline_rounded,
                L.t('Could not load the menu', 'تعذّر تحميل القائمة'),
              ),
            ),
            data: (items) {
              if (items.isEmpty) {
                return SliverToBoxAdapter(
                  child: _note(
                    Icons.restaurant_menu_rounded,
                    L.t(
                      'This kitchen has nothing listed yet',
                      'هذا المطبخ ما نزّل أصناف لحد الآن',
                    ),
                  ),
                );
              }
              final sorted = [...items];
              if (target > 0) {
                sorted.sort(
                  (a, b) =>
                      b.matchScore(target).compareTo(a.matchScore(target)),
                );
              }
              return SliverPadding(
                padding: EdgeInsets.fromLTRB(4.w, 2.4.h, 4.w, 6.h),
                sliver: SliverList.builder(
                  // Index 0 is the menu's own header.
                  itemCount: sorted.length + 1,
                  itemBuilder: (_, i) => i == 0
                      ? _menuHeader(sorted.length, target)
                      : _dish(context, sorted[i - 1], target),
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
      expandedHeight: 26.h,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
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
              color: Hp.ink.withValues(alpha: 0.45),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.arrow_back_rounded,
              color: Colors.white,
              size: 16.sp,
            ),
          ),
        ),
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            has
                ? CachedNetworkImage(
                    imageUrl: vendor.coverUrl,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => _coverFallback(),
                    errorWidget: (_, _, _) => _coverFallback(),
                  )
                : _coverFallback(),
            // A navy fall-off at the bottom edge, so the white panel below
            // meets the picture instead of cutting it off.
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.55, 1.0],
                    colors: [
                      Hp.ink.withValues(alpha: 0.25),
                      Hp.ink.withValues(alpha: 0.0),
                      Hp.ink.withValues(alpha: 0.35),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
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

  /// A white panel with rounded lower corners, the way the home header sits
  /// on its page: logo, name, a line about them, the facts as pills, and a
  /// real button to call before ordering.
  Widget _identity(BuildContext context) {
    final canCall = normalizePhone(vendor.phone).length > 6;
    return Container(
      padding: EdgeInsets.fromLTRB(4.5.w, 2.2.h, 4.5.w, 2.4.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(7.w)),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18.w * 0.3),
                  boxShadow: Hp.cardShadow,
                ),
                child: VendorAvatar(
                  name: vendor.name,
                  vendorId: vendor.id,
                  logoUrl: vendor.logoUrl,
                  size: 17.w,
                ),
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
                        color: Hp.ink,
                        letterSpacing: -0.6,
                        height: 1.2,
                      ),
                    ),
                    if (vendor.description.trim().isNotEmpty) ...[
                      SizedBox(height: 0.4.h),
                      Text(
                        isolateLatinRuns(vendor.description),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w500,
                          color: Hp.muted,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.8.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 0.8.h,
            children: [
              // Shown only once somebody has actually rated. ratingAvg is
              // null rather than 0 for exactly this reason — a new kitchen
              // would otherwise display "0.0 ★", which reads as a terrible
              // kitchen instead of an unrated one.
              if (vendor.ratingAvg != null)
                _fact(
                  Icons.star_rounded,
                  L.t(
                    '${vendor.ratingAvg!.toStringAsFixed(1)} from '
                        '${vendor.ratingCount} ratings',
                    '${vendor.ratingAvg!.toStringAsFixed(1)} من '
                        '${vendor.ratingCount} تقييم',
                  ),
                  iconColour: const Color(0xFFF5A524),
                ),
              // Open now, or why not — the same check the order sheet makes.
              if (vendor.status == 'active' || vendor.status.isEmpty)
                () {
                  final g = vendor.canOrderAt(DateTime.now());
                  return _fact(
                    g.ok ? Icons.check_circle_rounded : Icons.schedule_rounded,
                    g.ok
                        ? (vendor.openTime.isNotEmpty && vendor.closeTime.isNotEmpty
                            ? L.t('Open · ${vendor.openTime}–${vendor.closeTime}',
                                'مفتوح · ${vendor.openTime}–${vendor.closeTime}')
                            : L.t('Taking orders', 'بستقبل طلبات'))
                        : L.t(g.en, g.ar),
                    iconColour: g.ok ? Hp.goodText : Hp.warn,
                  );
                }(),
              if (vendor.prepMinutes > 0)
                _fact(
                  Icons.timer_outlined,
                  L.t('~${vendor.prepMinutes} min', 'حوالي ${vendor.prepMinutes} د'),
                ),
              if (vendor.pickupEnabled)
                _fact(Icons.storefront_rounded, L.t('Pickup available', 'في استلام')),
              if (vendor.areas.isNotEmpty && vendor.deliveryEnabled)
                _fact(Icons.place_outlined, vendor.areas.join(L.t(', ', '، '))),
              if (vendor.minOrderAmount > 0)
                _fact(
                  Icons.shopping_bag_outlined,
                  L.t(
                    'Minimum order ${_money(vendor.minOrderAmount)} JD',
                    'حد أدنى للطلب ${_money(vendor.minOrderAmount)} د.أ',
                  ),
                ),
            ],
          ),
          if (canCall) ...[
            SizedBox(height: 1.8.h),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _call(vendor.phone),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: 1.4.h),
                decoration: BoxDecoration(
                  color: Hp.orangeBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.phone_rounded,
                      size: 15.sp,
                      color: Hp.orangeText,
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      L.t('Call the kitchen', 'اتّصل بالمطبخ'),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.orangeText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _fact(IconData icon, String text, {Color? iconColour}) => Container(
    padding: EdgeInsets.symmetric(horizontal: 2.8.w, vertical: 0.7.h),
    decoration: BoxDecoration(
      color: Hp.fill,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13.5.sp, color: iconColour ?? Hp.muted),
        SizedBox(width: 1.4.w),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: Hp.inkSoft,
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

  Widget _menuHeader(int count, int target) => Padding(
    padding: EdgeInsets.only(bottom: 1.6.h),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                L.t('Menu', 'القائمة'),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.ink,
                  letterSpacing: -0.4,
                ),
              ),
              if (target > 0)
                Text(
                  L.t(
                    'Closest to your plan first — $target kcal a day',
                    'الأقرب لخطّتك أولاً — $target سعرة باليوم',
                  ),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.muted,
                  ),
                ),
            ],
          ),
        ),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 2.8.w, vertical: 0.6.h),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(99),
            boxShadow: Hp.cardShadow,
          ),
          child: Text(
            L.t('$count items', '$count صنف'),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
        ),
      ],
    ),
  );

  /// One dish — the same card the market's ranked tab uses, minus the
  /// kitchen's name, which on the kitchen's own page would say the same
  /// thing on every row.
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
      child: MealListingCard(
        product: p,
        vendor: vendor,
        photo: photo,
        matchText: target > 0
            ? (diff.abs() <= 50
                  ? L.t('Matches your plan', 'مطابقة لخطّتك')
                  : diff > 0
                  ? L.t(
                      '$diff kcal over your plan',
                      'أعلى من خطّتك بـ$diff سعرة',
                    )
                  : L.t(
                      '${-diff} kcal under your plan',
                      'أقل من خطّتك بـ${-diff} سعرة',
                    ))
            : null,
        matchGood: diff.abs() <= 50,
        matchOver: diff > 50,
      ),
    );
  }

  Widget _note(IconData icon, String text) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 6.h),
    child: Column(
      children: [
        Container(
          width: 16.w,
          height: 16.w,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: Hp.cardShadow,
          ),
          child: Icon(icon, size: 22.sp, color: Hp.orangeText),
        ),
        SizedBox(height: 1.6.h),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14.5.sp,
            fontWeight: FontWeight.w700,
            color: Hp.inkSoft,
          ),
        ),
      ],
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
final vendorMenuProvider = StreamProvider.autoDispose
    .family<List<VendorProduct>, String>((ref, vid) {
      return FirebaseFirestore.instance
          .collection('vendorProducts')
          .where('vendorId', isEqualTo: vid)
          .where('isActive', isEqualTo: true)
          .snapshots()
          .map(
            (s) => s.docs
                .map((d) => VendorProduct.fromMap(d.id, d.data()))
                .toList(),
          );
    });
