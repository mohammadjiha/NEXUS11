import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../nutrition/data/coach_nutrition_repository.dart';
import '../../../user/data/user_repository.dart';
import '../../../user/models/user_model.dart';
import '../../data/meal_vendor_repository.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../providers/meal_favorites_provider.dart';
import '../widgets/meal_cart.dart';
import '../widgets/vendor_avatar.dart';
import 'meal_detail_screen.dart';
import 'vendor_storefront_screen.dart';

part 'meal_market_screen/meal_listing_card.dart';
part 'meal_market_screen/meal_order_sheet.dart';
part 'meal_market_screen/market_row.dart';
part 'meal_market_screen/closing_offers_strip.dart';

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

  /// The dishes tab's search and chip: 'all', 'fav', or a menu section.
  final _search = TextEditingController();
  String _query = '';
  String _chip = 'all';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Arabic-tolerant matching: the alef forms, taa marbuta and alef maqsura
  /// folded, diacritics dropped — «دجاج مشوي» finds «دَجاج مشويّ».
  static String _norm(String v) => v
      .toLowerCase()
      .replaceAll(RegExp('[\u064B-\u0652\u0640]'), '')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .trim();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        iconTheme: const IconThemeData(color: Hp.ink),
        title: Text(
          L.t('Prepared meals', 'وجبات جاهزة'),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
            letterSpacing: -0.5,
          ),
        ),
        actions: [
          const MealCartButton(),
          // The only way into order history that does not depend on a
          // notification arriving. A player who dismissed the push, or is on
          // a device where notifications are off, still has to be able to
          // confirm a delivery — otherwise their answer is decided for them
          // by the 24-hour timeout every time.
          Padding(
            padding: EdgeInsetsDirectional.only(end: 3.w),
            child: GestureDetector(
              onTap: () => context.push('/my_meal_orders'),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 3.w,
                  vertical: 0.8.h,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: Hp.cardShadow,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.receipt_long_rounded,
                      size: 15.sp,
                      color: Hp.ink,
                    ),
                    SizedBox(width: 1.5.w),
                    Text(
                      L.t('My orders', 'طلباتي'),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(7.h),
          child: Padding(
            padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 1.2.h),
            // A segmented control, the same one the profile and metric
            // screens use: the chosen side is a white pill on the track.
            child: Container(
              padding: EdgeInsets.all(1.w),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                children: [
                  _tabButton(
                    0,
                    Icons.storefront_rounded,
                    L.t('Kitchens', 'المطابخ'),
                  ),
                  _tabButton(
                    1,
                    Icons.track_changes_rounded,
                    L.t('Fits your plan', 'يناسب خطتك'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: _tab == 0 ? _kitchensTab() : _rankedTab(),
      bottomNavigationBar: const MealCartBar(),
    );
  }

  Widget _tabButton(int index, IconData icon, String label) {
    final on = _tab == index;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _tab = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(vertical: 1.1.h),
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(99),
            boxShadow: on ? Hp.cardShadow : const [],
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15.sp,
                color: on ? Hp.orangeText : Hp.muted,
              ),
              SizedBox(width: 1.6.w),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  // The unselected side is a choice, not a caption — muted
                  // navy at 5.4:1, never a disabled-looking grey.
                  color: on ? Hp.ink : Hp.muted,
                ),
              ),
            ],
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
          padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 10.h),
          itemCount: list.length + 1,
          itemBuilder: (_, i) =>
              i == 0 ? const _ClosingOffersStrip() : _kitchenCard(list[i - 1]),
        );
      },
    );
  }

  Widget _kitchenCard(_KitchenRow k) {
    final v = k.vendor;
    final coverH = 15.h;
    final logo = 16.w;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VendorStorefrontScreen(vendor: v),
        ),
      ),
      child: Container(
        margin: EdgeInsets.only(bottom: 2.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5.w),
          boxShadow: Hp.cardShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cover, with the logo overlapping its lower edge — the kitchen's
            // mark sits ON its picture, the way a storefront sign does.
            SizedBox(
              height: coverH + logo / 2,
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: coverH,
                    child: v.coverUrl.trim().isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: v.coverUrl,
                            fit: BoxFit.cover,
                            placeholder: (_, _) => _coverTint(v.id),
                            errorWidget: (_, _, _) => _coverTint(v.id),
                          )
                        : _coverTint(v.id),
                  ),
                  // Rating, on the picture, only once somebody has rated. A
                  // new kitchen should not wear a blank score that reads as a
                  // bad one.
                  if (v.ratingAvg != null)
                    PositionedDirectional(
                      top: 1.4.h,
                      end: 3.w,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 2.4.w,
                          vertical: 0.5.h,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.star_rounded,
                              size: 13.sp,
                              color: const Color(0xFFF5A524),
                            ),
                            SizedBox(width: 1.w),
                            Text(
                              '${v.ratingAvg!.toStringAsFixed(1)} (${v.ratingCount})',
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w900,
                                color: Hp.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  PositionedDirectional(
                    start: 4.w,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(logo * 0.3),
                        boxShadow: Hp.cardShadow,
                      ),
                      child: VendorAvatar(
                        name: v.name,
                        vendorId: v.id,
                        logoUrl: v.logoUrl,
                        size: logo,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(4.w, 1.2.h, 4.w, 2.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          v.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17.sp,
                            fontWeight: FontWeight.w900,
                            color: Hp.ink,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                      SizedBox(width: 2.w),
                      Container(
                        width: 8.w,
                        height: 8.w,
                        decoration: const BoxDecoration(
                          color: Hp.orangeBg,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          // Mirrors itself under RTL.
                          Icons.arrow_forward_rounded,
                          size: 14.sp,
                          color: Hp.orangeText,
                        ),
                      ),
                    ],
                  ),
                  if (v.description.trim().isNotEmpty) ...[
                    SizedBox(height: 0.3.h),
                    Text(
                      isolateLatinRuns(v.description),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w500,
                        color: Hp.muted,
                      ),
                    ),
                  ],
                  SizedBox(height: 1.2.h),
                  // Counts, not adjectives. "12 items · from 4 JD" is what
                  // decides whether a kitchen is worth opening; "great food"
                  // is what every kitchen would write.
                  Wrap(
                    spacing: 2.w,
                    runSpacing: 0.8.h,
                    children: [
                      _pill(
                        Icons.restaurant_menu_rounded,
                        L.t('${k.itemCount} items', '${k.itemCount} صنف'),
                      ),
                      if (k.cheapest > 0)
                        _pill(
                          Icons.sell_outlined,
                          L.t(
                            'from ${_money(k.cheapest)} JD',
                            'من ${_money(k.cheapest)} د.أ',
                          ),
                          accent: true,
                        ),
                      if (v.areas.isNotEmpty)
                        _pill(Icons.place_outlined, v.areas.first),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String text, {bool accent = false}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.6.h),
      decoration: BoxDecoration(
        color: accent ? Hp.orangeBg : Hp.fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13.sp,
            color: accent ? Hp.orangeText : Hp.muted,
          ),
          SizedBox(width: 1.2.w),
          Text(
            text,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: accent ? Hp.orangeText : Hp.inkSoft,
            ),
          ),
        ],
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
        final favs = ref.watch(mealFavoritesProvider).asData?.value ?? const <String>{};

        // Menu sections, most used first — the chips a player can narrow by.
        final sectionCount = <String, int>{};
        for (final r in rows) {
          final c = r.product.category.trim();
          if (c.isNotEmpty) sectionCount[c] = (sectionCount[c] ?? 0) + 1;
        }
        final sections = sectionCount.keys.toList()
          ..sort((a, b) => sectionCount[b]!.compareTo(sectionCount[a]!));
        final chip = _chip == 'all' || _chip == 'fav' || sectionCount.containsKey(_chip)
            ? _chip
            : 'all';

        final q = _norm(_query);
        final sorted = rows.where((r) {
          final p = r.product;
          if (chip == 'fav' && !favs.contains(p.id)) return false;
          if (chip != 'all' && chip != 'fav' && p.category.trim() != chip) return false;
          if (q.isEmpty) return true;
          return _norm('${p.name} ${r.vendor.name} ${p.category} ${p.ingredients}').contains(q);
        }).toList();
        if (kcal > 0) {
          sorted.sort(
            (a, b) => b.product
                .matchScore(kcal)
                .compareTo(a.product.matchScore(kcal)),
          );
        }
        final head = <Widget>[
          if (kcal > 0) _targetBanner(kcal),
          _searchField(),
          _chips(sections.take(8).toList(), chip, favs.isNotEmpty),
          if (sorted.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 4.h),
              child: Text(
                chip == 'fav' && q.isEmpty
                    ? L.t('Tap the heart on a dish to keep it here.',
                        'اضغط القلب على أي صنف ليضل هون.')
                    : L.t('Nothing matches — try another word.', 'ما في شي مطابق — جرّب كلمة ثانية.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Hp.muted),
              ),
            ),
        ];
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 10.h),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: head.length + sorted.length,
          itemBuilder: (_, i) {
            if (i < head.length) return head[i];
            return _card(context, sorted[i - head.length], kcal);
          },
        );
      },
    );
  }

  Widget _searchField() => Container(
    margin: EdgeInsets.only(bottom: 1.4.h),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(99),
      boxShadow: Hp.cardShadow,
    ),
    child: TextField(
      controller: _search,
      onChanged: (v) => debounceSetState(this, () => setState(() => _query = v)),
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 15.sp, color: Hp.ink),
      decoration: InputDecoration(
        hintText: L.t('Search a dish or a kitchen', 'دوّر على صنف أو مطبخ'),
        hintStyle: TextStyle(fontSize: 14.5.sp, color: Hp.muted),
        prefixIcon: Icon(Icons.search_rounded, size: 18.sp, color: Hp.muted),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                icon: Icon(Icons.close_rounded, size: 16.sp, color: Hp.muted),
                onPressed: () {
                  _search.clear();
                  setState(() => _query = '');
                },
              ),
        border: InputBorder.none,
        contentPadding: EdgeInsets.symmetric(vertical: 1.6.h),
      ),
    ),
  );

  /// «الكل», «المفضّلة» and the kitchens' own menu sections.
  Widget _chips(List<String> sections, String chip, bool hasFavs) {
    Widget one(String id, String label, {IconData? icon}) {
      final on = chip == id;
      return Padding(
        padding: EdgeInsetsDirectional.only(end: 2.w),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _chip = id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: EdgeInsets.symmetric(horizontal: 3.6.w, vertical: 0.9.h),
            decoration: BoxDecoration(
              color: on ? Hp.ink : Colors.white,
              borderRadius: BorderRadius.circular(99),
              boxShadow: on ? const [] : Hp.cardShadow,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 14.sp, color: on ? Colors.white : Hp.danger),
                  SizedBox(width: 1.4.w),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w800,
                    color: on ? Colors.white : Hp.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 5.4.h,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.only(bottom: 1.2.h),
        clipBehavior: Clip.none,
        children: [
          one('all', L.t('All', 'الكل')),
          if (hasFavs || chip == 'fav')
            one('fav', L.t('Favourites', 'المفضّلة'), icon: Icons.favorite_rounded),
          for (final c in sections) one(c, c),
        ],
      ),
    );
  }

  /// The plan the list is sorted against — the player's own number, on the
  /// navy surface the app gives to the one thing a screen is about.
  Widget _targetBanner(int kcal) => Container(
    margin: EdgeInsets.only(bottom: 2.h),
    padding: EdgeInsets.all(4.w),
    decoration: BoxDecoration(
      color: Hp.hero,
      borderRadius: BorderRadius.circular(5.w),
      boxShadow: Hp.heroShadow,
    ),
    child: Row(
      children: [
        Container(
          width: 11.w,
          height: 11.w,
          decoration: const BoxDecoration(
            color: Hp.orange,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.flag_rounded, size: 17.sp, color: Hp.onOrange),
        ),
        SizedBox(width: 3.5.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                L.t('Sorted against your plan', 'مرتّبة حسب خطّتك'),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.onHeroMuted,
                ),
              ),
              SizedBox(height: 0.3.h),
              Text.rich(
                TextSpan(
                  text: '$kcal',
                  style: TextStyle(
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                  children: [
                    TextSpan(
                      text: L.t(' kcal a day', ' سعرة باليوم'),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w700,
                        color: Hp.onHeroMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _card(BuildContext context, _MarketRow row, int kcal) {
    final p = row.product;
    final score = kcal > 0 ? p.matchScore(kcal) : 0.0;
    final diff = kcal > 0 ? p.calories - kcal : 0;
    final photo = p.images.isNotEmpty ? p.images.first : '';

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
      child: MealListingCard(
        product: p,
        vendor: row.vendor,
        photo: photo,
        showKitchen: true,
        matchText: kcal > 0 ? _matchText(diff) : null,
        matchGood: score >= 0.9,
        matchOver: diff > 50,
      ),
    );
  }

  /// Said in words, not as a percentage. "92% match" means nothing to
  /// somebody holding a plan; "180 kcal over" is actionable.
  static String _matchText(int diff) => diff.abs() <= 50
      ? L.t('Matches your plan', 'مطابقة لخطّتك')
      : diff > 0
      ? L.t('$diff kcal over your plan', 'أعلى من خطّتك بـ$diff سعرة')
      : L.t('${-diff} kcal under your plan', 'أقل من خطّتك بـ${-diff} سعرة');

  Widget _empty(IconData icon, String text) => Center(
    child: Padding(
      padding: EdgeInsets.all(8.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 18.w,
            height: 18.w,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: Hp.cardShadow,
            ),
            child: Icon(icon, size: 24.sp, color: Hp.orangeText),
          ),
          SizedBox(height: 2.h),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w700,
              color: Hp.inkSoft,
            ),
          ),
        ],
      ),
    ),
  );
}
