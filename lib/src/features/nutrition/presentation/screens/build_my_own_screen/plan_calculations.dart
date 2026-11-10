part of '../build_my_own_screen.dart';

extension _PlanCalculations on _BuildMyOwnScreenState {
  void _recalcTotalKcal() {
    _rebuild(() {
      _targetKcal =
          (_targetProtein * 4) + (_targetCarbs * 4) + (_targetFat * 9);
    });
    _checkWarningsAndStartTimer();
  }

  void _updateMacrosFromKcal(int kcal) {
    _rebuild(() {
      _targetKcal = kcal;

      final metrics = ref.read(bodyMetricsProvider).value;
      double weight = metrics?.weight ?? 0.0;
      double bodyFat = metrics?.bodyFat ?? 0.0;
      double lbm = metrics?.fatFreeMass ?? 0.0;

      // Calculate Lean Body Mass if not provided but we have weight and body fat
      if (lbm <= 0 && weight > 0 && bodyFat > 0) {
        lbm = weight * (1 - (bodyFat / 100));
      }

      // If we still don't have LBM, estimate it based on standard body fat (20%)
      if (lbm <= 0 && weight > 0) {
        lbm = weight * 0.8;
      }

      if (_selectedGoal == 'fat') {
        // High protein to preserve muscle, moderate fat, lower carbs
        if (lbm > 0) {
          _targetProtein = (lbm * 2.5).round(); // 2.5g per kg of LBM
        } else {
          _targetProtein = ((kcal * 0.40) / 4).round();
        }

        if (weight > 0) {
          _targetFat = (weight * 0.8)
              .clamp(35.0, 80.0)
              .round(); // 0.8g per kg of body weight
        } else {
          _targetFat = ((kcal * 0.30) / 9).round();
        }
      } else if (_selectedGoal == 'bulk') {
        // Sufficient protein, moderate fat, high carbs for energy and growth
        if (lbm > 0) {
          _targetProtein = (lbm * 2.2).round(); // 2.2g per kg of LBM
        } else {
          _targetProtein = ((kcal * 0.25) / 4).round();
        }

        if (weight > 0) {
          _targetFat = (weight * 1.0)
              .clamp(40.0, 100.0)
              .round(); // 1g per kg of body weight
        } else {
          _targetFat = ((kcal * 0.25) / 9).round();
        }
      } else {
        // Maintenance or Custom
        if (lbm > 0) {
          _targetProtein = (lbm * 2.2).round();
        } else {
          _targetProtein = ((kcal * 0.30) / 4).round();
        }

        if (weight > 0) {
          _targetFat = (weight * 1.0).clamp(40.0, 90.0).round();
        } else {
          _targetFat = ((kcal * 0.30) / 9).round();
        }
      }

      // Calculate remaining calories for carbs
      int remainingKcal = kcal - (_targetProtein * 4) - (_targetFat * 9);
      if (remainingKcal < 0) {
        // If calories are too low, fallback to percentage-based
        _targetCarbs = 0;
        _scaleMacrosToNewKcal(kcal);
        return;
      }
      _targetCarbs = (remainingKcal / 4).round();
      _targetFiber = ((kcal / 1000) * 14).round();

      if (weight > 0) {
        _targetWaterLiters = double.parse(
          (weight * 0.04).clamp(2.0, 6.0).toStringAsFixed(1),
        );
      } else {
        _targetWaterLiters = 3.0;
      }
    });
  }

  void _scaleMacrosToNewKcal(int newKcal) {
    _rebuild(() {
      int currentKcal =
          (_targetProtein * 4) + (_targetCarbs * 4) + (_targetFat * 9);
      if (currentKcal <= 0) {
        _updateMacrosFromKcal(newKcal);
        return;
      }

      double pPct = (_targetProtein * 4) / currentKcal;
      double cPct = (_targetCarbs * 4) / currentKcal;
      double fPct = (_targetFat * 9) / currentKcal;

      _targetKcal = newKcal;
      _targetProtein = ((newKcal * pPct) / 4).round();
      _targetCarbs = ((newKcal * cPct) / 4).round();
      _targetFat = ((newKcal * fPct) / 9).round();
      _targetFiber = ((newKcal / 1000) * 14).round();
    });
    _checkWarningsAndStartTimer();
  }

  int _getTdee() {
    final metrics = ref.read(bodyMetricsProvider).value;
    double weight = metrics?.weight ?? 0.0;
    double bodyFat = metrics?.bodyFat ?? 0.0;
    double lbm = metrics?.fatFreeMass ?? 0.0;
    double bmr = metrics?.bmr ?? 0.0;

    // 1. If InBody BMR is provided, use it directly!
    if (bmr > 0) return (bmr * 1.45).round();

    // 2. If we have Lean Body Mass (Fat Free Mass), use Katch-McArdle (Most accurate for athletes)
    if (lbm <= 0 && weight > 0 && bodyFat > 0) {
      lbm = weight * (1 - (bodyFat / 100));
    }
    if (lbm > 0) {
      double katchBmr = 370 + (21.6 * lbm);
      return (katchBmr * 1.45).round();
    }

    // 3. Fallback to basic weight multiplier
    if (weight > 0) return (weight * 2.2 * 15).round();

    return 2500;
  }

  List<String> _getMacroWarnings() {
    List<String> warnings = [];
    int totalKcal = _targetKcal;
    if (totalKcal <= 0) return warnings;

    int tdee = _getTdee();
    double pPct = (_targetProtein * 4) / totalKcal;
    double cPct = (_targetCarbs * 4) / totalKcal;
    double fPct = (_targetFat * 9) / totalKcal;

    if (fPct < 0.15) {
      warnings.add('warning_fat_danger_low'.tr(context));
    }
    if (pPct < 0.15) {
      warnings.add('warning_protein_extremely_low'.tr(context));
    }

    if (_selectedGoal == 'fat') {
      if (totalKcal >= tdee) {
        warnings.add('warning_calories_too_high_fat'.tr(context));
      }
      if (cPct > 0.45) warnings.add('warning_carbs_high_fat'.tr(context));
      if (pPct < 0.25) warnings.add('warning_protein_low_fat'.tr(context));
      if (fPct > 0.40) warnings.add('warning_fat_too_high_fat'.tr(context));

      final metrics = ref.read(bodyMetricsProvider).value;
      double weight = metrics?.weight ?? 0.0;
      if (weight > 0 && _targetFat > weight * 1.0) {
        warnings.add(
          "${'warning_fat_excessive_weight'.tr(context)}${(weight * 0.8).toInt()}-${weight.toInt()}g.",
        );
      } else if (weight <= 0 && _targetFat > 80) {
        warnings.add('warning_fat_high_cut'.tr(context));
      }
    } else if (_selectedGoal == 'bulk') {
      if (totalKcal < tdee) {
        warnings.add('warning_calories_too_low_bulk'.tr(context));
      }
      if (pPct > 0.35) {
        warnings.add('warning_protein_excessive_bulk'.tr(context));
      }
      if (cPct < 0.35) warnings.add('warning_carbs_low_bulk'.tr(context));
      if (fPct > 0.35) warnings.add('warning_fat_high_bulk'.tr(context));
    }

    return warnings;
  }

  void _selectGoal(String goal, int kcal) {
    if (_selectedGoal != goal) {
      _meals.forEach((key, _) => _meals[key] = []);
      _savePlanToPrefs();
    }
    _rebuild(() {
      _selectedGoal = goal;
    });
    _updateMacrosFromKcal(kcal);
  }

  Future<void> _pickTime(String mealName) async {
    final initialTime =
        _mealTimes[mealName] ?? const TimeOfDay(hour: 8, minute: 0);
    final picked = await showTimePicker(
      context: context,
      initialTime: initialTime,
      builder: (context, child) {
        return Theme(
          data: ThemeData.light().copyWith(
            colorScheme: const ColorScheme.light(primary: Hp.orange),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      _rebuild(() {
        _mealTimes[mealName] = picked;
      });
      unawaited(_savePlanToPrefs());
    }
  }

  void _showAddCustomMealDialog(BuildContext context) {
    final TextEditingController nameController = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'add_custom_meal'.tr(context),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(
            hintText: 'meal_name_hint'.tr(context),
            hintStyle: TextStyle(fontSize: 14.sp),
          ),
          autofocus: true,
          textCapitalization: TextCapitalization.words,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'cancel'.tr(context),
              style: TextStyle(color: Hp.muted, fontSize: 14.sp),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              final name = nameController.text.trim();
              if (name.isNotEmpty && !_meals.containsKey(name)) {
                _rebuild(() {
                  _meals[name] = [];
                  _mealTimes[name] = const TimeOfDay(hour: 15, minute: 0);
                });
                _savePlanToPrefs();
                Navigator.pop(ctx);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Hp.orange,
            ),
            child: Text(
              'add'.tr(context),
              style: TextStyle(color: Hp.onOrange, fontSize: 14.sp),
            ),
          ),
        ],
      ),
    );
  }

  void _scheduleAllAlarms(BuildContext context) {
    _meals.forEach((mealName, foods) {
      if (foods.isNotEmpty && _mealTimes.containsKey(mealName)) {
        final time = _mealTimes[mealName]!;
        AlarmService().scheduleMealAlarm(
          id: mealName.hashCode.abs(),
          title: "${'time_for_meal'.tr(context)}$mealName!",
          body: "${'dont_forget_track_meal'.tr(context)}${foods.length}",
          time: time,
        );
      }
    });
  }

  void _finishAndSave(BuildContext context) async {
    int curKcal = _getLoggedKcal();
    int diff = (curKcal - _targetKcal).abs();

    if (diff > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('please_add_meals_diff'.tr(context)),
          backgroundColor: NexusPalette.fat,
        ),
      );
      return;
    }

    unawaited(_savePlanToPrefs());
    _scheduleAllAlarms(context);

    List<DietTemplateMeal> finalMeals = [];
    _meals.forEach((name, foods) {
      int cals = foods.fold(0, (s, f) => s + f.totalCalories.round());
      int p = foods.fold(0, (s, f) => s + f.totalProtein.round());
      int c = foods.fold(0, (s, f) => s + f.totalCarbs.round());
      int fA = foods.fold(0, (s, f) => s + f.totalFat.round());
      int fib = foods.fold(0, (s, f) => s + f.totalFiber.round());

      finalMeals.add(
        DietTemplateMeal(
          mealName: name,
          calories: cals,
          macros: Macros(protein: p, carbs: c, fat: fA, fiber: fib),
          items: foods
              .map(
                (f) => DietTemplateItem(
                  name: f.name,
                  // Saved plan shows the real logged weight in grams.
                  amount: '${f.grams.round()}g',
                  calories: f.totalCalories.round(),
                ),
              )
              .toList(),
        ),
      );
    });

    final template = DietTemplateModel(
      id: 'custom_plan',
      bodyType: 'Custom',
      goal: _selectedGoal,
      title: 'my_custom_plan'.tr(context),
      totalCalories: _targetKcal,
      waterLiters: _targetWaterLiters,
      macros: Macros(
        protein: _targetProtein,
        carbs: _targetCarbs,
        fat: _targetFat,
        fiber: _targetFiber,
      ),
      numberOfMeals: _meals.length,
      meals: finalMeals,
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'nutrition_active_template_json',
      jsonEncode(template.toJson()),
    );
    await prefs.setString('nutrition_last_flow_path', '/daily_meal_plan');
    if (!prefs.containsKey('nutrition_plan_start_date')) {
      await prefs.setString(
        'nutrition_plan_start_date',
        DateTime.now().toIso8601String(),
      );
    }

    if (mounted) {
      final currentUser = ref.read(currentUserModelProvider).asData?.value;
      AdManager().showInterstitialIfAppropriate(currentUser);
      
      unawaited(widget.navigatorKey.currentState!.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => DailyMealPlanScreen(template: template),
        ),
      ));
    }
  }

  /// A Material icon per meal slot, replacing the emoji set (🌅 ☀️ 🌙 🍎 ⚡ 😴
  /// 🍽️) this used to return.
  ///
  /// These were the APP's own decorative emoji, not the user's — drawn by the
  /// system font at whatever weight and colour the platform chose, and never
  /// matching the icons beside them. The coach's and the user's own emoji
  /// elsewhere in the app stay; these were ours to fix.
  ///
  /// Same matching, same order, same fallback.
  DuoIcon _getMealIcon(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('break')) return PhosphorIconsDuotone.sunHorizon;
    if (lower.contains('lunch')) return PhosphorIconsDuotone.sun;
    if (lower.contains('din')) return PhosphorIconsDuotone.moon;
    if (lower.contains('snack')) return PhosphorIconsDuotone.cookie;
    if (lower.contains('pre')) return PhosphorIconsDuotone.lightning;
    if (lower.contains('sleep')) return PhosphorIconsDuotone.moon;
    return PhosphorIconsDuotone.forkKnife;
  }

  // ============== WIDGETS ==============
}
