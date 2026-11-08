part of '../meal_market_screen.dart';

extension _MealMarketScreenStateTargetBanner on _MealMarketScreenState {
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
        matchText: kcal > 0 ? _MealMarketScreenState._matchText(diff) : null,
        matchGood: score >= 0.9,
        matchOver: diff > 50,
      ),
    );
  }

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
