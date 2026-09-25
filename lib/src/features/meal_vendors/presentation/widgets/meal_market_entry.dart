import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';

/// The one way into the prepared-meals market, placed in four screens.
///
/// WHY ONE WIDGET AND NOT FOUR BUTTONS
/// ───────────────────────────────────
/// Four entry points were asked for: the coach's plan, the nutrition-source
/// picker, the player dashboard and meal tracking. Written four times, the
/// wording drifts, one of them keeps an old route after a rename, and the
/// gate below gets remembered in three places out of four. Written once, a
/// change lands in all four or in none.
///
/// WHY IT CAN HIDE ITSELF
/// ──────────────────────
/// A gym with no kitchen signed up yet would otherwise show "Prepared meals"
/// in four places, all of them leading to an empty list. The entry asks first
/// and renders nothing until there is something to order.
class MealMarketEntry extends ConsumerWidget {
  const MealMarketEntry({super.key, this.padding});

  /// Lets a host control its own spacing without this widget guessing.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(mealMarketAvailableProvider);

    // Silence is right for the player and wrong for whoever has to work out
    // why nothing appeared. Rendering nothing looks identical whether the
    // gate said no, threw, or was still loading — three different problems
    // wearing the same blank space, which is what made the first attempt to
    // explain an empty nutrition tab a guessing game.
    //
    // assert(() {...}()) runs in debug only: the analyzer strips the whole
    // block from a release build, so this costs the shipped app nothing.
    assert(() {
      debugPrint(
        'MealMarketEntry: '
        '${available.isLoading ? "LOADING" : available.hasError ? "ERROR ${available.error}" : "value=${available.asData?.value}"}',
      );
      return true;
    }());

    // Loading and error both render nothing. This is an optional shortcut, not
    // content — a skeleton or a red box for it would be louder than the thing
    // it stands in for, on four screens at once.
    if (available.asData?.value != true) return const SizedBox.shrink();

    return Padding(
      padding: padding ?? EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => context.push('/meal_market'),
        child: Container(
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: NexusPalette.brand.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(3.w),
            border: Border.all(
              color: NexusPalette.brand.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(
                  color: NexusPalette.brand,
                  borderRadius: BorderRadius.circular(2.6.w),
                ),
                alignment: Alignment.center,
                // Ink on brand, not white. White on #F97316 is 2.80:1 and
                // fails the 3:1 floor for icons; ink on the same orange is
                // 6.93:1.
                child: Icon(
                  Icons.restaurant_menu_rounded,
                  color: NexusPalette.ink,
                  size: 19.sp,
                ),
              ),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('Prepared meals', 'وجبات جاهزة'),
                      style: TextStyle(
                        fontSize: 15.5.sp,
                        fontWeight: FontWeight.w900,
                        color: NexusPalette.ink,
                        letterSpacing: -0.3,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      // Says what the screen does that a food-delivery app
                      // does not: it ranks against the player's own target.
                      L.t(
                        'Ranked against your calorie target',
                        'مرتّبة حسب هدف سعراتك',
                      ),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: NexusPalette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                // Carries matchTextDirection, so it mirrors in Arabic. The
                // _ios_ variants do not.
                Icons.arrow_forward_rounded,
                size: 16.sp,
                color: NexusPalette.brand,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// True when there is at least one kitchen switched on and at least one
/// listing switched on.
///
/// WHAT THIS DELIBERATELY DOES NOT CHECK
/// ─────────────────────────────────────
/// It does not verify that the active listing belongs to the active kitchen.
/// Doing that exactly means pulling every active product and intersecting —
/// the market screen's own query — which is a lot of reading for a widget
/// whose only job is to decide whether to draw itself.
///
/// The gap is one case: the only active listings all belong to paused
/// kitchens. Then this says yes and the market opens empty. That is the
/// screen's existing empty state, which reads "no kitchens are delivering
/// yet" — the honest message for exactly that situation. The gate is here to
/// avoid a dead entry on four screens in a gym that has no kitchens at all,
/// and it does that with two small reads.
///
/// Not autoDispose: four screens mount and unmount this at different times,
/// and a kept alive provider means one Firestore listener for all of them
/// instead of a new one each time a tab is opened.
final mealMarketAvailableProvider = StreamProvider<bool>((ref) {
  final db = FirebaseFirestore.instance;
  return db.collection('vendors').snapshots().asyncMap((vs) async {
    final anyVendor = vs.docs.any((d) => d.data()['isActive'] != false);

    // Counts, not conclusions. "The card did not show" can mean the vendors
    // read was refused, the collection was empty, every kitchen was paused,
    // or the products query came back empty — and every one of those looks
    // the same from the outside. Debug-only, like the block in build().
    // fromCache is the field that separates the two ways of seeing zero.
    //
    // Firestore answers a listen from its local cache the moment you subscribe
    // and only then goes to the server. On a device that cannot reach
    // Firestore — an emulator with no working network, say — the cached answer
    // is the ONLY answer, and an empty cache reports an empty collection with
    // no error at all. Counting documents cannot tell that apart from a
    // collection that is genuinely empty, which is how a seeded vendor and a
    // missing one produced the same log line.
    assert(() {
      debugPrint('MealMarketEntry gate: vendors=${vs.docs.length} '
          'active=${vs.docs.where((d) => d.data()['isActive'] != false).length} '
          'fromCache=${vs.metadata.isFromCache} '
          'pendingWrites=${vs.metadata.hasPendingWrites}');
      return true;
    }());

    if (!anyVendor) return false;

    final p = await db
        .collection('vendorProducts')
        .where('isActive', isEqualTo: true)
        .limit(1)
        .get();

    assert(() {
      debugPrint('MealMarketEntry gate: activeProducts=${p.docs.length}');
      return true;
    }());

    return p.docs.isNotEmpty;
  });
});
