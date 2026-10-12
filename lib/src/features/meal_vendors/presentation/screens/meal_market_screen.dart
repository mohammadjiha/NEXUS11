import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../user/models/user_model.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../providers/meal_favorites_provider.dart';
import '../widgets/meal_cart.dart';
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
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        iconTheme: const IconThemeData(color: Ax.ink),
        title: Text(
          L.t('Prepared meals', 'وجبات جاهزة'),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w900,
            color: Ax.ink,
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
                  boxShadow: Ax.cardShadow,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.receipt_long_rounded,
                      size: 15.sp,
                      color: Ax.ink,
                    ),
                    SizedBox(width: 1.5.w),
                    Text(
                      L.t('My orders', 'طلباتي'),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.ink,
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
                color: Ax.fill,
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
            boxShadow: on ? Ax.cardShadow : const [],
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15.sp,
                color: on ? Ax.orangeText : Ax.muted,
              ),
              SizedBox(width: 1.6.w),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  // The unselected side is a choice, not a caption — muted
                  // navy at 5.4:1, never a disabled-looking grey.
                  color: on ? Ax.ink : Ax.muted,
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
          boxShadow: Ax.cardShadow,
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
                                color: Ax.ink,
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
                        boxShadow: Ax.cardShadow,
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
                            color: Ax.ink,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                      SizedBox(width: 2.w),
                      Container(
                        width: 8.w,
                        height: 8.w,
                        decoration: const BoxDecoration(
                          color: Ax.orangeBg,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          // Mirrors itself under RTL.
                          Icons.arrow_forward_rounded,
                          size: 14.sp,
                          color: Ax.orangeText,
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
                        color: Ax.muted,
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
        color: accent ? Ax.orangeBg : Ax.fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13.sp,
            color: accent ? Ax.orangeText : Ax.muted,
          ),
          SizedBox(width: 1.2.w),
          Text(
            text,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: accent ? Ax.orangeText : Ax.inkSoft,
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
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Ax.muted),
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
      boxShadow: Ax.cardShadow,
    ),
    child: TextField(
      controller: _search,
      onChanged: (v) => setState(() => _query = v),
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 15.sp, color: Ax.ink),
      decoration: InputDecoration(
        hintText: L.t('Search a dish or a kitchen', 'دوّر على صنف أو مطبخ'),
        hintStyle: TextStyle(fontSize: 14.5.sp, color: Ax.muted),
        prefixIcon: Icon(Icons.search_rounded, size: 18.sp, color: Ax.muted),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                icon: Icon(Icons.close_rounded, size: 16.sp, color: Ax.muted),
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
              color: on ? Ax.ink : Colors.white,
              borderRadius: BorderRadius.circular(99),
              boxShadow: on ? const [] : Ax.cardShadow,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 14.sp, color: on ? Colors.white : Ax.danger),
                  SizedBox(width: 1.4.w),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w800,
                    color: on ? Colors.white : Ax.ink,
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
      color: Ax.hero,
      borderRadius: BorderRadius.circular(5.w),
      boxShadow: Ax.heroShadow,
    ),
    child: Row(
      children: [
        Container(
          width: 11.w,
          height: 11.w,
          decoration: const BoxDecoration(
            color: Ax.orange,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.flag_rounded, size: 17.sp, color: Ax.onOrange),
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
                  color: Ax.onHeroMuted,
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
                        color: Ax.onHeroMuted,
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
              boxShadow: Ax.cardShadow,
            ),
            child: Icon(icon, size: 24.sp, color: Ax.orangeText),
          ),
          SizedBox(height: 2.h),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w700,
              color: Ax.inkSoft,
            ),
          ),
        ],
      ),
    ),
  );
}

/// One listing, as a card — shared by the market's ranked tab and a
/// kitchen's own page, so a dish looks the same wherever it is met.
///
/// A photo thumbnail when the kitchen uploaded one, the kitchen's own colour
/// with a plate icon when not; name, (optionally) the kitchen, the two
/// numbers a list is scanned for, the price, and — when there is a plan —
/// how far off it the dish lands, in words.
class MealListingCard extends StatelessWidget {
  const MealListingCard({
    super.key,
    required this.product,
    required this.vendor,
    required this.photo,
    this.showKitchen = false,
    this.matchText,
    this.matchGood = false,
    this.matchOver = false,
  });

  final VendorProduct product;
  final MealVendor vendor;
  final String photo;
  final bool showKitchen;
  final String? matchText;
  final bool matchGood;
  final bool matchOver;

  static String _money(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final p = product;
    final thumb = 22.w;

    Widget tint() => Container(
      color: VendorAvatar.colourFor(vendor.id).withValues(alpha: 0.85),
      alignment: Alignment.center,
      child: Icon(
        Icons.restaurant_rounded,
        size: 20.sp,
        color: Colors.white.withValues(alpha: 0.55),
      ),
    );

    final matchFg = matchGood
        ? Ax.goodText
        : matchOver
        ? Ax.warn
        : Ax.blueText;
    final matchBg = matchGood
        ? Ax.goodBg
        : matchOver
        ? Ax.warnBg
        : Ax.blueBg;

    return Container(
      margin: EdgeInsets.only(bottom: 1.8.h),
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Ax.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4.w),
                    child: SizedBox(
                      width: thumb,
                      height: thumb,
                      child: photo.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: photo,
                              fit: BoxFit.cover,
                              placeholder: (_, _) => tint(),
                              errorWidget: (_, _, _) => tint(),
                            )
                          : tint(),
                    ),
                  ),
                  PositionedDirectional(
                    top: 1.w,
                    start: 1.w,
                    child: MealFavoriteHeart(productId: p.id, onImage: true, size: 13.sp),
                  ),
                ],
              ),
              SizedBox(width: 3.2.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            p.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5.sp,
                              fontWeight: FontWeight.w900,
                              color: Ax.ink,
                              height: 1.25,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        SizedBox(width: 2.w),
                        // In the deep orange: #F97316 as text on white is
                        // 2.8:1.
                        Text(
                          '${_money(p.price)} ${L.t('JD', 'د.أ')}',
                          style: TextStyle(
                            fontSize: 15.5.sp,
                            fontWeight: FontWeight.w900,
                            color: Ax.orangeText,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 0.5.h),
                    // The kitchen, with its mark — the fastest way to tell
                    // two kitchens apart while scrolling. On the kitchen's own
                    // page it would say the same name every row, so there the
                    // dish's kind stands alone.
                    Row(
                      children: [
                        if (showKitchen) ...[
                          VendorAvatar(
                            name: vendor.name,
                            vendorId: vendor.id,
                            logoUrl: vendor.logoUrl,
                            size: 5.w,
                            radiusFactor: 0.3,
                          ),
                          SizedBox(width: 1.5.w),
                        ],
                        Expanded(
                          child: Text(
                            showKitchen
                                ? '${vendor.name} · ${p.kind.labelFor(L.isAr)}'
                                : p.kind.labelFor(L.isAr),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w600,
                              color: Ax.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 1.2.h),
                    Wrap(
                      spacing: 1.6.w,
                      runSpacing: 0.6.h,
                      children: [
                        _macroChip(
                          '${p.calories}',
                          L.t('kcal', 'سعرة'),
                          Ax.orangeText,
                          Ax.orangeBg,
                        ),
                        _macroChip(
                          '${_money(p.protein)}g',
                          L.t('protein', 'بروتين'),
                          Ax.blueText,
                          Ax.blueBg,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (matchText != null) ...[
            SizedBox(height: 1.2.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: 3.w,
                vertical: 0.9.h,
              ),
              decoration: BoxDecoration(
                color: matchBg,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Row(
                children: [
                  Icon(
                    matchGood
                        ? Icons.check_circle_rounded
                        : matchOver
                        ? Icons.trending_up_rounded
                        : Icons.trending_down_rounded,
                    size: 16.sp,
                    color: matchFg,
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      matchText!,
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: matchFg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (p.allergens.isNotEmpty) ...[
            SizedBox(height: 1.h),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 14.sp,
                  color: Ax.danger,
                ),
                SizedBox(width: 1.5.w),
                Expanded(
                  child: Text(
                    p.allergens.join('، '),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.danger,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _macroChip(String v, String label, Color fg, Color bg) => Container(
    padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.5.h),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: v,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w900,
              color: fg,
            ),
          ),
          TextSpan(
            text: ' $label',
            style: TextStyle(
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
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
    this.offer,
  });

  final VendorProduct product;
  final MealVendor vendor;

  /// Ordering a limited closing offer: its price, its remaining portions and
  /// its own delivery / pickup choice. The server re-checks all of it.
  final VendorOffer? offer;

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
    VendorOffer? offer,
  }) {
    // A weekly bundle picks a dish per day — its own sheet.
    if (product.isBundle && offer == null) {
      return showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => MealBundleSheet(bundle: product, vendor: vendor),
      );
    }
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
        offer: offer,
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

  /// 'delivery' or 'pickup' — whichever the kitchen offers; delivery first.
  late String _fulfillment = _canDeliver || !_canPickup ? 'delivery' : 'pickup';

  bool get _canDeliver =>
      widget.vendor.deliveryEnabled && (widget.offer?.deliveryEnabled ?? true);
  bool get _canPickup =>
      widget.vendor.pickupEnabled && (widget.offer?.pickupEnabled ?? true);
  double get _unitPrice => widget.offer?.price ?? widget.product.price;

  /// One unit as it is billed: the price plus the extras ticked on the dish
  /// screen. The button used to show the price alone while the order was
  /// written with the extras — two different totals for one confirmation.
  double get _unitWithOptions =>
      _unitPrice + widget.options.fold<double>(0, (s, o) => s + o.price);
  int get _maxQty => widget.offer == null ? 50 : widget.offer!.remaining.clamp(1, 50);

  /// The player's own allergy words that appear in this dish. Shown in red
  /// before ordering; the order cannot be sent until they confirm.
  bool _allergyOk = false;
  List<String> _allergyMatches() {
    final me = ref.watch(_meProvider).asData?.value;
    return mealAllergyMatches(me?.allergies ?? '', [widget.product]);
  }

  /// Why this can't be ordered right now (closed, past cutoff, full, sold
  /// out) — or null. The server makes the same checks in onMealOrderCreated
  /// and cancels anything that slips past this (two phones at once).
  String? _blocked() {
    final now = DateTime.now();
    final offer = widget.offer;
    if (offer != null) {
      // An offer runs on its own clock — until endsAt, even past last-order.
      if (!widget.vendor.isLive) {
        return L.t('This kitchen is not taking orders', 'المطبخ مش مستقبل طلبات');
      }
      if (!offer.liveAt(now)) return L.t('This offer has ended', 'العرض انتهى');
      return null;
    }
    final gate = widget.vendor.canOrderAt(now);
    if (!gate.ok) return L.t(gate.en, gate.ar);
    if (widget.product.soldOutOn(mealVendorDayKey(now))) {
      return L.t('Sold out today', 'خلصت الكمية لليوم');
    }
    // The kitchen's minimum — the server refuses below it too.
    final min = widget.vendor.minOrderAmount;
    if (min > 0 && _unitWithOptions * _qty + 0.0005 < min) {
      return L.t('Minimum order is ${_sheetMoney(min)} JD — add more',
          'الحد الأدنى للطلب ${_sheetMoney(min)} د.أ — زيد الكمية');
    }
    return null;
  }

  @override
  void dispose() {
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final total = _unitWithOptions * _qty;
    final matches = _allergyMatches();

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
                  () => setState(() => _qty = (_qty - 1).clamp(1, _maxQty)),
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
                  () => setState(() => _qty = (_qty + 1).clamp(1, _maxQty)),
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

            if (_canDeliver && _canPickup) ...[
              Row(
                children: [
                  for (final f in const ['delivery', 'pickup']) ...[
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _fulfillment = f),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: EdgeInsets.symmetric(vertical: 1.4.h),
                          decoration: BoxDecoration(
                            color: _fulfillment == f ? Ax.orangeBg : NexusPalette.fill,
                            borderRadius: BorderRadius.circular(3.w),
                            border: Border.all(
                              color: _fulfillment == f ? Ax.orange : Colors.transparent,
                              width: 1.6,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                f == 'delivery'
                                    ? Icons.delivery_dining_rounded
                                    : Icons.storefront_rounded,
                                size: 16.sp,
                                color: _fulfillment == f ? Ax.orangeText : NexusPalette.muted,
                              ),
                              SizedBox(width: 2.w),
                              Text(
                                f == 'delivery'
                                    ? L.t('Delivery', 'توصيل')
                                    : L.t('Pickup', 'استلام'),
                                style: TextStyle(
                                  fontSize: 15.sp,
                                  fontWeight: FontWeight.w800,
                                  color: _fulfillment == f ? Ax.orangeText : NexusPalette.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (f == 'delivery') SizedBox(width: 3.w),
                  ],
                ],
              ),
              SizedBox(height: 1.6.h),
            ],
            if (_fulfillment == 'delivery')
              _field(
                _address,
                L.t('Delivery address', 'عنوان التوصيل'),
                lines: 2,
              )
            else
              Container(
                margin: EdgeInsets.only(bottom: 1.4.h),
                padding: EdgeInsets.all(3.5.w),
                decoration: BoxDecoration(
                  color: NexusPalette.fill,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.place_rounded, size: 16.sp, color: Ax.orangeText),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Text(
                        L.t('Pick up from: ${widget.vendor.pickupAddress}',
                            'الاستلام من: ${widget.vendor.pickupAddress}'),
                        style: TextStyle(fontSize: 14.sp, color: NexusPalette.ink, height: 1.5),
                      ),
                    ),
                  ],
                ),
              ),
            if (widget.vendor.prepMinutes > 0)
              Padding(
                padding: EdgeInsets.only(bottom: 1.4.h),
                child: Row(
                  children: [
                    Icon(Icons.timer_outlined, size: 15.sp, color: NexusPalette.muted),
                    SizedBox(width: 2.w),
                    Text(
                      L.t('Ready in about ${widget.vendor.prepMinutes} min',
                          'بيجهز خلال حوالي ${widget.vendor.prepMinutes} دقيقة'),
                      style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
                    ),
                  ],
                ),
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

            if (matches.isNotEmpty) ...[
              SizedBox(height: 1.2.h),
              Container(
                padding: EdgeInsets.all(3.5.w),
                decoration: BoxDecoration(
                  color: Ax.dangerBg,
                  borderRadius: BorderRadius.circular(3.w),
                  border: Border.all(color: Ax.danger, width: 1.6),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, size: 18.sp, color: Ax.danger),
                        SizedBox(width: 2.w),
                        Expanded(
                          child: Text(
                            L.t('Allergy warning', 'تنبيه حساسية'),
                            style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.danger),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      L.t('This dish contains or mentions: ${matches.join('، ')} — which is on your allergy list.',
                          'هالصنف فيه أو مذكور فيه: ${matches.join('، ')} — وهاد موجود بقائمة حساسيتك.'),
                      style: TextStyle(fontSize: 14.sp, color: Ax.danger, height: 1.45, fontWeight: FontWeight.w700),
                    ),
                    CheckboxListTile(
                      value: _allergyOk,
                      onChanged: (v) => setState(() => _allergyOk = v ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      activeColor: Ax.danger,
                      title: Text(
                        L.t('I understand and want to continue', 'فاهم وبدي أكمل'),
                        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900, color: Ax.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (_blocked() case final why?) ...[
              SizedBox(height: 1.2.h),
              Container(
                padding: EdgeInsets.all(3.5.w),
                decoration: BoxDecoration(
                  color: Ax.warnBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: Row(
                  children: [
                    Icon(Icons.schedule_rounded, size: 16.sp, color: Ax.warn),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Text(
                        why,
                        style: TextStyle(fontSize: 14.sp, color: Ax.warn, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ],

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
              onTap: _sending || _blocked() != null || (matches.isNotEmpty && !_allergyOk)
                  ? null
                  : _place,
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 1.9.h),
                decoration: BoxDecoration(
                  color: _sending ? NexusPalette.faint : NexusPalette.brand,
                  borderRadius: BorderRadius.circular(99),
                ),
                alignment: Alignment.center,
                child: Text(
                  // Rounded to one place, not to a whole dinar: a 4.5 JD
                  // dish read "5 JD" on the button that confirms the price.
                  _sending
                      ? L.t('Sending…', 'جاري الإرسال…')
                      : L.t(
                          'Order · ${_sheetMoney(total)} JD',
                          'اطلب · ${_sheetMoney(total)} د.أ',
                        ),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    // Navy: white on this orange is 2.8:1.
                    color: _sending ? Ax.inkSoft : Ax.onOrange,
                  ),
                ),
              ),
            ),
            SizedBox(height: 1.h),
            Text(
              _fulfillment == 'pickup'
                  ? L.t('Cash on pickup', 'نقداً عند الاستلام')
                  : L.t('Cash on delivery', 'نقداً عند التوصيل'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
            ),
          ],
        ),
      ),
    );
  }

  static String _sheetMoney(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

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
    if (_blocked() case final why?) {
      setState(() => _error = why);
      return;
    }
    final pickup = _fulfillment == 'pickup';
    if (!pickup && address.isEmpty) {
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
      unitPrice: _unitPrice,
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
      address: pickup
          ? L.t('Pickup: ${widget.vendor.pickupAddress}',
              'استلام: ${widget.vendor.pickupAddress}')
          : address,
      fulfillment: _fulfillment,
      paymentMethod: 'cash',
      offerId: widget.offer?.id ?? '',
      allergyMatches: mealAllergyMatches(me.allergies, [widget.product]),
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
    // isLive, not just isActive: a kitchen still in its activation journey
    // (pending_setup / pending_review) stays out of the market.
    final vendors = {
      for (final v in vs.docs.map((d) => MealVendor.fromMap(d.id, d.data())))
        if (v.isLive) v.id: v,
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
    // isLive, not just isActive: a kitchen still in its activation journey
    // (pending_setup / pending_review) stays out of the market.
    final vendors = {
      for (final v in vs.docs.map((d) => MealVendor.fromMap(d.id, d.data())))
        if (v.isLive) v.id: v,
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


// ── Closing offers ────────────────────────────────────────────────────────────

/// Live limited offers from live kitchens: price, portions left, the time it
/// ends, and whether delivery or pickup applies. Filtered on the device by
/// time; the server refuses anything that slipped past it.
final _liveOffersProvider = StreamProvider.autoDispose<List<(VendorOffer, MealVendor)>>((ref) {
  final db = FirebaseFirestore.instance;
  return db
      .collection('vendorOffers')
      .where('active', isEqualTo: true)
      .snapshots()
      .asyncMap((q) async {
        final now = DateTime.now();
        final offers = q.docs
            .map((d) => VendorOffer.fromMap(d.id, d.data()))
            .where((o) => o.liveAt(now))
            .toList();
        if (offers.isEmpty) return <(VendorOffer, MealVendor)>[];
        final ids = offers.map((o) => o.vendorId).toSet();
        final vendors = <String, MealVendor>{};
        for (final id in ids) {
          final v = await db.collection('vendors').doc(id).get();
          if (v.exists) vendors[id] = MealVendor.fromMap(v.id, v.data()!);
        }
        return [
          for (final o in offers)
            if (vendors[o.vendorId]?.isLive == true) (o, vendors[o.vendorId]!),
        ]..sort((a, b) => a.$1.endsAt!.compareTo(b.$1.endsAt!));
      });
});

class _ClosingOffersStrip extends ConsumerWidget {
  const _ClosingOffersStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(_liveOffersProvider).asData?.value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    String hm(DateTime t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: EdgeInsets.only(bottom: 2.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.local_offer_rounded, color: Ax.orange, size: 17.sp),
              SizedBox(width: 2.w),
              Text(
                L.t('Closing offers', 'عروض قبل الإغلاق'),
                style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Ax.ink),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          SizedBox(
            height: 16.h,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: list.length,
              separatorBuilder: (_, _) => SizedBox(width: 3.w),
              itemBuilder: (_, i) {
                final (o, v) = list[i];
                return GestureDetector(
                  onTap: () async {
                    final d = await FirebaseFirestore.instance
                        .collection('vendorProducts')
                        .doc(o.productId)
                        .get();
                    if (!d.exists || !context.mounted) return;
                    await MealOrderSheet.showFor(
                      context,
                      product: VendorProduct.fromMap(d.id, d.data()!),
                      vendor: v,
                      offer: o,
                    );
                  },
                  child: Container(
                    width: 62.w,
                    padding: EdgeInsets.all(3.5.w),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(4.w),
                      border: Border.all(color: Ax.orange, width: 1.4),
                      boxShadow: Ax.cardShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(o.productName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
                        Text(v.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
                        const Spacer(),
                        Row(
                          children: [
                            Text('${o.price.toStringAsFixed(2)} ${L.t('JD', 'د.أ')}',
                                style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Ax.orangeText)),
                            SizedBox(width: 2.w),
                            Text(o.originalPrice.toStringAsFixed(2),
                                style: TextStyle(
                                  fontSize: 12.5.sp,
                                  color: Ax.muted,
                                  decoration: TextDecoration.lineThrough,
                                )),
                          ],
                        ),
                        SizedBox(height: 0.4.h),
                        Text(
                          [
                            L.t('${o.remaining} left', 'باقي ${o.remaining}'),
                            L.t('until ${hm(o.endsAt!)}', 'لحد ${hm(o.endsAt!)}'),
                            if (o.deliveryEnabled && v.deliveryEnabled) L.t('delivery', 'توصيل'),
                            if (o.pickupEnabled && v.pickupEnabled) L.t('pickup', 'استلام'),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5.sp, color: Ax.inkSoft, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}


// ── Weekly bundle ─────────────────────────────────────────────────────────────

/// Ordering a weekly bundle ("5 lunches a week"): the player picks a dish for
/// each day they want, exactly [VendorProduct.bundleMeals] days out of the
/// next 7 open days. One order for the week, paid in cash once; days can be
/// swapped or skipped later from «طلباتي» until that day's last-order time.
class MealBundleSheet extends ConsumerStatefulWidget {
  const MealBundleSheet({super.key, required this.bundle, required this.vendor});

  final VendorProduct bundle;
  final MealVendor vendor;

  @override
  ConsumerState<MealBundleSheet> createState() => _MealBundleSheetState();
}

class _MealBundleSheetState extends ConsumerState<MealBundleSheet> {
  final _address = TextEditingController();
  final _note = TextEditingController();
  late String _fulfillment =
      widget.vendor.deliveryEnabled || !widget.vendor.pickupEnabled ? 'delivery' : 'pickup';
  DateTime _start = DateTime.now().add(const Duration(days: 1));
  final Map<String, String> _pick = {}; // dateKey → productId
  bool _allergyOk = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  List<DateTime> get _days {
    final open = widget.vendor.openDays;
    final d0 = DateTime(_start.year, _start.month, _start.day);
    return [
      for (var i = 0; i < 7; i++)
        if (open.isEmpty || open.contains(d0.add(Duration(days: i)).weekday)) d0.add(Duration(days: i)),
    ];
  }

  List<VendorProduct> _choices(List<VendorProduct> menu) {
    final ids = widget.bundle.bundleChoices;
    return menu
        .where((p) => !p.isBundle && p.durationDays <= 1 && (ids.isEmpty || ids.contains(p.id)))
        .toList();
  }

  String _dayName(DateTime d) {
    const ar = ['', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    const en = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${L.isAr ? ar[d.weekday] : en[d.weekday]} ${d.day}/${d.month}';
  }

  Future<void> _place(List<VendorProduct> choices) async {
    final me = ref.read(_meProvider).asData?.value;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final need = widget.bundle.bundleMeals;
    if (uid == null || me == null) {
      return setState(() => _error = L.t('Please sign in again', 'سجّل دخولك مجدداً'));
    }
    if (_pick.length != need) {
      return setState(() => _error = L.t('Pick exactly $need days', 'اختار $need أيام بالضبط'));
    }
    final pickup = _fulfillment == 'pickup';
    if (!pickup && _address.text.trim().isEmpty) {
      return setState(() => _error = L.t('Delivery address is required', 'عنوان التوصيل مطلوب'));
    }
    final phone = (me.phone ?? '').trim();
    if (phone.isEmpty) {
      return setState(() => _error = L.t('Add a phone number to your profile first', 'ضيف رقم هاتف لحسابك أولاً'));
    }
    final byId = {for (final c in choices) c.id: c};
    final keys = _pick.keys.toList()..sort();
    final schedule = [
      for (final k in keys)
        MealBundleDay(date: k, productId: _pick[k]!, productName: byId[_pick[k]]?.name ?? ''),
    ];
    final picked = [for (final k in keys) if (byId[_pick[k]] != null) byId[_pick[k]]!];
    setState(() {
      _sending = true;
      _error = null;
    });
    final b = widget.bundle;
    final line = MealOrderLine(
      productId: b.id,
      productName: b.name,
      productImage: b.images.isNotEmpty ? b.images.first : '',
      kind: b.kind,
      durationDays: 7,
      calories: b.calories,
      unitPrice: b.price,
      quantity: 1,
    );
    final order = MealOrder(
      id: '',
      vendorId: b.vendorId,
      uid: uid,
      playerName: [me.firstName, me.lastName].where((s) => (s ?? '').trim().isNotEmpty).join(' ').trim(),
      phone: phone,
      address: pickup
          ? L.t('Pickup: ${widget.vendor.pickupAddress}', 'استلام: ${widget.vendor.pickupAddress}')
          : _address.text.trim(),
      note: _note.text.trim(),
      allergies: me.allergies.trim(),
      allergyMatches: mealAllergyMatches(me.allergies, picked),
      lines: [line],
      totalAmount: line.lineTotal,
      commission: line.lineTotal * widget.vendor.commissionPercent / 100,
      status: MealOrderStatus.placed,
      startDate: DateTime.parse(keys.first),
      fulfillment: _fulfillment,
      paymentMethod: 'cash',
      schedule: schedule,
    );
    try {
      await FirebaseFirestore.instance.collection('mealOrders').add(order.toMap());
      if (!mounted) return;
      Navigator.pop(context);
      AppSnackbar.success(context, L.t('Bundle sent to the kitchen', 'وصلت الباقة للمطبخ'));
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = L.t('Could not send the order', 'تعذّر إرسال الطلب');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final menu = ref.watch(vendorMenuProvider(widget.vendor.id)).asData?.value ?? const [];
    final choices = _choices(menu);
    final need = widget.bundle.bundleMeals;
    final me = ref.watch(_meProvider).asData?.value;
    final byId = {for (final c in choices) c.id: c};
    final matches = mealAllergyMatches(
      me?.allergies ?? '',
      [for (final id in _pick.values) if (byId[id] != null) byId[id]!],
    );
    final canSend = !_sending && widget.vendor.isLive && (matches.isEmpty || _allergyOk);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: 90.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
          children: [
            Text(widget.bundle.name,
                style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            Text(
              L.t('Pick $need days and a dish for each · ${widget.bundle.price.toStringAsFixed(2)} JD for the week, cash',
                  'اختار $need أيام ووجبة لكل يوم · ${widget.bundle.price.toStringAsFixed(2)} د.أ للأسبوع، نقداً'),
              style: TextStyle(fontSize: 13.5.sp, color: Ax.muted, height: 1.4),
            ),
            SizedBox(height: 1.4.h),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.event_rounded, color: Ax.orange, size: 19.sp),
              title: Text(L.t('Week starts', 'بتبلش الأسبوع'),
                  style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
              trailing: Text(_dayName(_start),
                  style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
              onTap: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  initialDate: _start,
                  firstDate: now,
                  lastDate: now.add(const Duration(days: 30)),
                );
                if (d != null) {
                  setState(() {
                    _start = d;
                    _pick.clear();
                  });
                }
              },
            ),
            Text(L.t('${_pick.length} of $need picked', 'اخترت ${_pick.length} من $need'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: _pick.length == need ? Ax.goodText : Ax.orangeText,
                )),
            SizedBox(height: 0.8.h),
            for (final d in _days) _dayRow(d, choices, need),
            SizedBox(height: 1.4.h),
            if (widget.vendor.deliveryEnabled && widget.vendor.pickupEnabled)
              Wrap(spacing: 2.w, children: [
                for (final f in const ['delivery', 'pickup'])
                  ChoiceChip(
                    label: Text(f == 'delivery' ? L.t('Delivery', 'توصيل') : L.t('Pickup', 'استلام')),
                    selected: _fulfillment == f,
                    selectedColor: Ax.orangeBg,
                    onSelected: (_) => setState(() => _fulfillment = f),
                  ),
              ]),
            if (_fulfillment == 'delivery')
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: TextField(
                  controller: _address,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: L.t('Delivery address', 'عنوان التوصيل'),
                    filled: true,
                    fillColor: Ax.fill,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              )
            else
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: Text(
                  L.t('Pick up from: ${widget.vendor.pickupAddress}', 'الاستلام من: ${widget.vendor.pickupAddress}'),
                  style: TextStyle(fontSize: 14.sp, color: Ax.inkSoft),
                ),
              ),
            if (matches.isNotEmpty)
              Container(
                margin: EdgeInsets.only(top: 1.4.h),
                padding: EdgeInsets.all(3.5.w),
                decoration: BoxDecoration(
                  color: Ax.dangerBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Ax.danger, width: 1.6),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    L.t('Allergy warning: ${matches.join('، ')} is in your picks',
                        'تنبيه حساسية: ${matches.join('، ')} موجود باختياراتك'),
                    style: TextStyle(fontSize: 14.sp, color: Ax.danger, fontWeight: FontWeight.w900),
                  ),
                  CheckboxListTile(
                    value: _allergyOk,
                    onChanged: (v) => setState(() => _allergyOk = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    activeColor: Ax.danger,
                    title: Text(L.t('I understand and want to continue', 'فاهم وبدي أكمل'),
                        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
                  ),
                ]),
              ),
            if (_error != null)
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: Text(_error!, style: TextStyle(fontSize: 14.sp, color: Ax.danger, fontWeight: FontWeight.w800)),
              ),
            SizedBox(height: 2.h),
            SizedBox(
              height: 6.4.h,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Ax.orange,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
                ),
                onPressed: canSend ? () => _place(choices) : null,
                child: Text(
                  _sending
                      ? L.t('Sending…', 'جاري الإرسال…')
                      : L.t('Order the week · ${widget.bundle.price.toStringAsFixed(2)} JD',
                          'اطلب الأسبوع · ${widget.bundle.price.toStringAsFixed(2)} د.أ'),
                  style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Ax.onOrange),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dayRow(DateTime d, List<VendorProduct> choices, int need) {
    final key = mealVendorDayKey(d);
    final picked = _pick[key];
    return Padding(
      padding: EdgeInsets.only(bottom: 0.8.h),
      child: Row(children: [
        SizedBox(
          width: 26.w,
          child: Text(_dayName(d),
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
        ),
        Expanded(
          child: DropdownButtonFormField<String>(
            // Keyed on the pick so a refused choice snaps back to what is
            // actually stored.
            key: ValueKey('$key-$picked'),
            initialValue: picked,
            isExpanded: true,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: picked == null ? Ax.fill : Ax.orangeBg,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            ),
            hint: Text(L.t('No meal', 'بدون'), style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
            items: [
              DropdownMenuItem<String>(
                value: '',
                child: Text(L.t('No meal', 'بدون'), style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
              ),
              for (final c in choices)
                DropdownMenuItem<String>(
                  value: c.id,
                  child: Text(c.name, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5.sp)),
                ),
            ],
            onChanged: (id) => setState(() {
              if (id == null || id.isEmpty) {
                _pick.remove(key);
              } else if (_pick.containsKey(key) || _pick.length < need) {
                _pick[key] = id;
              } else {
                _error = L.t('You already picked $need days — clear one first',
                    'اخترت $need أيام — شيل يوم أول');
              }
            }),
          ),
        ),
      ]),
    );
  }
}
