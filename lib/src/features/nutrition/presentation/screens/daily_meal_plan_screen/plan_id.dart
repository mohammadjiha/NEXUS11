part of '../daily_meal_plan_screen.dart';

extension _DailyMealPlanScreenStatePlanId on _DailyMealPlanScreenState {
  String get _planId =>
      widget.template.id.isNotEmpty ? widget.template.id : 'default_plan';

  Future<void> _loadDailyChecks() async {
    final prefs = await SharedPreferences.getInstance();
    final savedChecks = prefs.getStringList(
      'checked_items_${_planId}_$_todayDateStr',
    );
    if (savedChecks != null) {
      _rebuild(() {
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
    _rebuild(() {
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
      _rebuild(() {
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
    _rebuild(() {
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
                          fontSize: _DailyMealPlanScreenState._tRing.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                          letterSpacing: -0.8,
                        ),
                        strutStyle: StrutStyle(
                          fontSize: _DailyMealPlanScreenState._tRing.sp,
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
                          fontSize: _DailyMealPlanScreenState._sRing.sp,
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
                    fontSize: (_DailyMealPlanScreenState._tStat - 4).sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                    letterSpacing: -0.6,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  '/${target}g',
                  style: TextStyle(
                    fontSize: _DailyMealPlanScreenState._tStatOf.sp,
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
              fontSize: _DailyMealPlanScreenState._sStat.sp,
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
              fontSize: (_DailyMealPlanScreenState._tStat - 4).sp,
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
            fontSize: _DailyMealPlanScreenState._sStat.sp,
            fontWeight: FontWeight.w700,
            color: Hp.muted,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }
}
