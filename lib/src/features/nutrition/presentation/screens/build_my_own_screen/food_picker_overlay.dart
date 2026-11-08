part of '../build_my_own_screen.dart';

/// Sort options for the food picker — mirrors the main food-search screen.
enum _PickerSort { none, caloriesLowToHigh, caloriesHighToLow }

class _FoodPickerOverlay extends ConsumerStatefulWidget {
  final String targetMeal;
  final VoidCallback onClose;
  final void Function(FoodModel) onAdd;

  const _FoodPickerOverlay({
    required this.targetMeal,
    required this.onClose,
    required this.onAdd,
  });

  @override
  ConsumerState<_FoodPickerOverlay> createState() => _FoodPickerOverlayState();
}

class _FoodPickerOverlayState extends ConsumerState<_FoodPickerOverlay> {
  final TextEditingController _searchController = TextEditingController();

  final ScrollController _scrollController = ScrollController();

  List<FoodModel> _searchResults = [];

  Timer? _debounce;

  final Set<String> _addedFoodIds = {};

  DocumentSnapshot<Map<String, dynamic>>? _lastDoc;

  bool _isLoading = false;

  bool _hasMore = true;

  String _currentQuery = '';

  _PickerSort _sortOption = _PickerSort.none;

  FoodFilter _filter = FoodFilter.none;

  /// Results with the active sort applied (the underlying list stays in
  /// relevance order so clearing the sort restores it).
  List<FoodModel> get _visibleResults {
    final filtered = _filter.apply(_searchResults);
    if (_sortOption == _PickerSort.none) return filtered;
    final list = List<FoodModel>.from(filtered);
    list.sort((a, b) => _sortOption == _PickerSort.caloriesLowToHigh
        ? a.calories.compareTo(b.calories)
        : b.calories.compareTo(a.calories));
    return list;
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _fetchFoods(); // Fetch initial default list
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      if (!_isLoading && _hasMore) {
        _fetchFoods(loadMore: true);
      }
    }
  }

  Future<void> _fetchFoods({bool loadMore = false}) async {
    if (_isLoading ||
        (!loadMore && _currentQuery.isEmpty && _searchResults.isNotEmpty)) {
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Goes through the SAME repository as the main food-search screen
      // instead of querying `foods` directly. That matters because the direct
      // query only ever hit the English `namePrefixes` index, so an Arabic
      // term like "بيض" matched nothing here while the search page (which
      // routes Arabic to `namePrefixesAr`, matches Arabic tags, and folds in
      // the user's own scanned products) returned a full list.
      final repo = ref.read(foodRepositoryProvider);
      final startAfter = loadMore ? _lastDoc : null;
      final page = _currentQuery.isNotEmpty
          ? await repo.search(_currentQuery, startAfter: startAfter)
          : _filter.isEmpty
          ? await repo.topPicks(startAfter: startAfter)
          : await repo.browse(_filter, startAfter: startAfter);

      if (!mounted) return;
      setState(() {
        if (loadMore) {
          _searchResults.addAll(page.foods);
        } else {
          _searchResults = page.foods;
        }
        _lastDoc = page.lastDocument;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      // Was a raw string (r'...'), so this never actually printed the
      // exception — just the literal text "$e". Debug-only, no user impact,
      // but worth fixing so this log is actually useful.
      debugPrint('Error fetching foods: $e');
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(AppDurations.searchDebounce, () {
      final q = query.trim();
      if (_currentQuery != q) {
        setState(() {
          _currentQuery = q;
          _lastDoc = null;
          _hasMore = true;
          _searchResults.clear();
        });
        _fetchFoods();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Hp.fill,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 1.h),
            child: Row(
              children: [
                GestureDetector(
                  onTap: widget.onClose,
                  child: Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: const BoxDecoration(
                      color: Hp.fill,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      size: 17.sp,
                      color: _kInk,
                    ),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(
                    // The meal name is stored in English ("Breakfast") and was printed
                    // raw into an Arabic title. Same localiser the meal cards use.
                    "${'add_to'.tr(context)}${localizeMealName(widget.targetMeal, Localizations.localeOf(context).languageCode)}",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: _kInk,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
                // Sort — same three options as the main food-search screen.
                GestureDetector(
                  onTap: _showSortSheet,
                  child: Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: BoxDecoration(
                      // Filled orange while a sort is active, so the state is
                      // visible without an outline. Outlines were the only
                      // thing marking it before, on a page that has none.
                      color: _sortOption == _PickerSort.none
                          ? Hp.fill
                          : Hp.orange,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(
                      PhosphorIconsDuotone.slidersHorizontal,
                      size: 16.sp,
                      color: _sortOption == _PickerSort.none
                          ? _kInk
                          : Hp.onOrange,
                    ),
                  ),
                ),
                SizedBox(width: 2.w),
                // Barcode scan → look up product → add to THIS meal.
                GestureDetector(
                  onTap: () async {
                    final result =
                        await Navigator.of(
                          context,
                          rootNavigator: true,
                        ).push<FoodModel?>(
                          MaterialPageRoute(
                            fullscreenDialog: true,
                            builder: (_) => const BarcodeScannerScreen(),
                          ),
                        );
                    if (result != null && mounted && context.mounted) {
                      widget.onAdd(result);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            "${result.name}${'added_exclamation'.tr(context)}",
                          ),
                          duration: AppDurations.shortDelay,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      widget.onClose();
                    }
                  },
                  child: Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: const BoxDecoration(
                      color: Hp.fill,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(
                      PhosphorIconsDuotone.scan,
                      size: 16.sp,
                      color: _kInk,
                    ),
                  ),
                ),
                SizedBox(width: 2.w),
                GestureDetector(
                  onTap: () async {
                    // Pro gate — see food_search_screen for why this is
                    // inline rather than pushIfPro().
                    if (!ref.read(proFeatureProvider(ProFeature.foodScan))) {
                      await ProLockSheet.show(context, ProFeature.foodScan);
                      return;
                    }
                    if (!mounted || !context.mounted) return;
                    final result = await Navigator.push(
                      context,
                      MaterialPageRoute<Object?>(
                        builder: (_) => const AIFoodScannerScreen(),
                      ),
                    );
                    if (result != null && result is FoodModel && mounted && context.mounted) {
                      widget.onAdd(result);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            "${result.name}${'added_exclamation'.tr(context)}",
                          ),
                          duration: AppDurations.shortDelay,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      widget
                          .onClose(); // Close the picker after successful scan and add
                    }
                  },
                  child: Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: const BoxDecoration(
                      color: Hp.fill,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(
                      PhosphorIconsDuotone.scan,
                      size: 16.sp,
                      color: _kInk,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            // The same fill pill the main food-search page uses. It was a
            // white box with a shadow — the only raised surface on a page of
            // flat cards.
            margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.h),
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              children: [
                AppGlyph(
                  PhosphorIconsDuotone.magnifyingGlass,
                  color: Hp.muted,
                  size: 20.sp,
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                      color: _kInk,
                    ),
                    decoration: InputDecoration(
                      hintText: 'search_food'.tr(context),
                      hintStyle: TextStyle(
                        color: Hp.faint,
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                      ),
                      // MUST stay false. AppTheme's global
                      // inputDecorationTheme sets `filled: true` with a WHITE
                      // fillColor, which would paint a block over this pill.
                      filled: false,
                      // All border states none — otherwise the theme's blue
                      // focusedBorder shows an underline while typing.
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
              ],
            ),
          ),
          FoodFilterBar(
            filter: _filter,
            loaded: _searchResults,
            onChanged: _setFilter,
          ),
          SizedBox(height: 1.2.h),
          // Always-visible manual entry. It used to appear only in the empty
          // state, so a food that DID return search results (but not the right
          // one — home cooking, a restaurant dish) had no obvious way in.
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            child: GestureDetector(
              onTap: () => _showManualFoodSheet(initialName: _currentQuery),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: 1.4.h, horizontal: 3.w),
                decoration: BoxDecoration(
                  // Tinted fill, no outline — the same treatment the "Add
                  // food" slot on the meal card uses, since it is the same
                  // kind of action.
                  color: Hp.orange.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(3.5.w),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AppGlyph(PhosphorIconsDuotone.notePencil,
                        size: 17.sp, color: Hp.orangeText),
                    SizedBox(width: 2.w),
                    Text(
                      L.t('Add a food manually (calories & macros)',
                          'أضِف طعامًا يدويًا (سعرات وماكروز)'),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.orangeText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(height: 1.5.h),
          Expanded(
            child: _visibleResults.isEmpty && !_isLoading
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 20.w,
                          height: 20.w,
                          decoration: BoxDecoration(
                            color: Hp.fill,
                            borderRadius: BorderRadius.circular(6.w),
                          ),
                          alignment: Alignment.center,
                          child: AppGlyph(
                            PhosphorIconsDuotone.magnifyingGlass,
                            size: 28.sp,
                            color: Hp.faint,
                          ),
                        ),
                        SizedBox(height: 2.5.h),
                        Text(
                          _currentQuery.isEmpty
                              ? 'no_foods_available'.tr(context)
                              : "${'no_results_found_for'.tr(context)}$_currentQuery'",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w700,
                            color: Hp.muted,
                            height: 1.5,
                          ),
                        ),
                        SizedBox(height: 2.5.h),
                        // Nothing in the database matched — let the user add
                        // the food by name and fill in its own macros.
                        GestureDetector(
                          onTap: () => _showManualFoodSheet(
                            initialName: _currentQuery,
                          ),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 5.w,
                              vertical: 1.4.h,
                            ),
                            decoration: BoxDecoration(
                              color: Hp.orange,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppGlyph(PhosphorIconsDuotone.notePencil,
                                    color: Hp.onOrange, size: 17.sp),
                                SizedBox(width: 2.w),
                                Text(
                                  L.t('Add it manually', 'أضِفه يدويًا'),
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w800,
                                    color: Hp.onOrange,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: EdgeInsets.only(bottom: 10.h),
                    itemCount: _visibleResults.length + (_hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      final results = _visibleResults;
                      if (index == results.length) {
                        return Padding(
                          padding: EdgeInsets.symmetric(vertical: 2.h),
                          child: const Center(
                            child: CircularProgressIndicator(
                              color: Hp.orange,
                            ),
                          ),
                        );
                      }
                      final food = results[index];
                      final isAdded = _addedFoodIds.contains(food.id);
                      final displayName = food.localizedName(
                        Localizations.localeOf(context).languageCode,
                      );

                      // Gym-score badge, same tiers as the food-search page.
                      // Material icons rather than emoji, per the app-wide
                      // no-emoji rule.
                      final Color scoreColor;
                      final Color scoreBg;
                      final DuoIcon scoreIcon;
                      if (food.gymScore >= 9.0) {
                        scoreColor = NexusPalette.scoreHigh;
                        scoreBg = NexusPalette.scoreHighBg;
                        scoreIcon = PhosphorIconsDuotone.trophy;
                      } else if (food.gymScore >= 7.0) {
                        scoreColor = NexusPalette.scoreMid;
                        scoreBg = NexusPalette.scoreMidBg;
                        scoreIcon = PhosphorIconsDuotone.check;
                      } else {
                        scoreColor = NexusPalette.scoreLow;
                        scoreBg = NexusPalette.scoreLowBg;
                        scoreIcon = PhosphorIconsDuotone.x;
                      }

                      // Same subtitle logic as the food-search page: lead with
                      // the food's defining macro, then the gym score.
                      String subtitle =
                          "${food.servingSize}${'gym_score_separator'.tr(context)}${food.gymScore}";
                      if (food.protein > 10) {
                        subtitle =
                            "${food.servingSize}${'high_protein_gym_score'.tr(context)}${food.gymScore}";
                      } else if (food.tags.contains('cheat')) {
                        subtitle =
                            "${food.servingSize}${'not_recommended_gym_score'.tr(context)}${food.gymScore}";
                      } else if (food.carbs > 20) {
                        subtitle =
                            "${food.servingSize}${'high_carbs_gym_score'.tr(context)}${food.gymScore}";
                      }

                      return GestureDetector(
                        onTap: () async {
                          // Look-alikes, plate sizes and recipes are chosen
                          // first; the player can log such a food more than
                          // once (two different plates of rice).
                          FoodModel? toAdd = food;
                          if (food.needsSetup) {
                            toAdd = await showFoodSetupSheet(context, food);
                            if (toAdd == null || !context.mounted) return;
                          } else if (isAdded) {
                            return;
                          }
                          final added = toAdd;
                          setState(() {
                            _addedFoodIds.add(food.id);
                          });
                          widget.onAdd(added);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                "${added.localizedName(Localizations.localeOf(context).languageCode)}${'added_exclamation'.tr(context)}",
                              ),
                              duration: const Duration(seconds: 1),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.2.h),
                          padding: EdgeInsets.all(3.5.w),
                          decoration: BoxDecoration(
                            // Same card as the main search list. An added food
                            // keeps the fill but gains a green edge, so the
                            // row's state is visible without re-reading the
                            // badge on the far side of it.
                            color: Hp.fill,
                            borderRadius: BorderRadius.circular(5.w),
                            border: isAdded
                                ? Border.all(
                                    color: Hp.good, width: 1.6)
                                : null,
                          ),
                          child: Row(
                            children: [
                              // The same render the search list, the detail
                              // page and the meal card all show.
                              Container(
                                width: 13.w,
                                height: 13.w,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(3.5.w),
                                ),
                                alignment: Alignment.center,
                                child: FoodImage(
                                  emoji: food.emoji,
                                  size: 13.w,
                                  inset: 0.06,
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      displayName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 16.sp,
                                        fontWeight: FontWeight.w900,
                                        color: _kInk,
                                        letterSpacing: -0.3,
                                        height: 1.25,
                                      ),
                                    ),
                                    SizedBox(height: 0.3.h),
                                    Text(
                                      subtitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5.sp,
                                        fontWeight: FontWeight.w600,
                                        color: Hp.muted,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(width: 2.w),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '\u2066${food.calories.toInt()} kcal\u2069',
                                    style: TextStyle(
                                      fontSize: 14.sp,
                                      fontWeight: FontWeight.w900,
                                      color: _kInk,
                                    ),
                                    strutStyle: StrutStyle(
                                      fontSize: 14.sp,
                                      forceStrutHeight: true,
                                      height: 1.0,
                                      leading: 0,
                                      leadingDistribution:
                                          TextLeadingDistribution.even,
                                    ),
                                  ),
                                  SizedBox(height: 0.7.h),
                                  isAdded
                                      // Already in this meal — confirmation
                                      // wins over the score badge.
                                      ? Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 2.6.w,
                                            vertical: 0.5.h,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Hp.good
                                                .withValues(alpha: 0.12),
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                L.t('Added', 'أُضيف'),
                                                style: TextStyle(
                                                  fontSize: 12.5.sp,
                                                  fontWeight: FontWeight.w900,
                                                  color: Hp.good,
                                                ),
                                              ),
                                              SizedBox(width: 1.2.w),
                                              AppGlyph(
                                                PhosphorIconsDuotone.check,
                                                color: Hp.good,
                                                size: 15.sp,
                                              ),
                                            ],
                                          ),
                                        )
                                      : Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 2.6.w,
                                            vertical: 0.5.h,
                                          ),
                                          decoration: BoxDecoration(
                                            color: scoreBg,
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                '${food.gymScore}',
                                                style: TextStyle(
                                                  fontSize: 12.5.sp,
                                                  fontWeight: FontWeight.w900,
                                                  color: scoreColor,
                                                ),
                                              ),
                                              SizedBox(width: 1.2.w),
                                              AppGlyph(scoreIcon,
                                                  size: 13.sp,
                                                  color: scoreColor),
                                            ],
                                          ),
                                        ),
                                ],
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

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
