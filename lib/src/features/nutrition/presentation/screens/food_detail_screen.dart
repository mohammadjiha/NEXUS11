import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../data/favorite_foods_provider.dart';
import '../../domain/models/food_model.dart';
import '../../providers/food_image_provider.dart';

part 'food_detail_screen/hero.dart';
part 'food_detail_screen/gym_performance.dart';

class FoodDetailScreen extends StatelessWidget {
  // ── Type scale ─────────────────────────────────────────────────────────────
  // Written out here rather than scattered through the widgets, because the
  // sizes only mean anything relative to each other.
  //
  //   _tTitle    25      the food's name
  //   _tCard     17.5    every card heading
  //   _tStat     19      the four macro figures      / _sStat  11.5 their labels
  //   _tRow      14      a value in a detail row     / _sRow   12   its note
  //   _tLabel    13.5    a label in a detail row
  //   _tChip     12.5    meta chips, legend, tags
  //   _tScore    24      the gym score               / _sScore 13.5 its caption
  //
  // Two things were wrong before. "Energy split" was 14 while "Gym Performance
  // Details" was 17 — both are card headings, and one looked like a caption
  // for the card above it. And the macro labels sat at 10.5, small enough that
  // CALORIES / PROTEIN / CARBS / FAT were guesswork at arm's length.
  static const _tTitle = 25.0;

  static const _tCard = 17.5;

  static const _tStat = 19.0;

  static const _sStat = 11.5;

  static const _tRow = 14.0;

  static const _sRow = 12.0;

  static const _tLabel = 13.5;

  static const _tChip = 12.5;

  // 24, not 32. The score is one line in a card of bars, not the page's
  // headline — at 32 it was larger than the food's own name and pulled the eye
  // past everything above it.
  static const _tScore = 24.0;

  static const _sScore = 13.5;

  /// Bar fills for carbs and fat — the bright members of the amber and red
  /// families whose deep shades colour the carb and fat figures above.
  static const _kCarbBar = Color(0xFFF5A524);

  static const _kFatBar = Color(0xFFEF5A4C);

  final GlobalKey<NavigatorState> navigatorKey;

  final FoodModel food;

  const FoodDetailScreen({
    super.key,
    required this.navigatorKey,
    required this.food,
  });

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The hero runs under the status bar, so its icons flip to white.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Ax.ground,
        // No AppBar: the hero IS the top of the screen and has to paint behind
        // the status bar. An AppBar would have reserved a white strip above it.
        // The back and favourite buttons float on the hero instead.
        //
        // This screen is reached from the food-search browser — it's for
        // viewing nutrition info only, so there's no "add to meal" button
        // (adding happens inside the meal-plan picker, not here).
        //
        // The hero is pinned: it stays put at the top and the rest of the page
        // scrolls up underneath it. The scroll view is the lower layer and
        // starts its content exactly one hero-height down, so at rest nothing
        // is hidden; once scrolled, the cards slide behind the hero's rounded
        // bottom edge.
        body: Stack(
          children: [
            Positioned.fill(
              child: SingleChildScrollView(
                padding: EdgeInsets.only(
                  top: _heroHeight(context),
                  bottom: 14.h,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildTitleBlock(context),
                    _buildMacroGrid(context),
                    _buildSplitBar(context),
                    _buildGymPerformance(context),
                    _buildGymScoreFull(context),
                  ],
                ),
              ),
            ),
            PositionedDirectional(
              top: 0,
              start: 0,
              end: 0,
              child: _buildHero(context),
            ),
          ],
        ),
      ),
    );
  }

  // ── Hero ───────────────────────────────────────────────────────────────────
}
