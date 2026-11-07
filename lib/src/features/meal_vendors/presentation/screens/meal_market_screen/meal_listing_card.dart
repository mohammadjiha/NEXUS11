part of '../meal_market_screen.dart';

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
        ? Hp.goodText
        : matchOver
        ? Hp.warn
        : Hp.blueText;
    final matchBg = matchGood
        ? Hp.goodBg
        : matchOver
        ? Hp.warnBg
        : Hp.blueBg;

    return Container(
      margin: EdgeInsets.only(bottom: 1.8.h),
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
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
                              color: Hp.ink,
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
                            color: Hp.orangeText,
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
                              color: Hp.muted,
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
                          Hp.orangeText,
                          Hp.orangeBg,
                        ),
                        _macroChip(
                          '${_money(p.protein)}g',
                          L.t('protein', 'بروتين'),
                          Hp.blueText,
                          Hp.blueBg,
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
                  color: Hp.danger,
                ),
                SizedBox(width: 1.5.w),
                Expanded(
                  child: Text(
                    p.allergens.join(L.t(', ', '، ')),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.danger,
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
