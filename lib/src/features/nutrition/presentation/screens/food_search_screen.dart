import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../library_submissions/presentation/suggest_food_screen.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../data/favorite_foods_provider.dart';
import '../../data/food_repository.dart';
import '../../domain/food_categories.dart';
import '../../domain/models/food_model.dart';
import '../../providers/food_image_provider.dart';
import '../widgets/food_filter_bar.dart';
import 'ai_food_scanner_screen.dart';
import 'barcode_scanner_screen.dart';

// Local aliases for the shared tokens, so the widget code below stays
// readable. Change a colour in NexusPalette, not here.
const _kInk = Ax.ink;
const _kMuted = Ax.muted;
const _kFill = Ax.fill;

class FoodSearchScreen extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  const FoodSearchScreen({super.key, required this.navigatorKey});

  @override
  ConsumerState<FoodSearchScreen> createState() => _FoodSearchScreenState();
}

enum SortOption { none, caloriesLowToHigh, caloriesHighToLow }

class _FoodSearchScreenState extends ConsumerState<FoodSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<FoodModel> _searchResults = [];
  bool _showFavoritesOnly = false;
  SortOption _sortOption = SortOption.none;
  FoodFilter _filter = FoodFilter.none;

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

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  FoodPage? _lastPage;
  String? _errorMessage;
  int _searchRun = 0;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _scrollController.addListener(_onScroll);
    Future.microtask(_loadTopPicks);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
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
    setState(() {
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
      setState(() {
        _searchResults = page.foods;
        _lastPage = page;
        _hasMore = page.hasMore;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || run != _searchRun) return;
      setState(() {
        _errorMessage = 'error_load_foods_firebase'.tr(context);
        _isLoading = false;
      });
    }
  }

  Future<void> _searchFoods(String query) async {
    final run = ++_searchRun;
    setState(() {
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
      setState(() {
        _searchResults = page.foods;
        _lastPage = page;
        _hasMore = page.hasMore;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || run != _searchRun) return;
      setState(() {
        _errorMessage = 'error_search_failed_firebase'.tr(context);
        _isLoading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final lastDocument = _lastPage?.lastDocument;
    if (lastDocument == null) return;

    final run = _searchRun;
    setState(() => _isLoadingMore = true);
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
      setState(() {
        _searchResults = [..._searchResults, ...page.foods];
        _lastPage = page;
        _hasMore = page.hasMore;
        _isLoadingMore = false;
      });
    } catch (caught) {
      logIgnoredError(caught, 'nutrition.food_search_screen');
      if (!mounted || run != _searchRun) return;
      setState(() {
        _isLoadingMore = false;
        _hasMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        // Wider than the default 56, so the round button isn't clipped.
        leadingWidth: 16.w,
        leading: Padding(
          padding: EdgeInsetsDirectional.only(start: 4.w),
          child: _roundButton(
            // Carries matchTextDirection and flips in Arabic. The old
            // arrow_back_ios_new_rounded does NOT and pointed the wrong way.
            PhosphorIconsDuotone.arrowLeft,
            () => widget.navigatorKey.currentState!.pop(),
          ),
        ),
        title: Text(
          'food_search'.tr(context),
          style: TextStyle(
            color: _kInk,
            fontSize: 16.sp,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.5,
          ),
        ),
        centerTitle: true,
        actions: [
          _roundButton(PhosphorIconsDuotone.slidersHorizontal, () => _showSortBottomSheet(context)),
          SizedBox(width: 2.w),
          // Barcode scanner — scans a packaged product and opens its details.
          _roundButton(PhosphorIconsDuotone.scan, () async {
            final result = await Navigator.of(context, rootNavigator: true)
                .push<FoodModel?>(
                  MaterialPageRoute(
                    fullscreenDialog: true,
                    builder: (_) => const BarcodeScannerScreen(),
                  ),
                );
            if (result != null && mounted) {
              widget.navigatorKey.currentState!.pushNamed(
                '/food_detail',
                arguments: result,
              );
            }
            // A null result just means cancelled. "Scanned but not in the
            // database" is reported by the scanner itself.
          }),
          SizedBox(width: 2.w),
          _roundButton(PhosphorIconsDuotone.crosshair, () async {
            // Pro gate. Not pushIfPro() here because this call site needs the
            // scanner's result back, which that helper discards.
            if (!ref.read(proFeatureProvider(ProFeature.foodScan))) {
              await ProLockSheet.show(context, ProFeature.foodScan);
              return;
            }
            if (!mounted) return;
            final result = await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AIFoodScannerScreen()),
            );
            if (result != null && mounted) {
              // result is a FoodModel, which /food_detail takes as arguments.
              widget.navigatorKey.currentState!.pushNamed(
                '/food_detail',
                arguments: result,
              );
            }
          }),
          SizedBox(width: 4.w),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSearchBox(context),
            _buildFilters(context),
            SizedBox(height: 1.2.h),
            FoodFilterBar(
              filter: _filter,
              loaded: _searchResults,
              onChanged: _setFilter,
            ),
            SizedBox(height: 0.6.h),
            Expanded(
              child: _isLoading
                  ? const SkeletonListPage()
                  : _errorMessage != null
                  ? _buildMessage(
                      PhosphorIconsDuotone.cloudSlash,
                      _errorMessage!,
                    )
                  : _sortedResults.isEmpty
                  ? _buildMessage(
                      PhosphorIconsDuotone.magnifyingGlass,
                      'no_foods_found_try_another'.tr(context),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: EdgeInsets.only(bottom: 12.h),
                      itemCount:
                          _sortedResults.length + 1 + (_isLoadingMore ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return Padding(
                            padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 1.5.h),
                            child: Text(
                              _showFavoritesOnly
                                  ? 'favorites'.tr(context)
                                  : _searchController.text.isEmpty &&
                                        _filter.category != null
                                  ? FoodCategories.byKey(_filter.category)!
                                        .label
                                  : _searchController.text.isEmpty
                                  ? 'high_gym_score_top_picks'.tr(context)
                                  : 'search_results'.tr(context),
                              // Section heading, not a caption: same 17.sp ink
                              // as every other heading in the redesign.
                              style: TextStyle(
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w900,
                                color: _kInk,
                                letterSpacing: -0.4,
                              ),
                            ),
                          );
                        }

                        if (_isLoadingMore &&
                            index == _sortedResults.length + 1) {
                          return Padding(
                            padding: EdgeInsets.symmetric(vertical: 2.h),
                            child: const Center(
                              child: CircularProgressIndicator(
                                color: kBrandOrange,
                              ),
                            ),
                          );
                        }

                        final food = _sortedResults[index - 1];
                        return _buildFoodCard(food, context);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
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
            onTap: () => setState(() => _showFavoritesOnly = !on),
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
    setState(() => _filter = next);
    if (reload && _searchController.text.trim().isEmpty && !_showFavoritesOnly) {
      _loadTopPicks();
    }
  }

  Future<void> _openSuggest() async {
    // The root navigator: this screen lives in the nutrition tab's own
    // navigator, and the form should cover the bottom bar like the scanners.
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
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

  Widget _buildFoodCard(FoodModel food, BuildContext context) {
    final locale = ref.read(localeProvider).languageCode;
    final displayName = food.localizedName(locale);

    // Three bands of food quality. The colours are a scale, not brand accents,
    // so they stay — but the suffixes were emoji ( 🏆 / ✓ / ❌ ), drawn by the
    // system font at whatever size and colour the platform chose, and sitting
    // off the badge's baseline. Material icons instead, tinted to match.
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

    // Determine primary tag if available, or just use serving size and protein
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
      onTap: () => widget.navigatorKey.currentState!.pushNamed(
        '/food_detail',
        arguments: food,
      ),
      child: Container(
        margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.2.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: _kFill,
          borderRadius: BorderRadius.circular(5.w),
        ),
        child: Row(
          children: [
            // The food's render on a white tile. FoodImage falls back to
            // drawing food.emoji when the category PNG is missing, so this is
            // the same picture the detail screen shows — one food, one image,
            // in the list and on its own page.
            Container(
              width: 13.w,
              height: 13.w,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              alignment: Alignment.center,
              // Less inset than the hero: at 13.w the tile is small, and the
              // hero's 12% padding left the render too little room to read.
              child: FoodImage(emoji: food.emoji, size: 13.w, inset: 0.06),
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
                      color: _kMuted,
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
                  // Tajawal ships no Latin digits; without a forced strut the
                  // fallback face sits high above the badge below it.
                  strutStyle: StrutStyle(
                    fontSize: 14.sp,
                    forceStrutHeight: true,
                    height: 1.0,
                    leading: 0,
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                ),
                SizedBox(height: 0.7.h),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 2.6.w,
                    vertical: 0.5.h,
                  ),
                  decoration: BoxDecoration(
                    color: scoreBg,
                    borderRadius: BorderRadius.circular(99),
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
                      AppGlyph(scoreIcon, size: 13.sp, color: scoreColor),
                    ],
                  ),
                ),
              ],
            ),
            // "+" quick-add removed — tapping the row opens the food details
            // (where the amount is entered) instead.
          ],
        ),
      ),
    );
  }

  void _showSortBottomSheet(BuildContext context) {
    showModalBottomSheet(
      useSafeArea: true,
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 8.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 12.w,
                    height: 0.6.h,
                    decoration: BoxDecoration(
                      color: Ax.line,
                      borderRadius: BorderRadius.circular(1.w),
                    ),
                  ),
                ),
                SizedBox(height: 3.h),
                Text(
                  'sort_by'.tr(context),
                  style: TextStyle(
                    fontSize: 19.sp,
                    fontWeight: FontWeight.w900,
                    color: _kInk,
                    letterSpacing: -0.5,
                  ),
                ),
                SizedBox(height: 3.h),
                _buildSortOption('sort_default'.tr(context), SortOption.none),
                _buildSortOption(
                  'sort_calories_low_high'.tr(context),
                  SortOption.caloriesLowToHigh,
                ),
                _buildSortOption(
                  'sort_calories_high_low'.tr(context),
                  SortOption.caloriesHighToLow,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSortOption(String title, SortOption option) {
    final isSelected = _sortOption == option;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() => _sortOption = option);
        Navigator.pop(context);
      },
      child: Container(
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
        decoration: BoxDecoration(
          color: _kFill,
          borderRadius: BorderRadius.circular(4.w),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                  color: isSelected ? _kInk : _kMuted,
                ),
              ),
            ),
            if (isSelected)
              Container(
                width: 6.w,
                height: 6.w,
                decoration: const BoxDecoration(
                  color: kBrandOrange,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: AppGlyph(
                  PhosphorIconsDuotone.check,
                  color: Ax.onOrange,
                  size: 14.sp,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
