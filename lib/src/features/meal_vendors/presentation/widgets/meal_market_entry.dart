import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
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

  /// The banner photograph.
  ///
  /// It lives under assets/images/meals/, which pubspec.yaml already declares
  /// as a directory — so dropping the file in needs no pubspec edit and no
  /// second `flutter pub get`. Named here once rather than inline, because a
  /// string literal buried in a build method is the kind of thing that gets
  /// renamed on disk and not in the code.
  static const bannerAsset = 'assets/images/meals/market_banner.webp';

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
        '${available.isLoading
            ? "LOADING"
            : available.hasError
            ? "ERROR ${available.error}"
            : "value=${available.asData?.value}"}',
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
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4.w),
          child: SizedBox(
            height: 20.h,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // ── The photograph ────────────────────────────────────────
                Image.asset(
                  bannerAsset,
                  fit: BoxFit.cover,
                  // The card must survive the asset being absent. Until the
                  // photograph is dropped in, and on any future rename, this
                  // falls back to the brand gradient instead of throwing a
                  // grey exception box onto four different screens.
                  errorBuilder: (_, _, _) => const _BannerFallback(),
                ),

                // ── The scrim ─────────────────────────────────────────────
                //
                // Not decoration. The text below is white, and white on an
                // arbitrary photograph has no guaranteed contrast — a bright
                // plate on a pale table would drop it to unreadable. This
                // darkens the bottom of the card to 0.72 black.
                //
                // 0.72 is measured, not picked. The worst case this has to
                // survive is somebody dropping in a pure white image: white
                // compositing to sRGB 0.28 has a relative luminance of 0.0636,
                // which puts white text at 8.2:1 — past the 4.5:1 floor with
                // room to spare. Going darker than this buys contrast nobody
                // needs and costs the food, which is the whole point of the
                // card. The top stays nearly clear.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x14000000),
                        Color(0x57000000),
                        Color(0xB8000000),
                      ],
                      stops: [0.0, 0.52, 1.0],
                    ),
                  ),
                ),

                // ── The words ─────────────────────────────────────────────
                Padding(
                  padding: EdgeInsets.fromLTRB(4.5.w, 3.w, 4.5.w, 3.5.w),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Eyebrow, top corner — the only element in the clear
                      // part of the image, so it carries its own solid ground
                      // rather than relying on the scrim.
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 2.6.w,
                          vertical: 0.5.h,
                        ),
                        decoration: BoxDecoration(
                          color: NexusPalette.brand,
                          borderRadius: BorderRadius.circular(10.w),
                        ),
                        child: Text(
                          L.t('NEW', 'جديد'),
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w900,
                            // Ink on brand, not white: white on #F97316 is
                            // 2.80:1 and fails; ink on it is 6.93:1.
                            color: NexusPalette.ink,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        L.t('Prepared meals, delivered', 'وجبات جاهزة توصلك'),
                        style: TextStyle(
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: -0.6,
                          height: 1.1,
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              // The one claim that separates this from an
                              // advertisement for a delivery app. An ad-shaped
                              // card that drops it loses the whole reason the
                              // feature lives inside a gym app.
                              L.t(
                                'Ranked against your calorie target',
                                'مرتّبة حسب هدف سعراتك اليومي',
                              ),
                              style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.88),
                                height: 1.35,
                              ),
                            ),
                          ),
                          SizedBox(width: 3.w),
                          // The call to action. White ground, ink text — the
                          // highest-contrast pair available over a photograph,
                          // and the only thing on the card shaped like a
                          // button.
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 3.4.w,
                              vertical: 0.8.h,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10.w),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  L.t('Order now', 'اطلب الآن'),
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w900,
                                    color: NexusPalette.ink,
                                  ),
                                ),
                                SizedBox(width: 1.4.w),
                                AppGlyph(
                                  // Carries matchTextDirection, so it mirrors
                                  // in Arabic. The _ios_ variants do not.
                                  PhosphorIconsDuotone.arrowRight, matchTextDirection: true,
                                  size: 13.sp,
                                  color: NexusPalette.brand,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Stands in for the banner photograph while it does not exist.
///
/// Deliberately not a grey box: this renders on up to four screens at once,
/// and an empty rectangle there reads as something failing to load rather
/// than as a placeholder.
class _BannerFallback extends StatelessWidget {
  const _BannerFallback();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Hp.blue, Hp.ink],
      ),
    ),
    child: Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: EdgeInsets.all(6.w),
        child: AppGlyph(
          PhosphorIconsDuotone.forkKnife,
          size: 30.sp,
          color: Colors.white.withValues(alpha: 0.22),
        ),
      ),
    ),
  );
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
      debugPrint(
        'MealMarketEntry gate: vendors=${vs.docs.length} '
        'active=${vs.docs.where((d) => d.data()['isActive'] != false).length} '
        'fromCache=${vs.metadata.isFromCache} '
        'pendingWrites=${vs.metadata.hasPendingWrites}',
      );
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
