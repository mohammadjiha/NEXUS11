part of '../food_search_screen.dart';

extension _FoodSearchScreenStateSortedResults on _FoodSearchScreenState {
  List<FoodModel> get _sortedResults {
    if (_showFavoritesOnly) {
       final favs = ref.watch(favoriteFoodsProvider);
       final list = _filter.apply(List<FoodModel>.from(favs));
       final query = _searchController.text.toLowerCase().trim();
       if (query.isNotEmpty) {
           list.removeWhere((f) => !f.name.toLowerCase().contains(query) && 
                                   !(f.nameAr?.toLowerCase().contains(query) ?? false));
       }
       if (_sortOption == SortOption.caloriesLowToHigh) {
         list.sort((a, b) => a.calories.compareTo(b.calories));
       } else if (_sortOption == SortOption.caloriesHighToLow) {
         list.sort((a, b) => b.calories.compareTo(a.calories));
       }
       return list;
    }

    final filtered = _filter.apply(_searchResults);
    if (_sortOption == SortOption.none) return filtered;
    final list = List<FoodModel>.from(filtered);
    if (_sortOption == SortOption.caloriesLowToHigh) {
      list.sort((a, b) => a.calories.compareTo(b.calories));
    } else {
      list.sort((a, b) => b.calories.compareTo(a.calories));
    }
    return list;
  }

  void _onScroll() {
    if (!_scrollController.hasClients ||
        _isLoading ||
        _isLoadingMore ||
        !_hasMore) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 450) {
      _loadMore();
    }
  }

  void _onSearchChanged() {
    final query = _searchController.text.toLowerCase().trim();
    if (query.isEmpty) {
      _loadTopPicks();
      return;
    }

    _searchFoods(query);
  }

  Future<void> _loadTopPicks() async {
    final run = ++_searchRun;
    _rebuild(() {
      _isLoading = true;
      _isLoadingMore = false;
      _hasMore = true;
      _lastPage = null;
      _errorMessage = null;
    });
    try {
      final repo = ref.read(foodRepositoryProvider);
      final page = _filter.isEmpty
          ? await repo.topPicks()
          : await repo.browse(_filter);
      if (!mounted || run != _searchRun) return;
      _rebuild(() {
        _searchResults = page.foods;
        _lastPage = page;
        _hasMore = page.hasMore;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || run != _searchRun) return;
      _rebuild(() {
        _errorMessage = 'error_load_foods_firebase'.tr(context);
        _isLoading = false;
      });
    }
  }

  Future<void> _searchFoods(String query) async {
    final run = ++_searchRun;
    _rebuild(() {
      _isLoading = true;
      _isLoadingMore = false;
      _hasMore = true;
      _lastPage = null;
      _errorMessage = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted || run != _searchRun) return;

    try {
      final page = await ref
          .read(foodRepositoryProvider)
          .search(query);
      if (!mounted || run != _searchRun) return;
      _rebuild(() {
        _searchResults = page.foods;
        _lastPage = page;
        _hasMore = page.hasMore;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || run != _searchRun) return;
      _rebuild(() {
        _errorMessage = 'error_search_failed_firebase'.tr(context);
        _isLoading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final lastDocument = _lastPage?.lastDocument;
    if (lastDocument == null) return;

    final run = _searchRun;
    _rebuild(() => _isLoadingMore = true);
    try {
      final query = _searchController.text.trim();
      final page = query.isEmpty
          ? _filter.isEmpty
                ? await ref
                      .read(foodRepositoryProvider)
                      .topPicks(startAfter: lastDocument)
                : await ref
                      .read(foodRepositoryProvider)
                      .browse(_filter, startAfter: lastDocument)
          : await ref
                .read(foodRepositoryProvider)
                .search(query, startAfter: lastDocument);
      if (!mounted || run != _searchRun) return;
      _rebuild(() {
        _searchResults = [..._searchResults, ...page.foods];
        _lastPage = page;
        _hasMore = page.hasMore;
        _isLoadingMore = false;
      });
    } catch (caught) {
      logIgnoredError(caught, 'nutrition.food_search_screen');
      if (!mounted || run != _searchRun) return;
      _rebuild(() {
        _isLoadingMore = false;
        _hasMore = false;
      });
    }
  }

  /// Circular icon button on the page fill.
  Widget _roundButton(DuoIcon icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: const BoxDecoration(color: _kFill, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: 17.sp, color: _kInk),
      ),
    );
  }

  /// Centred icon + line of text, for "nothing found" and for errors.
  ///
  /// Both used to be a bare grey sentence floating in the middle of an empty
  /// screen, with nothing to anchor it.
  Widget _buildMessage(DuoIcon icon, String text) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(9.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 20.w,
              height: 20.w,
              decoration: BoxDecoration(
                color: _kFill,
                borderRadius: BorderRadius.circular(6.w),
              ),
              alignment: Alignment.center,
              child: AppGlyph(icon, size: 28.sp, color: Ax.faint),
            ),
            SizedBox(height: 2.5.h),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: _kMuted,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilters(BuildContext context) {
    // Hand-built instead of a FilterChip: the Material chip brings its own
    // border, ripple and 4dp corner radius, and fighting all three to reach a
    // borderless pill cost more code than drawing the pill.
    final on = _showFavoritesOnly;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 5.w),
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _rebuild(() => _showFavoritesOnly = !on),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: on ? kBrandOrange : _kFill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppGlyph(
                    on ? PhosphorIconsDuotone.star : PhosphorIconsDuotone.star,
                    size: 15.sp,
                    color: on ? Colors.white : _kMuted,
                  ),
                  SizedBox(width: 1.5.w),
                  Text(
                    'favorites_only'.tr(context),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: on ? Colors.white : _kMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          // A food the library lacks: the player suggests it, sees it in their
          // own search at once, and everyone gets it once a super admin
          // approves it.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _openSuggest,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: Ax.orangeBg,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppGlyph(PhosphorIconsDuotone.plus, size: 15.sp, color: Ax.orangeText),
                  SizedBox(width: 1.w),
                  Text(
                    L.t('Suggest a food', 'اقترح طعام'),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.orangeText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A new category or include-filter changes what the server should send,
  /// so the list reloads; a shelf or an allergen only narrows what's loaded.
  void _setFilter(FoodFilter next) {
    final reload =
        next.category != _filter.category ||
        (next.category == null &&
            next.includeTags.firstOrNull != _filter.includeTags.firstOrNull) ||
        (next.isEmpty != _filter.isEmpty);
    _rebuild(() => _filter = next);
    if (reload && _searchController.text.trim().isEmpty && !_showFavoritesOnly) {
      _loadTopPicks();
    }
  }

  Future<void> _openSuggest() async {
    // The root navigator: this screen lives in the nutrition tab's own
    // navigator, and the form should cover the bottom bar like the scanners.
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            SuggestFoodScreen(initialName: _searchController.text.trim()),
      ),
    );
    if (!mounted) return;
    // A sent suggestion is now in the player's own list; show it.
    final q = _searchController.text.trim();
    await (q.isEmpty ? _loadTopPicks() : _searchFoods(q));
  }

  Widget _buildSearchBox(BuildContext context) {
    final hasText = _searchController.text.isNotEmpty;
    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 2.h),
      padding: EdgeInsetsDirectional.fromSTEB(4.w, 1.6.h, 2.w, 1.6.h),
      decoration: BoxDecoration(
        // Fill, no shadow — the shadow was the last raised surface left on
        // this page and made the field float above cards that don't.
        color: _kFill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        children: [
          AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: _kMuted, size: 20.sp),
          SizedBox(width: 3.w),
          Expanded(
            child: Directionality(
              // Auto-flip text direction as user types Arabic/English
              textDirection:
                  FoodRepository.isArabicQuery(_searchController.text)
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: TextField(
                controller: _searchController,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                  color: _kInk,
                ),
                decoration: InputDecoration(
                  hintText: 'search_food_brand_scan'.tr(context),
                  hintStyle: TextStyle(
                    color: Ax.faint,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                  ),
                  // MUST stay false. AppTheme's global inputDecorationTheme
                  // sets `filled: true` with a WHITE fillColor; inheriting it
                  // here would paint a solid white block over this field's
                  // own #F5F5F7 pill.
                  filled: false,
                  // All states none — otherwise the theme's focusedBorder
                  // shows an underline while typing.
                  border: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
          // Clear button. Without one, emptying a long query on a phone meant
          // holding backspace — and clearing it is what returns the top picks.
          if (hasText)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _searchController.clear(),
              child: Padding(
                padding: EdgeInsets.all(2.w),
                child: AppGlyph(
                  PhosphorIconsDuotone.xCircle,
                  size: 17.sp,
                  color: Ax.faint,
                ),
              ),
            )
          else
            SizedBox(width: 2.w),
        ],
      ),
    );
  }
}
