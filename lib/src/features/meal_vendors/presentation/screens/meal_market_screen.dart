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
part 'meal_market_screen/tab_button.dart';
part 'meal_market_screen/target_banner.dart';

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

  static String _money(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

  // ── Tab 2: ranked against the plan ──────────────────────────────────────

  /// Said in words, not as a percentage. "92% match" means nothing to
  /// somebody holding a plan; "180 kcal over" is actionable.
  static String _matchText(int diff) => diff.abs() <= 50
      ? L.t('Matches your plan', 'مطابقة لخطّتك')
      : diff > 0
      ? L.t('$diff kcal over your plan', 'أعلى من خطّتك بـ$diff سعرة')
      : L.t('${-diff} kcal under your plan', 'أقل من خطّتك بـ${-diff} سعرة');

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
