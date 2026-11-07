part of '../meal_detail_screen.dart';

extension _MealDetailScreenStateChosen on _MealDetailScreenState {
  List<ProductOption> get _chosen =>
      product.options.where((o) => _picked.contains(o.name)).toList();

  /// Calories with the ticked extras counted in.
  ///
  /// This is the number the match line reads, not the listing's own. A player
  /// who adds 300 kcal of extras and still sees "matches your plan" has been
  /// told something false by the one feature that was supposed to be true.
  int get _liveCalories =>
      product.calories + _chosen.fold<int>(0, (s, o) => s + o.calories);

  double get _livePrice =>
      product.price + _chosen.fold<double>(0, (s, o) => s + o.price);

  /// White card on the grey ground.
  ///
  /// The first version laid every section straight onto the background as
  /// plain text, which gave the screen no rhythm: eight headings and eight
  /// paragraphs with nothing saying where one ended. Cards are what the
  /// reference design uses and what the rest of this app already does.
  Widget _card(Widget child) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(4.5.w),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(5.w),
      boxShadow: Hp.cardShadow,
    ),
    child: child,
  );

  // ── Header ──────────────────────────────────────────────────────────────

  /// WHY THE HEADER NEVER COLLAPSES TO NOTHING
  /// ─────────────────────────────────────────
  /// It used to set expandedHeight to 0 when a listing had no photo, which is
  /// the normal case for a kitchen on its first day. The result on a real
  /// device was a screen that began with a title hanging in white space,
  /// reading as a page that had failed to load rather than a menu item.
  ///
  /// A kitchen-coloured band with the dish's own initial is not a photo, but
  /// it is deliberate — it fills the space, it identifies the kitchen, and it
  /// never looks broken.
  Widget _appBar(BuildContext context) {
    final photo = product.images.isNotEmpty ? product.images.first : '';
    return SliverAppBar(
      pinned: true,
      expandedHeight: 30.h,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      actions: [
        Padding(
          padding: EdgeInsetsDirectional.only(end: 3.w),
          child: Center(
            child: MealFavoriteHeart(productId: product.id, onImage: true),
          ),
        ),
      ],
      leading: Padding(
        padding: EdgeInsets.all(2.w),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).maybePop(),
          child: Container(
            decoration: BoxDecoration(
              // Carries its own ground: it sits over a photograph on some
              // listings and a colour band on others.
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
            photo.isEmpty
                ? _headerFallback()
                : CachedNetworkImage(
                    imageUrl: photo,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => _headerFallback(),
                    errorWidget: (_, _, _) => _headerFallback(),
                  ),
            // Shade under the back button, and a soft fall-off into the page.
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.5, 1.0],
                    colors: [
                      Hp.ink.withValues(alpha: 0.25),
                      Hp.ink.withValues(alpha: 0.0),
                      Hp.ink.withValues(alpha: 0.30),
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

  Widget _headerFallback() => Container(
    color: VendorAvatar.colourFor(vendor.id).withValues(alpha: 0.85),
    alignment: Alignment.center,
    child: Icon(
      Icons.restaurant_menu_rounded,
      size: 34.sp,
      color: Colors.white.withValues(alpha: 0.35),
    ),
  );

  /// WHY THE PRICE IS ON ITS OWN LINE
  /// ────────────────────────────────
  /// It used to share a row with the name. In Arabic a dish called
  /// "صدر دجاج مشوي مع أرز" fills that row, and the price was pushed against
  /// it with nothing between them — the two read as one run-on string. The
  /// name gets the full width; the price gets its own weight underneath.
  Widget _titleAndPrice() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        product.name,
        style: TextStyle(
          fontSize: 22.sp,
          fontWeight: FontWeight.w900,
          color: Hp.ink,
          letterSpacing: -0.6,
          height: 1.22,
        ),
      ),
      SizedBox(height: 0.8.h),
      // Who is cooking it, right under the name — the full kitchen card is
      // at the bottom, but the question "from where?" comes first.
      Row(
        children: [
          VendorAvatar(
            name: vendor.name,
            vendorId: vendor.id,
            logoUrl: vendor.logoUrl,
            size: 6.w,
            radiusFactor: 0.3,
          ),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(
              '${vendor.name} · ${product.kind.labelFor(L.isAr)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w700,
                color: Hp.muted,
              ),
            ),
          ),
        ],
      ),
      SizedBox(height: 1.4.h),
      Row(
        children: [
          // Deep orange: #F97316 as text on this ground is 2.8:1.
          Text(
            '${_MealDetailScreenState._money(_livePrice)} ${L.t('JD', 'د.أ')}',
            style: TextStyle(
              fontSize: 22.sp,
              fontWeight: FontWeight.w900,
              color: Hp.orangeText,
              height: 1.1,
            ),
          ),
          // A monthly box priced once is meaningless next to a single
          // meal until it is divided. The kitchen prices the whole thing;
          // the player compares per day.
          if (product.durationDays > 1) ...[
            SizedBox(width: 2.5.w),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: 2.6.w,
                vertical: 0.5.h,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(99),
                boxShadow: Hp.cardShadow,
              ),
              child: Text(
                L.t(
                  '${_MealDetailScreenState._money(product.pricePerDay)} / day',
                  '${_MealDetailScreenState._money(product.pricePerDay)} / اليوم',
                ),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.inkSoft,
                ),
              ),
            ),
          ],
        ],
      ),
    ],
  );

  Widget _matchLine() {
    // Reads _liveCalories, not the listing's own: ticking 300 kcal of extras
    // must move this line, or it is telling the player something false at the
    // exact moment they are changing the thing it describes.
    final calories = _liveCalories;
    if (targetCalories <= 0) {
      return Text(
        L.t(
          'No coach plan yet — meals are not ranked',
          'ما في خطة كوتش بعد — الوجبات غير مرتّبة',
        ),
        style: TextStyle(fontSize: 13.5.sp, color: Hp.muted),
      );
    }
    final diff = calories - targetCalories;
    final close = diff.abs() <= 50;
    // Green when it fits, amber when over, blue when under — the same
    // three the list cards use.
    final colour = close
        ? Hp.goodText
        : diff > 0
        ? Hp.warn
        : Hp.blueText;
    final ground = close
        ? Hp.goodBg
        : diff > 0
        ? Hp.warnBg
        : Hp.blueBg;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.3.h),
      decoration: BoxDecoration(
        color: ground,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Row(
        children: [
          Icon(
            close
                ? Icons.check_circle_rounded
                : diff > 0
                ? Icons.trending_up_rounded
                : Icons.trending_down_rounded,
            size: 16.sp,
            color: colour,
          ),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(
              close
                  ? L.t(
                      'Matches your plan — $targetCalories kcal a day',
                      'مطابقة لخطّتك — $targetCalories سعرة باليوم',
                    )
                  : diff > 0
                  ? L.t(
                      '$diff kcal over your $targetCalories kcal plan',
                      'أعلى من خطّتك ($targetCalories) بـ$diff سعرة',
                    )
                  : L.t(
                      '${-diff} kcal under your $targetCalories kcal plan',
                      'أقل من خطّتك ($targetCalories) بـ${-diff} سعرة',
                    ),
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w800,
                color: colour,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Macros ──────────────────────────────────────────────────────────────

  /// All four, per day.
  ///
  /// The card shows calories and protein because those are what a list is
  /// scanned for. Carbs and fat exist in the model and matter to anyone
  /// eating to a plan — leaving them out of the detail screen too would mean
  /// the kitchen types numbers nobody ever sees.
  /// WHY CALORIES ARE NOT ONE OF FOUR EQUAL BOXES
  /// ────────────────────────────────────────────
  /// They were, and on a real screen the number the whole feature is built
  /// around sat between carbs and fat at the same size, looking like an
  /// afterthought. Calories are what the coach's plan is written in and what
  /// the ranking sorts by; the other three are context for it.
  Widget _macros() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        L.t('Per day', 'لكل يوم'),
        style: TextStyle(
          fontSize: 13.sp,
          fontWeight: FontWeight.w700,
          color: Hp.muted,
        ),
      ),
      SizedBox(height: 0.8.h),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '$_liveCalories',
            style: TextStyle(
              fontSize: 34.sp,
              fontWeight: FontWeight.w900,
              color: Hp.orangeText,
              height: 1,
              letterSpacing: -1,
            ),
          ),
          SizedBox(width: 1.5.w),
          Padding(
            padding: EdgeInsets.only(bottom: 0.4.h),
            child: Text(
              L.t('kcal', 'سعرة'),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: Hp.muted,
              ),
            ),
          ),
        ],
      ),
      SizedBox(height: 1.8.h),
      Row(
        children: [
          _macro(
            '${_MealDetailScreenState._money(product.protein)}g',
            L.t('protein', 'بروتين'),
            Hp.blueText,
            Hp.blueBg,
          ),
          SizedBox(width: 2.w),
          _macro(
            '${_MealDetailScreenState._money(product.carbs)}g',
            L.t('carbs', 'كربوهيدرات'),
            Hp.warn,
            Hp.warnBg,
          ),
          SizedBox(width: 2.w),
          _macro(
            '${_MealDetailScreenState._money(product.fat)}g',
            L.t('fat', 'دهون'),
            Hp.danger,
            Hp.dangerBg,
          ),
        ],
      ),
    ],
  );

  Widget _macro(String value, String label, Color colour, Color ground) =>
      Expanded(
    child: Container(
      padding: EdgeInsets.symmetric(vertical: 1.5.h),
      decoration: BoxDecoration(
        color: ground,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 17.sp,
              fontWeight: FontWeight.w900,
              color: colour,
            ),
          ),
          SizedBox(height: 0.2.h),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: colour,
            ),
          ),
        ],
      ),
    ),
  );

  // ── What the price covers ───────────────────────────────────────────────

  /// Spelled out, because "weekly" alone does not say how many meals.
  ///
  /// A kitchen may sell a "weekly" box that runs five working days with two
  /// meals a day — the model allows exactly that — and a player who reads
  /// only the label would count on fourteen.
  /// WHAT THE PRICE COVERS, SAID ONCE
  /// ────────────────────────────────
  /// The first version printed the kind label ("وجبة") and then "وجبة واحدة"
  /// underneath it — the same fact twice, which on screen read as a bug. A
  /// single meal now says so in one line; only a plan that actually spans
  /// days or repeats gets the breakdown, because only then is there anything
  /// the label does not already say.
  Widget _whatYouGet() {
    final days = product.durationDays;
    final meals = product.mealsPerDay;
    final simple = days == 1 && meals == 1;
    return _section(
      L.t('What you get', 'شو بتاخد'),
      Column(
        children: [
          _row(Icons.local_dining_rounded, product.kind.labelFor(L.isAr)),
          if (!simple) ...[
            if (days > 1)
              _row(Icons.event_rounded, L.t('$days days', '$days يوم')),
            _row(
              Icons.restaurant_rounded,
              L.t(
                '$meals meals a day — ${days * meals} in total',
                '$meals وجبات باليوم — ${days * meals} بالمجموع',
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Description and ingredients in one card.
  ///
  /// They were two sections with two headings and two paragraphs, which is a
  /// lot of structure for what is usually one sentence each.
  Widget _about() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (product.description.trim().isNotEmpty) ...[
        Text(
          product.description,
          style: TextStyle(
            fontSize: 14.sp,
            height: 1.6,
            fontWeight: FontWeight.w500,
            color: Hp.ink,
          ),
        ),
        if (product.ingredients.trim().isNotEmpty) SizedBox(height: 1.2.h),
      ],
      if (product.ingredients.trim().isNotEmpty) ...[
        Text(
          L.t('Ingredients', 'المكوّنات'),
          style: TextStyle(
            fontSize: 15.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
          ),
        ),
        SizedBox(height: 0.5.h),
        Text(
          product.ingredients,
          style: TextStyle(
            fontSize: 14.sp,
            height: 1.6,
            fontWeight: FontWeight.w500,
            color: Hp.inkSoft,
          ),
        ),
      ],
    ],
  );

  /// The kitchen's paid extras.
  ///
  /// Every tick moves the price AND the calorie figure above — which is why
  /// they were given calories in the model at all. An add-on that only moved
  /// the price would let a player build something well past their plan while
  /// the match line kept saying it fitted.
  Widget _options() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        L.t('Add to it', 'ضيف عليها'),
        style: TextStyle(
          fontSize: 15.sp,
          fontWeight: FontWeight.w900,
          color: Hp.ink,
        ),
      ),
      SizedBox(height: 0.6.h),
      ...product.options.map((o) {
        final on = _picked.contains(o.name);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () =>
              _rebuild(() => on ? _picked.remove(o.name) : _picked.add(o.name)),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 0.9.h),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 6.5.w,
                  height: 6.5.w,
                  decoration: BoxDecoration(
                    color: on ? Hp.orange : Colors.white,
                    borderRadius: BorderRadius.circular(2.w),
                    border: Border.all(
                      color: on ? Hp.orange : Hp.faint,
                      width: 1.6,
                    ),
                  ),
                  child: on
                      ? Icon(Icons.check_rounded, size: 15.sp, color: Hp.ink)
                      : null,
                ),
                SizedBox(width: 2.5.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        o.name,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                      if (o.calories > 0)
                        Text(
                          L.t('+${o.calories} kcal', '+${o.calories} سعرة'),
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w600,
                            color: Hp.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  o.price > 0
                      ? '+${_MealDetailScreenState._money(o.price)} ${L.t('JD', 'د.أ')}'
                      : L.t('Free', 'مجاناً'),
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w800,
                    color: o.price > 0 ? Hp.orangeText : Hp.goodText,
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    ],
  );
}
