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
import '../../domain/models/diet_template_model.dart';
import '../../providers/food_image_provider.dart';
import '../../services/alarm_service.dart';
import '../../utils/meal_labels.dart';
import '../widgets/nutrition_settings_sheet.dart';
import 'nutrition_history_screen.dart';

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

  String get _planId =>
      widget.template.id.isNotEmpty ? widget.template.id : 'default_plan';

  Future<void> _loadDailyChecks() async {
    final prefs = await SharedPreferences.getInstance();
    final savedChecks = prefs.getStringList(
      'checked_items_${_planId}_$_todayDateStr',
    );
    if (savedChecks != null) {
      setState(() {
        _checkedItems = savedChecks.toSet();
      });
    }
  }

  Future<void> _saveDailyChecks() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'checked_items_${_planId}_$_todayDateStr',
      _checkedItems.toList(),
    );
  }

  Future<void> _finishDay(int cKcal, int tKcal, int cP, int cC, int cF) async {
    if (tKcal == 0) return;
    double progress = cKcal / tKcal;

    if (progress < 0.7) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'havent_reached_70'.tr(context),
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700),
          ),
          backgroundColor: NexusPalette.fat,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(3.w),
          ),
        ),
      );
      return;
    }

    // Save to history
    final prefs = await SharedPreferences.getInstance();
    final historyStr = prefs.getString('nutrition_history');
    List<dynamic> history = historyStr != null ? jsonDecode(historyStr) : [];

    // Check if today already saved
    final existingIndex = history.indexWhere((e) => (e as Map)['date'] == _todayDateStr);
    final dayRecord = {
      'date': _todayDateStr,
      'consumedKcal': cKcal,
      'targetKcal': tKcal,
      'protein': cP,
      'carbs': cC,
      'fat': cF,
    };

    if (existingIndex != -1) {
      history[existingIndex] = dayRecord;
    } else {
      history.add(dayRecord);
    }
    await prefs.setString('nutrition_history', jsonEncode(history));

    // The blob just changed on disk; ten providers are still holding the
    // version they parsed at startup. Without this the day saves correctly and
    // every calorie figure on the dashboard keeps showing the old number until
    // the app is killed. See invalidateNutritionHistory for why the list lives
    // beside the providers rather than here.
    invalidateNutritionHistory(ref);

    await _syncProgressToCloud(finished: true);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'champion_progress_saved'.tr(context),
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700),
          ),
          backgroundColor: Hp.good,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(3.w),
          ),
        ),
      );

      // +5 trophies, decided by the server once per day (half the plan's
      // calories eaten) — this only shows the animation when it pays.
      final user = ref.read(currentUserModelProvider).asData?.value;
      if (user != null) {
        unawaited(ref.read(trophyServiceProvider).showWhenAwarded(
              context: context,
              uid: user.uid,
              awardId: TrophyService.nutritionAwardId(_todayDateStr),
              reason: 'completed_daily_meals'.tr(context),
            ));
      }

      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const NutritionHistoryScreen()),
      );
    }
  }

  Future<void> _loadSavedTimes() async {
    final prefs = await SharedPreferences.getInstance();
    final savedTimes = prefs.getString('custom_meal_times_$_planId');

    Map<String, TimeOfDay> loadedTimes = {};
    if (savedTimes != null) {
      try {
        final decoded = jsonDecode(savedTimes) as Map<String, dynamic>;
        decoded.forEach((key, val) {
          final parts = val.toString().split(':');
          loadedTimes[key] = TimeOfDay(
            hour: int.parse(parts[0]),
            minute: int.parse(parts[1]),
          );
        });
      } catch (e) {
        loadedTimes = {};
      }
    }

    // Fill in every meal the player hasn't given a time to.
    //
    // The bundled diet plans ship meal NAMES but no clock ('Breakfast',
    // 'Meal 2', 'Dinner'…), and this map used to stay empty until the player
    // opened the time picker for each meal one by one. Until they did, the
    // screen showed no time and — the actual complaint — scheduled no
    // reminder at all. Now each meal gets a sensible default hour so the
    // reminder exists from the moment the plan is opened.
    final defaulted = <String, TimeOfDay>{};
    for (var i = 0; i < widget.template.meals.length; i++) {
      final name = widget.template.meals[i].mealName;
      if (loadedTimes.containsKey(name)) continue;
      defaulted[name] = ReminderDefaults.mealTime(name, index: i);
    }

    if (!mounted) return;
    setState(() {
      _mealTimes = {...loadedTimes, ...defaulted};
    });

    await _scheduleDefaultMealAlarms(defaulted);
  }

  /// Schedules a daily reminder for each meal that fell back to a default
  /// time. Flagged `isAutomatic` so the master switch in Profile Settings can
  /// silence them — times the player picked themselves are scheduled by
  /// [_pickTime] and are never suppressed.
  Future<void> _scheduleDefaultMealAlarms(
    Map<String, TimeOfDay> defaulted,
  ) async {
    if (defaulted.isEmpty || !mounted) return;

    // Resolve the localized strings BEFORE the first await. Each
    // scheduleMealAlarm hits platform channels, and reading `context` after
    // an await risks touching a deactivated widget if the player leaves the
    // screen mid-loop.
    final titlePrefix = 'time_for'.tr(context);
    final body = 'meal_ready_tracked'.tr(context);

    for (var i = 0; i < widget.template.meals.length; i++) {
      final name = widget.template.meals[i].mealName;
      final time = defaulted[name];
      if (time == null) continue;
      await AlarmService().scheduleMealAlarm(
        // Same id scheme as _pickTime (the meal's index), so if the player
        // later picks a time it replaces this alarm instead of adding a
        // second one that fires at the old default hour.
        id: i,
        title: '$titlePrefix $name! 🍽️',
        body: body,
        time: time,
        isAutomatic: true,
      );
    }
  }

  void _pickTime(String mealName, int index, BuildContext context) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: _mealTimes[mealName] ?? TimeOfDay.now(),
    );
    if (picked != null && mounted && context.mounted) {
      setState(() {
        _mealTimes[mealName] = picked;
      });
      final alarmTitle = '${'time_for'.tr(context)} $mealName! 🍽️';
      final alarmBody = 'meal_ready_tracked'.tr(context);

      // Save and reschedule immediately
      final prefs = await SharedPreferences.getInstance();
      Map<String, String> timeMap = {};
      _mealTimes.forEach((key, val) {
        timeMap[key] = '${val.hour}:${val.minute}';
      });
      await prefs.setString(
        'custom_meal_times_$_planId',
        jsonEncode(timeMap),
      );

      await AlarmService().scheduleMealAlarm(
        id: index,
        title: alarmTitle,
        body: alarmBody,
        time: picked,
      );
    }
  }

  void _toggleFood(int mealIndex, int itemIndex) {
    setState(() {
      final key = '${mealIndex}_$itemIndex';
      if (_checkedItems.contains(key)) {
        _checkedItems.remove(key);
      } else {
        _checkedItems.add(key);
      }
    });
    _saveDailyChecks();
    _syncProgressToCloud();
  }

  /// [finished] stamps the day as finished — what the server's trophy for a
  /// nutrition day waits for (onNutritionDayFinished).
  Future<void> _syncProgressToCloud({bool finished = false}) async {
    final cKcal = _getConsumedCalories();
    final cP = _getConsumedProtein();
    final cC = _getConsumedCarbs();
    final cF = _getConsumedFat();
    final tKcal = widget.template.totalCalories;

    try {
      final userModel = ref.read(currentUserModelProvider).value;
      if (userModel != null) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(userModel.uid)
            .collection('daily_nutrition')
            .doc(_todayDateStr)
            .set({
              'date': _todayDateStr,
              'proteinTarget': widget.template.macros.protein,
              'proteinCurrent': cP,
              'carbsTarget': widget.template.macros.carbs,
              'carbsCurrent': cC,
              'fatTarget': widget.template.macros.fat,
              'fatCurrent': cF,
              'totalCaloriesTarget': tKcal,
              'caloriesCurrent': cKcal,
              'workoutFocus': 'Standard Plan',
              'syncedAt': FieldValue.serverTimestamp(),
              if (finished) 'finishedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
      }
    } catch (e, st) {
      reportSilentError(e, st, 'nutrition.dailyPlan.saveProgress');
    }
  }

  // Calculate consumed macros based on checked items
  int _getConsumedCalories() {
    int total = 0;
    for (int i = 0; i < widget.template.meals.length; i++) {
      for (int j = 0; j < widget.template.meals[i].items.length; j++) {
        if (_checkedItems.contains('${i}_$j')) {
          total += widget.template.meals[i].items[j].calories;
        }
      }
    }
    return total;
  }

  int _getConsumedProtein() {
    // We don't have item-level protein in the JSON, only meal-level.
    // For a dynamic tracker to be accurate on a per-item basis, we'd need per-item macros.
    // Since we only have per-item calories, we can approximate macros by distributing meal macros,
    // or we can just track calories at the item level and macros at the meal level when ALL items are checked.
    // To implement the user's idea, let's approximate per-item macros based on their calorie contribution to the meal!
    double totalProtein = 0;
    for (int i = 0; i < widget.template.meals.length; i++) {
      final meal = widget.template.meals[i];
      if (meal.calories == 0) continue;

      for (int j = 0; j < meal.items.length; j++) {
        if (_checkedItems.contains('${i}_$j')) {
          final item = meal.items[j];
          double ratio = item.calories / meal.calories;
          totalProtein += meal.macros.protein * ratio;
        }
      }
    }
    return totalProtein.round();
  }

  int _getConsumedCarbs() {
    double totalCarbs = 0;
    for (int i = 0; i < widget.template.meals.length; i++) {
      final meal = widget.template.meals[i];
      if (meal.calories == 0) continue;

      for (int j = 0; j < meal.items.length; j++) {
        if (_checkedItems.contains('${i}_$j')) {
          final item = meal.items[j];
          double ratio = item.calories / meal.calories;
          totalCarbs += meal.macros.carbs * ratio;
        }
      }
    }
    return totalCarbs.round();
  }

  int _getConsumedFat() {
    double totalFat = 0;
    for (int i = 0; i < widget.template.meals.length; i++) {
      final meal = widget.template.meals[i];
      if (meal.calories == 0) continue;

      for (int j = 0; j < meal.items.length; j++) {
        if (_checkedItems.contains('${i}_$j')) {
          final item = meal.items[j];
          double ratio = item.calories / meal.calories;
          totalFat += meal.macros.fat * ratio;
        }
      }
    }
    return totalFat.round();
  }

  int _getConsumedFiber() {
    double totalFiber = 0;
    for (int i = 0; i < widget.template.meals.length; i++) {
      final meal = widget.template.meals[i];
      if (meal.calories == 0) continue;

      for (int j = 0; j < meal.items.length; j++) {
        if (_checkedItems.contains('${i}_$j')) {
          final item = meal.items[j];
          double ratio = item.calories / meal.calories;
          totalFiber += meal.macros.fiber * ratio;
        }
      }
    }
    return totalFiber.round();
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
                  MaterialPageRoute(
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

  /// A Material icon per meal slot. Mirrors the one in build_my_own_screen,
  /// so the same meal carries the same mark while you build the plan and
  /// while you eat it.
  DuoIcon _mealIcon(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('break')) return PhosphorIconsDuotone.sunHorizon;
    if (lower.contains('lunch')) return PhosphorIconsDuotone.sun;
    if (lower.contains('din')) return PhosphorIconsDuotone.moon;
    if (lower.contains('snack')) return PhosphorIconsDuotone.cookie;
    if (lower.contains('pre')) return PhosphorIconsDuotone.lightning;
    if (lower.contains('sleep')) return PhosphorIconsDuotone.moon;
    return PhosphorIconsDuotone.forkKnife;
  }

  /// Circular action button on the page fill — the same one the coach-plan,
  /// supplements and food-search screens use.
  Widget _roundAction(DuoIcon icon) {
    return Container(
      width: 10.w,
      height: 10.w,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: Hp.cardShadow,
      ),
      alignment: Alignment.center,
      child: AppGlyph(icon, size: 15.sp, color: Hp.ink),
    );
  }

  Widget _buildMacroStrip(
    int cKcal,
    int tKcal,
    int cP,
    int tP,
    int cC,
    int tC,
    int cF,
    int tF,
    int cFi,
    int tFi,
    double targetWater,
    double progress,
  ) {
    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0.5.h, 5.w, 1.5.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: Hp.card,
      child: Row(
        children: [
          // Circular Progress
          SizedBox(
            width: 24.w,
            height: 24.w,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // White track on the card fill. It was #F0F0F5 — invisible
                // against the old white card.
                CircularProgressIndicator(
                  value: 1.0,
                  strokeWidth: 2.w,
                  color: Hp.fill,
                ),
                // Orange, not red. Red is the app's warning colour, and the
                // ring was painting an on-target day in it.
                CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 2.w,
                  backgroundColor: Colors.transparent,
                  color: Hp.orange,
                  strokeCap: StrokeCap.round,
                ),
                Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$cKcal',
                        style: TextStyle(
                          fontSize: _tRing.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                          letterSpacing: -0.8,
                        ),
                        strutStyle: StrutStyle(
                          fontSize: _tRing.sp,
                          forceStrutHeight: true,
                          height: 1.0,
                          leading: 0,
                          leadingDistribution: TextLeadingDistribution.even,
                        ),
                      ),
                      SizedBox(height: 0.3.h),
                      Text(
                        'kcal_upper'.tr(context),
                        style: TextStyle(
                          fontSize: _sRing.sp,
                          fontWeight: FontWeight.w700,
                          color: Hp.muted,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 4.w),

          // Macros
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Flexible(
                      child: _buildStripMacro(
                        cP,
                        tP,
                        'protein_upper'.tr(context),
                        NexusPalette.protein,
                      ),
                    ),
                    Flexible(
                      child: _buildStripMacro(
                        cC,
                        tC,
                        'carbs_upper'.tr(context),
                        NexusPalette.carbs,
                      ),
                    ),
                    Flexible(
                      child: _buildStripMacro(
                        cF,
                        tF,
                        'fat_upper'.tr(context),
                        NexusPalette.fat,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 1.5.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Flexible(
                      child: _buildStripMacro(
                        cFi,
                        tFi,
                        'fiber_upper'.tr(context),
                        NexusPalette.fiber,
                      ),
                    ),
                    Flexible(
                      child: _buildStripWater(targetWater, 'water_target_upper'.tr(context)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// One macro: figure, a thin bar in the macro's colour, label.
  ///
  /// The figure is ink now. Three big coloured zeros ("0 0 0" in teal, amber
  /// and brick) were the loudest thing on the screen at the start of every
  /// day; the colour moved to the bar, where it also shows how far along the
  /// day is.
  Widget _buildStripMacro(int consumed, int target, String label, Color color) {
    final frac = target <= 0 ? 0.0 : (consumed / target).clamp(0.0, 1.0);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 1.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(
              // "40/63g" is one figure. Laid out RTL it read "63g/40".
              textDirection: TextDirection.ltr,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '$consumed',
                  style: TextStyle(
                    fontSize: (_tStat - 4).sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                    letterSpacing: -0.6,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  '/${target}g',
                  style: TextStyle(
                    fontSize: _tStatOf.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.muted,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 0.5.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: frac.toDouble(),
              minHeight: 4,
              backgroundColor: Hp.fill,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
          SizedBox(height: 0.5.h),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _sStat.sp,
              fontWeight: FontWeight.w700,
              color: Hp.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStripWater(double target, String label) {
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            // Isolated LTR: shown as "L 3.2" in an Arabic line before.
            '\u2066${target.toStringAsFixed(1)} L\u2069',
            style: TextStyle(
              fontSize: (_tStat - 4).sp,
              fontWeight: FontWeight.w900,
              color: NexusPalette.water,
              letterSpacing: -0.6,
            ),
          ),
        ),
        SizedBox(height: 0.5.h),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: _sStat.sp,
            fontWeight: FontWeight.w700,
            color: Hp.muted,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  Widget _buildMealCard(DietTemplateMeal meal, int mealIndex, BuildContext context) {
    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.4.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Row(
              children: [
                // Was a 🍽️ emoji, the SAME one on every meal — so it told
                // you nothing and was drawn by the system font besides.
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: Hp.orangeBg,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  alignment: Alignment.center,
                  child: AppGlyph(
                    _mealIcon(meal.mealName),
                    size: 18.sp,
                    color: Hp.orangeText,
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              localizeMealName(meal.mealName,
                                  Localizations.localeOf(context).languageCode),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: _tMeal.sp,
                                fontWeight: FontWeight.w900,
                                color: Hp.ink,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                          SizedBox(width: 2.w),
                          // The meal's calories, beside its name instead of
                          // pushed to the far end of the row where a long
                          // name and the time chip squeezed it out.
                          Text(
                            '\u2066${meal.calories} kcal\u2069',
                            style: TextStyle(
                              fontSize: _tChip.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.orangeText,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 0.3.h),
                      Text(
                        "${'p_label'.tr(context)}: ${meal.macros.protein}g · ${'c_label'.tr(context)}: ${meal.macros.carbs}g · ${'f_label'.tr(context)}: ${meal.macros.fat}g",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: _sMeal.sp,
                          color: Hp.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => _pickTime(meal.mealName, mealIndex, context),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 2.5.w,
                      vertical: 0.7.h,
                    ),
                    decoration: BoxDecoration(
                      // Was violet on lavender, a colour used nowhere else in
                      // the app. It's a reminder, not a category.
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.alarm,
                          size: 13.sp,
                          color: _mealTimes.containsKey(meal.mealName)
                              ? Hp.orange
                              : Hp.muted,
                        ),
                        if (_mealTimes.containsKey(meal.mealName)) ...[
                          SizedBox(width: 1.2.w),
                          Text(
                            _mealTimes[meal.mealName]!.format(context),
                            style: TextStyle(
                              fontSize: _tChip.sp,
                              color: Hp.ink,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),


          // Food Items
          ...List.generate(meal.items.length, (itemIndex) {
            final item = meal.items[itemIndex];
            final isChecked = _checkedItems.contains(
              '${mealIndex}_$itemIndex',
            );

            return GestureDetector(
              onTap: () => _toggleFood(mealIndex, itemIndex),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: EdgeInsets.fromLTRB(
                  3.w,
                  0,
                  3.w,
                  itemIndex == meal.items.length - 1 ? 2.h : 1.2.h,
                ),
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.4.h),
                decoration: BoxDecoration(
                  // The card is white now, so items sit on the inset fill.
                  color: isChecked ? Hp.goodBg : Hp.fill,
                  borderRadius: BorderRadius.circular(3.5.w),
                  // A ticked item gains a green edge, so a finished meal is
                  // readable down the column without checking every circle.
                  border: isChecked
                      ? Border.all(color: Hp.good, width: 1.4)
                      : null,
                ),
                child: Row(
                  children: [
                    // Was a 🥘 emoji, identical on every single item — a
                    // stew pot beside "Casein Protein". FoodImage keys off the
                    // food's own emoji and falls back to drawing it.
                    FoodImage(name: item.name, size: 9.w, inset: 0.02),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: _tItem.sp,
                              fontWeight: FontWeight.w800,
                              color: isChecked
                                  ? Hp.good
                                  : Hp.ink,
                              height: 1.25,
                            ),
                          ),
                          SizedBox(height: 0.2.h),
                          Text(
                            item.amount,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: _sItem.sp,
                              color: Hp.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      '\u2066${item.calories} kcal\u2069',
                      style: TextStyle(
                        fontSize: _tItem.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                      ),
                      strutStyle: StrutStyle(
                        fontSize: _tItem.sp,
                        forceStrutHeight: true,
                        height: 1.0,
                        leading: 0,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                    SizedBox(width: 3.w),

                    // Round, matching the meal ticks on the coach-plan screen
                    // and the supplement ticks. It was a rounded square here
                    // and a circle there, for the same action.
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 7.w,
                      height: 7.w,
                      decoration: BoxDecoration(
                        color: isChecked
                            ? Hp.good
                            : Colors.transparent,
                        border: Border.all(
                          color: isChecked
                              ? Hp.good
                              : Hp.line,
                          width: 2,
                        ),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: isChecked
                          ? AppGlyph(
                              PhosphorIconsDuotone.check,
                              color: Colors.white,
                              size: 4.8.w,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
