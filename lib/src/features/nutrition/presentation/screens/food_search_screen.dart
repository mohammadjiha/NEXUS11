import 'dart:async';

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

part 'food_search_screen/sorted_results.dart';
part 'food_search_screen/food_card.dart';
part 'food_search_screen/k_ink.dart';

class FoodSearchScreen extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  const FoodSearchScreen({super.key, required this.navigatorKey});

  @override
  ConsumerState<FoodSearchScreen> createState() => _FoodSearchScreenState();
}

class _FoodSearchScreenState extends ConsumerState<FoodSearchScreen> {
  final TextEditingController _searchController = TextEditingController();

  final ScrollController _scrollController = ScrollController();

  List<FoodModel> _searchResults = [];

  bool _showFavoritesOnly = false;

  SortOption _sortOption = SortOption.none;

  FoodFilter _filter = FoodFilter.none;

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
              unawaited(widget.navigatorKey.currentState!.pushNamed(
                '/food_detail',
                arguments: result,
              ));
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
              MaterialPageRoute<Object?>(builder: (_) => const AIFoodScannerScreen()),
            );
            if (result != null && mounted) {
              // result is a FoodModel, which /food_detail takes as arguments.
              unawaited(widget.navigatorKey.currentState!.pushNamed(
                '/food_detail',
                arguments: result,
              ));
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

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
