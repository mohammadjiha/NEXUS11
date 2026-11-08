import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/services/reminder_defaults.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../app_tour/tour_practice.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gamification/services/trophy_service.dart';
import '../../../player/providers/dashboard_providers.dart';
import '../../data/daily_meal_tracking_repository.dart';
import '../../domain/models/diet_template_model.dart';
import '../../providers/food_image_provider.dart';
import '../../services/alarm_service.dart';
import '../../utils/meal_labels.dart';
import '../widgets/nutrition_settings_sheet.dart';
import 'nutrition_history_screen.dart';

part 'daily_meal_plan_screen/plan_id.dart';
part 'daily_meal_plan_screen/meal_card.dart';

class DailyMealPlanScreen extends ConsumerStatefulWidget {
  final DietTemplateModel template;

  const DailyMealPlanScreen({super.key, required this.template});

  @override
  ConsumerState<DailyMealPlanScreen> createState() =>
      _DailyMealPlanScreenState();
}

class _DailyMealPlanScreenState extends ConsumerState<DailyMealPlanScreen>
    with WidgetsBindingObserver {
  // ── Type scale ─────────────────────────────────────────────────────────────
  // Written out here rather than scattered through the widgets, because the
  // sizes only mean anything relative to each other.
  //
  //   _tPage   20              page title
  //   _tRing   25 / _sRing 12  the calorie ring
  //   _tStat   24 / _sStat 12  a macro figure, and its label
  //            _tStatOf 14     the "/ 99g" target beside it
  //   _tMeal 17.5 / _sMeal 13  a meal's name, and its macro line
  //   _tItem   15 / _sItem 12.5  a food's name, and its amount
  //   _tChip 12.5             the time chip and the meal's kcal
  //
  // Every tier keeps its subtitle near 0.8x its title. Before, the labels sat
  // at 10.5 under figures of 22 — a ratio of 0.48, so PROTEIN / CARBS / FAT
  // read as fine print under numbers that shouted.
  static const _tPage = 20.0;

  static const _tRing = 25.0;

  static const _sRing = 12.0;

  static const _tStat = 24.0;

  static const _sStat = 12.0;

  static const _tStatOf = 14.0;

  static const _tMeal = 17.5;

  static const _sMeal = 13.0;

  static const _tItem = 15.0;

  static const _sItem = 12.5;

  static const _tChip = 12.5;

  // Store checked food items using a unique key: "mealIndex_itemIndex"
  Set<String> _checkedItems = {};

  Map<String, TimeOfDay> _mealTimes = {};

  late String _todayDateStr;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _todayDateStr = DateTime.now().toIso8601String().split('T')[0];
    _loadSavedTimes();
    _loadDailyChecks();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final newDateStr = DateTime.now().toIso8601String().split('T')[0];
      if (newDateStr != _todayDateStr) {
        setState(() {
          _todayDateStr = newDateStr;
          _checkedItems.clear(); // Reset for new day
        });
        _loadDailyChecks(); // Load checks if any for the new day
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    int consumedKcal = _getConsumedCalories();
    int consumedP = _getConsumedProtein();
    int consumedC = _getConsumedCarbs();
    int consumedF = _getConsumedFat();
    int consumedFi = _getConsumedFiber();

    int targetKcal = widget.template.totalCalories;
    int targetP = widget.template.macros.protein;
    int targetC = widget.template.macros.carbs;
    int targetF = widget.template.macros.fat;
    int targetFi = widget.template.macros.fiber;
    double targetWater = widget.template.waterLiters;

    double progress = targetKcal == 0 ? 0 : consumedKcal / targetKcal;
    if (progress > 1.0) progress = 1.0;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Hp.ground,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Hp.ground,
          elevation: 0,
          scrolledUnderElevation: 0,
          // titleSpacing 0: five action icons plus a centred title left the
          // title clipped to "Daily Meal Pl..." on a narrow phone.
          titleSpacing: 0,
          title: Padding(
            padding: EdgeInsetsDirectional.only(start: 5.w),
            child: Text(
              'daily_meal_plan'.tr(context),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Hp.title.copyWith(fontSize: _tPage.sp),
            ),
          ),
          centerTitle: false,
          actions: [
            if (widget.template.id == 'custom_plan')
              GestureDetector(
                onTap: () {
                  Navigator.pushNamed(
                    context,
                    '/build_own',
                    arguments: {'initialStep': 3, 'forceManual': true},
                  );
                },
                child: Padding(
                  padding: EdgeInsetsDirectional.only(end: 1.5.w),
                  child: _roundAction(PhosphorIconsDuotone.forkKnife),
                ),
              ),
            // The "change diet plan" action lived here, as a fifth icon in a
            // row of five. It wiped the saved plan and restarted the flow, and
            // it was one tap from the plan you are currently eating.
            //
            // Removed from the bar at your request. The code that did it is
            // gone with it, so nothing else reaches that reset any more.
            //
            // Supplements, one tap from the plan being eaten. They used to be
            // reachable only from the first nutrition screen, and a player on
            // an active plan has no way back there short of resetting the
            // plan — so logging "took my creatine" meant leaving nutrition.
            // Pushed on the nutrition tab's own navigator: back returns here.
            GestureDetector(
              onTap: () => Navigator.pushNamed(context, '/supplements'),
              child: Padding(
                padding: EdgeInsetsDirectional.only(end: 1.5.w),
                child: _roundAction(PhosphorIconsDuotone.pill),
              ),
            ),
            GestureDetector(
              onTap: () async {
                NutritionSettingsSheet.show(context, Navigator.of(context));
              },
              child: Padding(
                padding: EdgeInsetsDirectional.only(end: 1.5.w),
                child: _roundAction(PhosphorIconsDuotone.slidersHorizontal),
              ),
            ),
            GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (context) => const NutritionHistoryScreen(),
                  ),
                );
              },
              child: Padding(
                padding: EdgeInsetsDirectional.only(end: 4.w),
                child: _roundAction(PhosphorIconsDuotone.calendar),
              ),
            ),
            // The share action was here — it built a "I've eaten X of Y kcal"
            // sentence and handed it to the OS share sheet. Removed at your
            // request; nothing else on this screen calls Share.
          ],
        ),
        body: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  // Dynamic Macro Strip (lit by the app tour).
                  KeyedSubtree(
                    key: tourKeyIfTop(context, TourPractice.nMacros),
                    child: _buildMacroStrip(
                    consumedKcal,
                    targetKcal,
                    consumedP,
                    targetP,
                    consumedC,
                    targetC,
                    consumedF,
                    targetF,
                    consumedFi,
                    targetFi,
                    targetWater,
                    progress,
                  )),

                  // Meals List
                  Expanded(
                    child: ListView.builder(
                      padding: EdgeInsets.only(
                        bottom: 19.h,
                      ), // padding to scroll past the floating button
                      itemCount: widget.template.meals.length,
                      itemBuilder: (context, index) {
                        return KeyedSubtree(
                          key: index == 0
                              ? tourKeyIfTop(context, TourPractice.nMeals)
                              : null,
                          child: _buildMealCard(
                              widget.template.meals[index], index, context),
                        );
                      },
                    ),
                  ),
                ],
              ),
              // A fade from the page colour behind the button, so the meal list
              // slides under it instead of colliding with it.
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Container(
                    height: 23.h,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Hp.ground.withValues(alpha: 0),
                          Hp.ground,
                        ],
                        stops: const [0, 0.5],
                      ),
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                // Clears the app's floating nav bar with a clear gap — at
                // 8.5.h the button sat on the bar's top edge on taller
                // phones and the two read as one block. Same height as the
                // other nutrition screens.
                bottom: 11.h,
                start: 5.w,
                end: 5.w,
                child: GestureDetector(
                  onTap: () => _finishDay(
                    consumedKcal,
                    targetKcal,
                    consumedP,
                    consumedC,
                    consumedF,
                  ),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(vertical: 2.h),
                    decoration: BoxDecoration(
                      color: Hp.orange,
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: Hp.orangeShadow,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'finish_day'.tr(context),
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.onOrange,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
