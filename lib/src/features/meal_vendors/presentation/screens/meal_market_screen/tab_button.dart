part of '../meal_market_screen.dart';

extension _MealMarketScreenStateTabButton on _MealMarketScreenState {
  Widget _tabButton(int index, IconData icon, String label) {
    final on = _tab == index;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _rebuild(() => _tab = index),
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
                            'from ${_MealMarketScreenState._money(k.cheapest)} JD',
                            'من ${_MealMarketScreenState._money(k.cheapest)} د.أ',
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

        final q = _MealMarketScreenState._norm(_query);
        final sorted = rows.where((r) {
          final p = r.product;
          if (chip == 'fav' && !favs.contains(p.id)) return false;
          if (chip != 'all' && chip != 'fav' && p.category.trim() != chip) return false;
          if (q.isEmpty) return true;
          return _MealMarketScreenState._norm('${p.name} ${r.vendor.name} ${p.category} ${p.ingredients}').contains(q);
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
      onChanged: (v) => debounceSetState(this, () => _rebuild(() => _query = v)),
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
                  _rebuild(() => _query = '');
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
          onTap: () => _rebuild(() => _chip = id),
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
}
