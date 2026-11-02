import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/services/ad_manager.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../data/food_repository.dart';
import '../../domain/food_categories.dart';
import '../../domain/models/diet_template_model.dart';
import '../../domain/models/food_model.dart';
import '../../providers/food_image_provider.dart';
import '../../services/alarm_service.dart';
import '../../utils/meal_labels.dart';
import '../widgets/food_filter_bar.dart';
import '../widgets/food_setup_sheet.dart';
import '../widgets/nutrition_settings_sheet.dart';
import 'ai_food_scanner_screen.dart';
import 'barcode_scanner_screen.dart';
import 'daily_meal_plan_screen.dart';
import '../../../../core/design/home_palette.dart';

// Local aliases for the shared tokens, so the widget code below stays
// readable. Change a colour in NexusPalette, not here.
const _kInk = Hp.ink;
const _kMuted = Hp.muted;
const _kFill = Hp.fill;
const _kGreen = Hp.good;

class BuildMyOwnScreen extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final bool autoLoad;
  final int initialStep;
  const BuildMyOwnScreen({
    super.key,
    required this.navigatorKey,
    this.autoLoad = false,
    this.initialStep = 1,
  });

  @override
  ConsumerState<BuildMyOwnScreen> createState() => _BuildMyOwnScreenState();
}

class _BuildMyOwnScreenState extends ConsumerState<BuildMyOwnScreen> {
  late int _currentStep;
  late final PageController _pageController;

  Timer? _warningTimer;
  bool _showWarnings = false;

  // Step 1
  String _selectedGoal = 'fat';

  // Step 2
  int _targetKcal = 2100;
  int _targetProtein = 170;
  int _targetCarbs = 200;
  int _targetFat = 55;
  int _targetFiber = 30;
  double _targetWaterLiters = 3.0;

  // Step 3
  String? _pickerTarget;
  Map<String, List<FoodModel>> _meals = {
    'Breakfast': [],
    'Lunch': [],
    'Dinner': [],
  };
  Map<String, TimeOfDay> _mealTimes = {
    'Breakfast': const TimeOfDay(hour: 7, minute: 0),
    'Lunch': const TimeOfDay(hour: 12, minute: 30),
    'Dinner': const TimeOfDay(hour: 20, minute: 0),
  };

  @override
  void initState() {
    super.initState();
    _currentStep = widget.initialStep;
    _pageController = PageController(initialPage: widget.initialStep - 1);
    _loadSavedPlan();
  }

  @override
  void dispose() {
    _warningTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedPlan() async {
    final prefs = await SharedPreferences.getInstance();
    final savedData = prefs.getString('custom_meal_plan');
    if (savedData != null) {
      try {
        final decoded = jsonDecode(savedData) as Map<String, dynamic>;

        final Map<String, List<FoodModel>> loadedMeals = {};
        if (decoded['meals'] != null) {
          (decoded['meals'] as Map<String, dynamic>).forEach((key, val) {
            loadedMeals[key] = (val as List)
                .map((e) => FoodModel.fromJson(e))
                .toList();
          });
        }

        final Map<String, TimeOfDay> loadedTimes = {};
        if (decoded['times'] != null) {
          (decoded['times'] as Map<String, dynamic>).forEach((key, val) {
            final parts = val.toString().split(':');
            loadedTimes[key] = TimeOfDay(
              hour: int.parse(parts[0]),
              minute: int.parse(parts[1]),
            );
          });
        }

        setState(() {
          _meals = loadedMeals;
          if (loadedTimes.isNotEmpty) _mealTimes = loadedTimes;

          if (decoded['targetKcal'] != null) {
            _targetKcal = (decoded['targetKcal'] as num).toInt();
          }
          if (decoded['targetProtein'] != null) {
            _targetProtein = (decoded['targetProtein'] as num).toInt();
          }
          if (decoded['targetCarbs'] != null) {
            _targetCarbs = (decoded['targetCarbs'] as num).toInt();
          }
          if (decoded['targetFat'] != null) {
            _targetFat = (decoded['targetFat'] as num).toInt();
          }
          if (decoded['targetFiber'] != null) {
            _targetFiber = (decoded['targetFiber'] as num).toInt();
          }
          if (decoded['targetWaterLiters'] != null) {
            _targetWaterLiters = (decoded['targetWaterLiters'] as num)
                .toDouble();
          }
        });

        if (widget.autoLoad &&
            loadedMeals.values.any((list) => list.isNotEmpty)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _finishAndSave(context);
          });
        }
      } catch (e) {
        debugPrint('Error loading plan: $e');
      }
    }
  }

  Future<void> _savePlanToPrefs() async {
    final prefs = await SharedPreferences.getInstance();

    final mealsMap = {};
    _meals.forEach((key, val) {
      mealsMap[key] = val.map((e) => e.toJson()).toList();
    });

    final timesMap = {};
    _mealTimes.forEach((key, val) {
      timesMap[key] = '${val.hour}:${val.minute}';
    });

    final dataToSave = {
      'meals': mealsMap,
      'times': timesMap,
      'targetKcal': _targetKcal,
      'targetProtein': _targetProtein,
      'targetCarbs': _targetCarbs,
      'targetFat': _targetFat,
      'targetFiber': _targetFiber,
      'targetWaterLiters': _targetWaterLiters,
    };

    await prefs.setString('custom_meal_plan', jsonEncode(dataToSave));
  }

  void _nextStep(BuildContext context) {
    if (_currentStep == 2) {
      final warnings = _getMacroWarnings();
      if (warnings.isNotEmpty) {
        // Show the player exactly WHY they can't proceed — every active
        // warning in detail — instead of a generic one-liner snackbar.
        _showMacroWarningsSheet(context, warnings);
        return;
      }
    }
    if (_currentStep < 4) {
      setState(() {
        _currentStep++;
      });
      _pageController.nextPage(
        duration: AppDurations.standard,
        curve: Curves.easeInOut,
      );
    }
  }

  /// Bottom sheet listing every active macro warning in detail, so the
  /// player understands the exact reason the "continue" button is blocked.
  void _showMacroWarningsSheet(BuildContext context, List<String> warnings) {
    showModalBottomSheet(
      // Root navigator: drawn ABOVE the floating tab bar, not under it.
      useRootNavigator: true,
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          // (Was 12.h of bottom padding to clear the tab bar that used to
          // cover this sheet. On the root navigator nothing covers it.)
          padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 2.5.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: BoxDecoration(
                      color: Hp.orangeBg,
                      borderRadius: BorderRadius.circular(3.5.w),
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.warning,
                      color: Hp.orange,
                      size: 20.sp,
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Text(
                      'resolve_warnings_proceed'.tr(context),
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w800,
                        color: _kInk,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 2.h),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: warnings.map((w) {
                      // The stored strings carry a legacy "⚠️ " prefix — the
                      // row already has its own icon, so strip it.
                      final text = w.replaceFirst('⚠️', '').trim();
                      return Padding(
                        padding: EdgeInsets.only(bottom: 1.4.h),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: EdgeInsets.only(top: 0.7.h),
                              child: Container(
                                width: 2.2.w,
                                height: 2.2.w,
                                decoration: const BoxDecoration(
                                  color: Hp.orange,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                            SizedBox(width: 2.5.w),
                            Expanded(
                              child: Text(
                                text,
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  height: 1.6,
                                  fontWeight: FontWeight.w600,
                                  color: Hp.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              SizedBox(height: 1.5.h),
              SizedBox(
                width: double.infinity,
                height: 6.h,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  child: Text(
                    L.t('Got it', 'فهمت'),
                    style: TextStyle(
                      color: Hp.onOrange,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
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

  void _prevStep() async {
    if (_currentStep > 1) {
      setState(() {
        _currentStep--;
      });
      _pageController.previousPage(
        duration: AppDurations.standard,
        curve: Curves.easeInOut,
      );
    } else {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('nutrition_last_flow_path');
      if (mounted) Navigator.pop(context);
    }
  }

  // ============== HELPER METHODS ==============

  int _getLoggedKcal() => _meals.values
      .expand((e) => e)
      .fold(0, (sum, item) => sum + item.totalCalories.round());
  int _getLoggedProtein() => _meals.values
      .expand((e) => e)
      .fold(0, (sum, item) => sum + item.totalProtein.round());
  int _getLoggedCarbs() => _meals.values
      .expand((e) => e)
      .fold(0, (sum, item) => sum + item.totalCarbs.round());
  int _getLoggedFat() => _meals.values
      .expand((e) => e)
      .fold(0, (sum, item) => sum + item.totalFat.round());

  void _checkWarningsAndStartTimer() {
    final w = _getMacroWarnings();
    if (w.isNotEmpty) {
      _warningTimer?.cancel();
      setState(() => _showWarnings = true);
      _warningTimer = Timer(AppDurations.warningAutoDismiss, () {
        if (mounted) setState(() => _showWarnings = false);
      });
    } else {
      setState(() => _showWarnings = false);
    }
  }

  void _showFiberInfoDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(
          'why_track_fiber'.tr(context),
          style: TextStyle(
            fontSize: 19.sp,
            fontWeight: FontWeight.w800,
            color: _kInk,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'fiber_satiety_title'.tr(context),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.sp),
              ),
              Text(
                'fiber_satiety_desc'.tr(context),
                style: TextStyle(
                  fontSize: 14.sp,
                  color: Hp.muted,
                ),
              ),
              SizedBox(height: 1.5.h),
              Text(
                'fiber_digestion_title'.tr(context),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.sp),
              ),
              Text(
                'fiber_digestion_desc'.tr(context),
                style: TextStyle(
                  fontSize: 14.sp,
                  color: Hp.muted,
                ),
              ),
              SizedBox(height: 1.5.h),
              Text(
                'fiber_clean_eating_title'.tr(context),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.sp),
              ),
              Text(
                'fiber_clean_eating_desc'.tr(context),
                style: TextStyle(
                  fontSize: 14.sp,
                  color: Hp.muted,
                ),
              ),
              SizedBox(height: 1.5.h),
              Text(
                'fiber_stable_energy_title'.tr(context),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.sp),
              ),
              Text(
                'fiber_stable_energy_desc'.tr(context),
                style: TextStyle(
                  fontSize: 14.sp,
                  color: Hp.muted,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'got_it'.tr(context),
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w700,
                color: Hp.orangeText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _recalcTotalKcal() {
    setState(() {
      _targetKcal =
          (_targetProtein * 4) + (_targetCarbs * 4) + (_targetFat * 9);
    });
    _checkWarningsAndStartTimer();
  }

  void _updateMacrosFromKcal(int kcal) {
    setState(() {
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
    setState(() {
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
    setState(() {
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
      setState(() {
        _mealTimes[mealName] = picked;
      });
      _savePlanToPrefs();
    }
  }

  void _showAddCustomMealDialog(BuildContext context) {
    final TextEditingController nameController = TextEditingController();
    showDialog(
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
                setState(() {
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

    _savePlanToPrefs();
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
      
      widget.navigatorKey.currentState!.pushReplacement(
        MaterialPageRoute(
          builder: (_) => DailyMealPlanScreen(template: template),
        ),
      );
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

  Widget _buildTopBar(
    String title,
    BuildContext context, {
    bool showSkip = false,
    bool isDone = false,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 1.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (widget.initialStep == 3)
            SizedBox(width: 12.w, height: 12.w)
          else
            GestureDetector(
              onTap: _prevStep,
              child: Container(
                width: 12.w,
                height: 12.w,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    end: 1.w,
                  ), // Adjust to perfectly center the iOS back arrow
                  child: AppGlyph(
                    PhosphorIconsDuotone.caretLeft, matchTextDirection: true,
                    size: 20.sp,
                    color: _kInk,
                  ),
                ),
              ),
            ),
          Row(
            children: List.generate(3, (index) {
              int stepNum = index + 1;
              bool isActive = stepNum == _currentStep;
              bool isPast = stepNum < _currentStep;
              return AnimatedContainer(
                duration: AppDurations.fast,
                margin: EdgeInsets.symmetric(horizontal: 1.w),
                width: isActive ? 6.w : 2.w,
                height: 2.w,
                decoration: BoxDecoration(
                  // One colour for progress, not two. The old bar used green
                  // for finished steps and black for the current one, which
                  // read as three unrelated states instead of one bar filling
                  // up. Green stays reserved for "completed" elsewhere in the
                  // app — a step you can still walk back to isn't that.
                  color: isPast
                      ? Hp.orange.withValues(alpha: 0.45)
                      : (isActive ? Hp.orange : Hp.line),
                  borderRadius: BorderRadius.circular(2.w),
                ),
              );
            }),
          ),
          // Skip + Done(check) actions removed — the sticky bottom button
          // ("متابعة" / "حفظ خطتي") already handles proceeding, so these were
          // redundant. Keep an equal-width spacer so the step dots stay
          // centered.
          if (showSkip || isDone)
            SizedBox(width: 12.w, height: 12.w)
          else
            GestureDetector(
              onTap: () {
                NutritionSettingsSheet.show(
                  context,
                  widget.navigatorKey.currentState!,
                );
              },
              child: Container(
                width: 12.w,
                height: 12.w,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: AppGlyph(
                  PhosphorIconsDuotone.slidersHorizontal,
                  size: 20.sp,
                  color: _kInk,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStepHeader(String step, String title, String sub) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            step,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w900,
              // Was iOS system blue, the one colour on this screen that
              // belonged to no part of the design.
              color: Hp.orangeText,
              letterSpacing: 0.5,
            ),
          ),
          SizedBox(height: 0.8.h),
          Text(
            title,
            style: TextStyle(
              fontSize: 24.sp,
              fontWeight: FontWeight.w900,
              color: _kInk,
              letterSpacing: -0.8,
              height: 1.15,
            ),
          ),
          SizedBox(height: 0.8.h),
          Text(
            sub,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: _kMuted,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCta(String text, VoidCallback onTap, {bool isDisabled = false}) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        5.w,
        2.w,
        5.w,
        // Clears the app's persistent bottom nav bar, which overlays this
        // screen. At 8.h the button's rounded bottom edge landed on the bar's
        // rounded top edge and the two curves read as one stacked shape.
        10.5.h,
      ),
      color: Colors.transparent, // Completely transparent background
      child: ElevatedButton(
        onPressed: isDisabled ? null : onTap,
        style: ElevatedButton.styleFrom(
          // Orange pill, matching every other primary action in the redesign.
          // The disabled tint is the SAME orange at low opacity rather than a
          // grey, so a blocked button still reads as the button it will be.
          backgroundColor: isDisabled
              ? Hp.orange.withValues(alpha: 0.35)
              : Hp.orange,
          disabledBackgroundColor: Hp.orange.withValues(alpha: 0.35),
          padding: EdgeInsets.symmetric(
            vertical: 2.1.h,
          ), // Made the button slightly bigger
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(99),
          ),
          elevation: 0,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              text,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: Hp.onOrange,
              ),
            ),
            SizedBox(width: 2.w),
            AppGlyph(PhosphorIconsDuotone.arrowRight, matchTextDirection: true, color: Hp.onOrange, size: 19.sp),
          ],
        ),
      ),
    );
  }

  // --- STEP 1 UI ---
  // kcalColor was dropped from the signature: the calorie figure is now ink
  // (orange when selected) rather than a per-goal colour, so the four callers
  // no longer have a colour to pass.
  Widget _buildGoalCard(
    String id,
    Widget icon,
    Color iconBg,
    String title,
    String sub,
    int kcalValue,
  ) {
    bool isSel = _selectedGoal == id;
    return GestureDetector(
      onTap: () {
        _selectGoal(id, kcalValue);
      },
      child: AnimatedContainer(
        duration: AppDurations.veryFast,
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.all(4.5.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5.w),
          // Only the selected card carries an outline. Before, every card had
          // one, so picking a goal changed a hairline from grey to black and
          // was easy to miss on a bright screen.
          border: isSel
              ? Border.all(color: Hp.orange, width: 1.8)
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 15.w,
              height: 15.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(4.w),
              ),
              alignment: Alignment.center,
              child: icon,
            ),
            SizedBox(width: 3.5.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: _kInk,
                      letterSpacing: -0.4,
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 0.4.h),
                  Text(
                    sub,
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
                  '$kcalValue',
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    // The four goals used to print their calories in orange,
                    // red, green and purple. Red and green mean "warning" and
                    // "done" everywhere else in the app, so a fat-loss target
                    // in red read as an error. The number is now ink, and
                    // turns orange only on the card you picked.
                    color: isSel ? Hp.orangeText : _kInk,
                  ),
                  // Tajawal ships no Latin digits; without a forced strut the
                  // fallback face sits high and misaligns with the label.
                  strutStyle: StrutStyle(
                    fontSize: 16.sp,
                    forceStrutHeight: true,
                    height: 1.0,
                    leading: 0,
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                ),
                Text(
                  'kcal',
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: _kMuted,
                  ),
                ),
              ],
            ),
            SizedBox(width: 3.w),
            Container(
              width: 6.5.w,
              height: 6.5.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSel ? Hp.orange : Hp.line,
                  width: 2.0,
                ),
                color: isSel ? Hp.orange : Colors.transparent,
              ),
              alignment: Alignment.center,
              child: isSel
                  ? AppGlyph(PhosphorIconsDuotone.check, size: 4.8.w, color: Hp.onOrange)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1(BuildContext context) {
    final metrics = ref.watch(bodyMetricsProvider).value;
    double weight = metrics?.weight ?? 0.0;
    double bmr = metrics?.bmr ?? 0.0;

    int tdee = 2500;
    if (bmr > 0) {
      tdee = (bmr * 1.45).round();
    } else if (weight > 0) {
      tdee = (weight * 2.2 * 15).round();
    }

    return Stack(
      children: [
        Column(
          children: [
            _buildTopBar('set_goal'.tr(context), context),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.only(
                  bottom: 24.h,
                ), // Padding so you can scroll past the CTA
                children: [
                  _buildStepHeader(
                    'step_1_build_my_own'.tr(context),
                    'whats_your_main_goal'.tr(context),
                    'calc_calorie_targets'.tr(context),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4.w),
                    child: Column(
                      children: [
                        _buildGoalCard(
                          'bulk',
                          Padding(
                            padding: EdgeInsets.all(3.2.w),
                            child: Image.asset(
                              'assets/images/gym.png',
                              fit: BoxFit.contain,
                              cacheWidth: decodePx(context, 8.6.w),
                            ),
                          ),
                          // The tile tints stay: four different goals, four
                          // pieces of full-colour artwork. They identify the
                          // goals rather than acting as a brand accent, which
                          // is the same reason the hub keeps its nine.
                          Hp.orangeBg,
                          'lean_bulk'.tr(context),
                          'build_muscle_minimal_fat'.tr(context),
                          tdee + 300,
                        ),
                        _buildGoalCard(
                          'fat',
                          Padding(
                            padding: EdgeInsets.all(3.2.w),
                            child: Image.asset(
                              'assets/images/burn.png',
                              fit: BoxFit.contain,
                              cacheWidth: decodePx(context, 8.6.w),
                            ),
                          ),
                          NexusPalette.scoreLowBg,
                          'fat_loss'.tr(context),
                          'aggressive_cut'.tr(context),
                          tdee - 500,
                        ),
                        _buildGoalCard(
                          'maint',
                          AppGlyph(
                            PhosphorIconsDuotone.scales,
                            size: 24.sp,
                            color: NexusPalette.scoreHigh,
                          ),
                          NexusPalette.scoreHighBg,
                          'maintenance_goal'.tr(context),
                          'keep_current_weight'.tr(context),
                          tdee,
                        ),
                        _buildGoalCard(
                          'custom',
                          Padding(
                            padding: EdgeInsets.all(3.2.w),
                            child: Image.asset(
                              'assets/images/customization.png',
                              fit: BoxFit.contain,
                              cacheWidth: decodePx(context, 8.6.w),
                            ),
                          ),
                          Hp.blueBg,
                          'custom_goal'.tr(context),
                          'set_own_targets'.tr(context),
                          tdee,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        PositionedDirectional(
          start: 0,
          end: 0,
          bottom: 0,
          child: _buildCta(
            'continue_button'.tr(context),
            () => _nextStep(context),
          ),
        ),
      ],
    );
  }

  // --- STEP 2 UI ---
  Widget _buildMacroSlider(
    String title,
    String goalTxt,
    int value,
    int max,
    Color color,
    Function(double) onChanged, {
    VoidCallback? onInfoTap,
  }) {
    double safeMax = max.toDouble();
    if (value.toDouble() > safeMax) safeMax = value.toDouble();

    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 3.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                      if (onInfoTap != null)
                        GestureDetector(
                          onTap: onInfoTap,
                          child: Padding(
                            padding: EdgeInsetsDirectional.only(start: 2.w),
                            child: AppGlyph(
                              PhosphorIconsDuotone.info,
                              size: 17.sp,
                              color: Hp.orangeText,
                            ),
                          ),
                        ),
                    ],
                  ),
                  Text(
                    goalTxt,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${value}g',
                    style: TextStyle(
                      fontSize: 24.sp,
                      fontWeight: FontWeight.w900,
                      color: color,
                    ),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(
            height: 5.h,
            child: SliderTheme(
              data: SliderThemeData(
                activeTrackColor: color,
                inactiveTrackColor: Hp.fill,
                thumbColor: color,
                overlayColor: color.withValues(alpha: 0.1),
                trackHeight: 1.h,
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(
                value: value.toDouble(),
                max: safeMax,
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaterSlider(
    String title,
    String goalTxt,
    double value,
    double max,
    Color color,
    Function(double) onChanged,
  ) {
    double safeMax = max;
    if (value > safeMax) safeMax = value;

    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 3.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  Text(
                    goalTxt,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${value.toStringAsFixed(1)}L',
                    style: TextStyle(
                      fontSize: 24.sp,
                      fontWeight: FontWeight.w900,
                      color: color,
                    ),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(
            height: 5.h,
            child: SliderTheme(
              data: SliderThemeData(
                activeTrackColor: color,
                inactiveTrackColor: Hp.fill,
                thumbColor: color,
                overlayColor: color.withValues(alpha: 0.1),
                trackHeight: 1.h,
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(
                value: value,
                min: 1.0,
                max: safeMax,
                divisions: ((safeMax - 1.0) * 10).toInt(),
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// One −50 / +50 kcal tap target on the orange calorie card.
  Widget _kcalStepper(DuoIcon icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      // opaque, so the whole circle responds and not just the glyph.
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: const BoxDecoration(
          color: Hp.orange,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, color: Hp.onOrange, size: 19.sp),
      ),
    );
  }

  Widget _buildStep2(BuildContext context) {
    return Column(
      children: [
        _buildTopBar('set_macros'.tr(context), context, showSkip: true),
        Expanded(
          child: ListView(
            padding: EdgeInsets.only(bottom: 24.h),
            children: [
              _buildStepHeader(
                'step_2_macro_targets'.tr(context),
                'set_daily_macros'.tr(context),
                'drag_sliders_adjust'.tr(context),
              ),

              // ── Daily calorie total ──
              // Was a black slab. White now, like every other card here — NOT
              // an orange panel, even though it's the hero figure: step 3's
              // equivalent strip carries the blue/orange/red macro bars, which
              // cannot sit on orange. One of the two would have had to be the
              // odd one out, so neither is.
              //
              // The two steppers were also stacked vertically at 8.w each —
              // under Apple's 44pt minimum and easy to hit the wrong one. They
              // are now a horizontal row of larger round taps.
              Container(
                margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
                padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(5.w),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'daily_calories_upper'.tr(context),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700,
                              color: _kMuted,
                            ),
                          ),
                          SizedBox(height: 0.6.h),
                          Text(
                            '$_targetKcal',
                            style: TextStyle(
                              fontSize: 24.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.orangeText,
                              letterSpacing: -1,
                            ),
                            // The fontSize below is REQUIRED, not decorative.
                            //
                            // A StrutStyle that omits it inherits the ambient
                            // DefaultTextStyle's size — 14 — and with
                            // forceStrutHeight on, the line box is pinned to
                            // 14, not to 26. The digits then painted far
                            // outside their own box and straight over the
                            // label above them.
                            //
                            // At 11-14sp the mismatch is small enough to be
                            // invisible, which is why this went unnoticed
                            // everywhere else it was written the same way.
                            strutStyle: StrutStyle(
                              fontSize: 24.sp,
                              forceStrutHeight: true,
                              height: 1.0,
                              leading: 0,
                              leadingDistribution:
                                  TextLeadingDistribution.even,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _kcalStepper(
                      PhosphorIconsDuotone.minus,
                      () {
                        if (_targetKcal > 500) {
                          _scaleMacrosToNewKcal(_targetKcal - 50);
                        }
                      },
                    ),
                    SizedBox(width: 2.5.w),
                    _kcalStepper(
                      PhosphorIconsDuotone.plus,
                      () => _scaleMacrosToNewKcal(_targetKcal + 50),
                    ),
                  ],
                ),
              ),

              Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.w),
                child: Column(
                  children: [
                    _buildMacroSlider(
                      'protein_slider'.tr(context),
                      'muscle_recovery'.tr(context),
                      _targetProtein,
                      300,
                      NexusPalette.protein,
                      (v) {
                        setState(() {
                          _targetProtein = v.toInt();
                        });
                        _recalcTotalKcal();
                      },
                    ),
                    _buildMacroSlider(
                      'carbs_slider'.tr(context),
                      'primary_energy_fuel'.tr(context),
                      _targetCarbs,
                      400,
                      NexusPalette.carbs,
                      (v) {
                        setState(() {
                          _targetCarbs = v.toInt();
                        });
                        _recalcTotalKcal();
                      },
                    ),
                    _buildMacroSlider(
                      'fat_slider'.tr(context),
                      'hormones_brain_health'.tr(context),
                      _targetFat,
                      150,
                      NexusPalette.fat,
                      (v) {
                        setState(() {
                          _targetFat = v.toInt();
                        });
                        _recalcTotalKcal();
                      },
                    ),

                    SizedBox(height: 2.h),
                    Row(
                      children: [
                        Text(
                          'micro_hydration'.tr(context),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.bold,
                            color: Hp.ink,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 1.h),

                    _buildMacroSlider(
                      'fiber_slider'.tr(context),
                      'digestion_satiety'.tr(context),
                      _targetFiber,
                      60,
                      NexusPalette.fiber,
                      (v) {
                        setState(() {
                          _targetFiber = v.toInt();
                        });
                      },
                      onInfoTap: () => _showFiberInfoDialog(context),
                    ),
                    _buildWaterSlider(
                      'water_slider'.tr(context),
                      'daily_hydration_target'.tr(context),
                      _targetWaterLiters,
                      6.0,
                      NexusPalette.water,
                      (v) {
                        setState(() {
                          _targetWaterLiters = v;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _buildCta('continue_build_meals'.tr(context), () => _nextStep(context)),
      ],
    );
  }

  Widget _buildWarningCard(String text) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.h),
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(3.5.w),
        border: Border.all(
          color: Hp.orange.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5.sp,
                color: Hp.ink,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- STEP 3 UI ---
  Widget _buildSummaryStrip(BuildContext context) {
    int curKcal = _getLoggedKcal();
    int rem = _targetKcal - curKcal;
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'logged_today_upper'.tr(context),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                        color: _kMuted,
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Row(
                        // Left-to-right: "1240 / 2755 kcal" is one figure
                        // read as a unit. Laid out RTL it came out as
                        // "kcal 2755 / 1240".
                        textDirection: TextDirection.ltr,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '$curKcal',
                            style: TextStyle(
                              fontSize: 30.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.orangeText,
                              letterSpacing: -1,
                            ),
                          ),
                          Text(
                            ' / $_targetKcal kcal',
                            style: TextStyle(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w700,
                              color: _kMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              // Green/red stay here on purpose: "remaining" vs "over target"
              // is exactly the good/warning split those two colours mean
              // everywhere else in the app. This is the one place on the
              // screen where they carry information.
              Container(
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
                decoration: BoxDecoration(
                  color: rem >= 0
                      ? Hp.good.withValues(alpha: 0.12)
                      : NexusPalette.fat.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  rem >= 0
                      ? "$rem${'remaining_text'.tr(context)}"
                      : "${rem.abs()}${'over_text'.tr(context)}",
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: rem >= 0
                        ? Hp.good
                        : NexusPalette.fat,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          Row(
            children: [
              Expanded(
                child: _buildMiniBar(
                  '${'protein_title'.tr(context)} ${_getLoggedProtein()}${L.t('g', 'غ')}',
                  _getLoggedProtein() /
                      (_targetProtein == 0 ? 1 : _targetProtein),
                  NexusPalette.protein,
                ),
              ),
              SizedBox(width: 1.w),
              Expanded(
                child: _buildMiniBar(
                  '${'carbs_title'.tr(context)} ${_getLoggedCarbs()}${L.t('g', 'غ')}',
                  _getLoggedCarbs() / (_targetCarbs == 0 ? 1 : _targetCarbs),
                  NexusPalette.carbs,
                ),
              ),
              SizedBox(width: 1.w),
              Expanded(
                child: _buildMiniBar(
                  '${'fat_title'.tr(context)} ${_getLoggedFat()}${L.t('g', 'غ')}',
                  _getLoggedFat() / (_targetFat == 0 ? 1 : _targetFat),
                  NexusPalette.fat,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniBar(String label, double pct, Color color) {
    if (pct > 1.0) pct = 1.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 0.6.h,
          width: double.infinity,
          decoration: BoxDecoration(
            // The track was white-at-10%, which was invisible the moment the
            // card behind it stopped being black.
            color: Hp.fill,
            borderRadius: BorderRadius.circular(99),
          ),
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: pct,
            child: Container(
              decoration: BoxDecoration(
                // Blue / orange / red here are the MACRO identity colours,
                // the same three the step-2 sliders use. Left alone: they name
                // protein, carbs and fat rather than signalling status.
                color: color,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
        ),
        SizedBox(height: 0.6.h),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w800,
            color: _kMuted,
          ),
        ),
      ],
    );
  }

  // Converts an entered weight (grams) into the servings multiplier the food
  // stores, so every macro scales by the exact grams the player logs.
  void _setGrams(String mealName, int idx, double grams) {
    final f = _meals[mealName]![idx];
    final base = f.baseGrams;
    final clamped = grams.clamp(1.0, 5000.0);
    final servings = base > 0 ? clamped / base : 1.0;
    setState(() {
      _meals[mealName]![idx] = f.copyWith(servings: servings);
    });
    _savePlanToPrefs();
  }

  // Tap the weight to type an exact value on the numeric keypad.
  void _editWeightDialog(String mealName, int idx, FoodModel f) {
    final ctrl = TextEditingController(text: f.grams.round().toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4.w),
        ),
        title: Text(
          L.t('Weight (g)', 'الوزن (غرام)'),
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w800,
            color: _kInk,
          ),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            suffixText: L.t('g', 'غ'),
            hintText: '${f.baseGrams.round()}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'cancel'.tr(context),
              style: TextStyle(fontSize: 14.sp, color: Hp.muted),
            ),
          ),
          TextButton(
            onPressed: () {
              final g = double.tryParse(ctrl.text.trim());
              Navigator.pop(ctx);
              if (g != null && g > 0) _setGrams(mealName, idx, g);
            },
            child: Text(
              'save'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                color: _kInk,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Weight-in-grams control: − / editable grams / +. The player types the
  // weight; kcal + protein/carbs/fat are computed from it automatically.
  Widget _buildWeightRow(String mealName, int idx, FoodModel f) {
    Widget btn(DuoIcon icon, VoidCallback onTap) => GestureDetector(
      onTap: onTap,
      child: Container(
        width: 8.w,
        height: 8.w,
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.w),
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: 16.sp, color: _kInk),
      ),
    );

    final grams = f.grams;
    return Row(
      children: [
        Text(
          L.t('Weight', 'الوزن'),
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w600,
            color: Hp.muted,
          ),
        ),
        const Spacer(),
        btn(PhosphorIconsDuotone.minus, () => _setGrams(mealName, idx, grams - 5)),
        GestureDetector(
          onTap: () => _editWeightDialog(mealName, idx, f),
          child: Container(
            constraints: BoxConstraints(minWidth: 16.w),
            margin: EdgeInsets.symmetric(horizontal: 1.w),
            padding: EdgeInsets.symmetric(vertical: 0.6.h),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(2.w),
              border: Border.all(color: Hp.line),
            ),
            alignment: Alignment.center,
            child: Text(
              '${grams.round()} ${L.t('g', 'غ')}',
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: _kInk,
              ),
            ),
          ),
        ),
        btn(PhosphorIconsDuotone.plus, () => _setGrams(mealName, idx, grams + 5)),
      ],
    );
  }

  Widget _buildMealCard(String mealName, BuildContext context) {
    final foods = _meals[mealName]!;
    final time = _mealTimes[mealName];
    String timeStr = time != null ? time.format(context) : 'Set Time';
    int mKcal = foods.fold(0, (sum, f) => sum + f.totalCalories.round());
    int mP = foods.fold(0, (sum, f) => sum + f.totalProtein.round());
    int mC = foods.fold(0, (sum, f) => sum + f.totalCarbs.round());
    int mF = foods.fold(0, (sum, f) => sum + f.totalFat.round());

    final hasFood = foods.isNotEmpty;

    return Container(
      margin: EdgeInsetsDirectional.only(bottom: 1.4.h, start: 5.w, end: 5.w),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 3.w, 1.6.h),
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  alignment: Alignment.center,
                  child: AppGlyph(
                    _getMealIcon(mealName),
                    size: 18.sp,
                    // Orange once the meal has food in it, grey while empty —
                    // so a filled-in plan is readable at a glance down the
                    // column of icons.
                    color: hasFood ? Hp.orange : Hp.line,
                  ),
                ),
                SizedBox(width: 3.5.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        localizeMealName(
                          mealName,
                          Localizations.localeOf(context).languageCode,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w900,
                          color: _kInk,
                          letterSpacing: -0.3,
                        ),
                      ),
                      SizedBox(height: 0.3.h),
                      Text(
                        hasFood
                            ? '\u2066$mKcal kcal · P:${mP}g · C:${mC}g · F:${mF}g\u2069'
                            : 'empty_tap_add'.tr(context),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w600,
                          color: Hp.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 2.w),
                // ── Time ──
                // Was plain grey text, with a full-width "Edit Time" button at
                // the bottom of the card doing the actual work. The time is
                // now the button: same _pickTime call, no second control.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _pickTime(mealName),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 2.6.w,
                      vertical: 0.6.h,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.clock,
                          size: 12.sp,
                          color: Hp.muted,
                        ),
                        SizedBox(width: 1.2.w),
                        Text(
                          timeStr,
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w800,
                            color: _kInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // ── Remove meal ──
                // Was a full-width red "Remove Meal" button, half the card's
                // bottom edge. Deleting a whole meal is a rare action and it
                // was drawn with the same weight as adding food to it.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    setState(() {
                      _meals.remove(mealName);
                      _mealTimes.remove(mealName);
                    });
                    _savePlanToPrefs();
                  },
                  child: Padding(
                    padding: EdgeInsets.all(2.w),
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      size: 15.sp,
                      color: Hp.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hasFood)
            Column(
              children: foods.asMap().entries.map((entry) {
                int idx = entry.key;
                FoodModel f = entry.value;
                return Container(
                  margin: EdgeInsets.fromLTRB(3.w, 0, 3.w, 1.2.h),
                  padding: EdgeInsets.fromLTRB(3.w, 1.4.h, 2.w, 1.4.h),
                  decoration: BoxDecoration(
                    // White on the card fill, so each food reads as its own
                    // item. They used to be separated only by a hairline.
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          // The same render the search list and detail page
                          // show, falling back to f.emoji.
                          FoodImage(emoji: f.emoji, size: 9.w, inset: 0.02),
                          SizedBox(width: 2.5.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w800,
                                    color: _kInk,
                                  ),
                                ),
                                SizedBox(height: 0.2.h),
                                Text(
                                  '${f.grams.round()}${L.t('g', 'غ')} · P:${f.totalProtein.round()}g · C:${f.totalCarbs.round()}g · F:${f.totalFat.round()}g',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5.sp,
                                    fontWeight: FontWeight.w600,
                                    color: Hp.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 2.w),
                          Text(
                            '${f.totalCalories.round()}',
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.orangeText,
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
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              setState(() {
                                _meals[mealName]!.removeAt(idx);
                              });
                              _savePlanToPrefs();
                            },
                            child: Padding(
                              padding: EdgeInsets.all(2.w),
                              child: AppGlyph(
                                PhosphorIconsDuotone.x,
                                color: Hp.line,
                                size: 14.sp,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 1.h),
                      // Weight (grams) input — every macro above (kcal / P /
                      // C / F) is computed from the entered weight.
                      _buildWeightRow(mealName, idx, f),
                    ],
                  ),
                );
              }).toList(),
            ),
          // ── Add food ──
          // A dashed outline rather than a filled bar: it's an empty slot
          // waiting to be filled, which is what a dashed edge means.
          Padding(
            padding: EdgeInsets.fromLTRB(3.w, hasFood ? 0 : 0.4.h, 3.w, 1.6.h),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _pickerTarget = mealName),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: 1.4.h),
                decoration: BoxDecoration(
                  color: Hp.orange.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(3.5.w),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AppGlyph(PhosphorIconsDuotone.plus, color: Hp.orange, size: 16.sp),
                    SizedBox(width: 1.8.w),
                    Text(
                      'add_food'.tr(context),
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
        ],
      ),
    );
  }

  Widget _buildStep3(BuildContext context) {
    return Stack(
      children: [
        Column(
          children: [
            _buildTopBar('build_meals'.tr(context), context, isDone: true),
            Expanded(
              child: ListView(
                padding: EdgeInsets.only(bottom: 2.h),
                children: [
                  _buildSummaryStrip(context),
                  _buildStepHeader(
                    'step_3_build_meals'.tr(context),
                    'add_your_meals'.tr(context),
                    'tap_plus_add_food'.tr(context),
                  ),
                  ..._meals.keys.map((name) => _buildMealCard(name, context)),
                  GestureDetector(
                    onTap: () => _showAddCustomMealDialog(context),
                    child: Container(
                      margin: EdgeInsets.symmetric(
                        horizontal: 4.w,
                        vertical: 1.h,
                      ),
                      padding: EdgeInsets.all(3.w),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(3.5.w),
                        border: Border.all(
                          color: Hp.line,
                          style: BorderStyle.none,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AppGlyph(
                            PhosphorIconsDuotone.plus,
                            color: Hp.orangeText,
                            size: 18.sp,
                          ),
                          SizedBox(width: 2.5.w),
                          Text(
                            'add_custom_meal'.tr(context),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: Hp.orangeText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _buildCta(
              'save_my_plan'.tr(context),
              () => _nextStep(context),
              isDisabled: (_getLoggedKcal() - _targetKcal).abs() > 100,
            ),
          ],
        ),
        if (_pickerTarget != null)
          _FoodPickerOverlay(
            targetMeal: _pickerTarget!,
            onClose: () => setState(() => _pickerTarget = null),
            onAdd: (food) {
              setState(() {
                _meals[_pickerTarget!]!.add(food);
              });
              _savePlanToPrefs();
            },
          ),
      ],
    );
  }

  // --- STEP 4 UI ---
  Widget _buildStep4(BuildContext context) {
    return Container(
      color: Colors.white,
      width: double.infinity,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // One flat disc with a plain tick.
          //
          // It used to be a tinted circle, plus a 2px ring, plus a 20px green
          // glow, around a `verified` icon that is ITSELF a starburst with a
          // tick in it — four concentric decorations for one piece of news, on
          // a page where nothing else has a border or a shadow.
          Container(
            width: 26.w,
            height: 26.w,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Hp.good.withValues(alpha: 0.12),
            ),
            alignment: Alignment.center,
            child: AppGlyph(
              PhosphorIconsDuotone.check,
              color: Hp.good,
              size: 34.sp,
            ),
          ),
          SizedBox(height: 3.h),
          Text(
            'plan_saved'.tr(context),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 24.sp,
              fontWeight: FontWeight.w900,
              color: _kInk,
              letterSpacing: -1,
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(9.w, 1.2.h, 9.w, 3.h),
            child: Text(
              'custom_nutrition_ready'.tr(context),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w600,
                color: Hp.muted,
                height: 1.6,
              ),
            ),
          ),
          // One card holding all four, not a 2x2 grid of separate boxes.
          // These are four readings of the same plan; four bordered tiles read
          // as four unrelated facts, and the 2x2 arrangement invented a
          // relationship between kcal/protein and carbs/fat that isn't there.
          Container(
            margin: EdgeInsets.symmetric(horizontal: 5.w),
            padding: EdgeInsets.symmetric(vertical: 2.2.h, horizontal: 2.w),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(5.w),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildStatBox(
                  'daily_kcal_upper'.tr(context),
                  '$_targetKcal',
                  Hp.orange,
                ),
                _buildStatBox(
                  'protein_upper'.tr(context),
                  '${_targetProtein}g',
                  NexusPalette.protein,
                ),
                _buildStatBox(
                  'carbs_upper'.tr(context),
                  '${_targetCarbs}g',
                  NexusPalette.carbs,
                ),
                _buildStatBox(
                  'fat_upper'.tr(context),
                  '${_targetFat}g',
                  NexusPalette.fat,
                ),
              ],
            ),
          ),
          SizedBox(height: 4.h),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 5.w),
            child: ElevatedButton(
              onPressed: () => _finishAndSave(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: Hp.orange,
                elevation: 0,
                minimumSize: Size(double.infinity, 6.5.h),
                // Pill, matching every other primary action in the redesign.
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              child: Text(
                'start_logging_today'.tr(context),
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.onOrange,
                ),
              ),
            ),
          ),
          SizedBox(height: 1.2.h),
          TextButton(
            onPressed: _prevStep,
            style: TextButton.styleFrom(
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 1.2.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            child: Text(
              'edit_plan'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Hp.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatBox(String lbl, String val, Color color) {
    return Column(
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 19.sp,
            fontWeight: FontWeight.w900,
            color: color,
            letterSpacing: -0.5,
          ),
          // Tajawal ships no Latin digits, and the strut MUST carry its own
          // fontSize — without it the line box is pinned to the ambient
          // default (14) and the glyphs paint outside it.
          strutStyle: StrutStyle(
            fontSize: 19.sp,
            forceStrutHeight: true,
            height: 1.0,
            leading: 0,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
        SizedBox(height: 0.6.h),
        Text(
          lbl,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w700,
            color: Hp.muted,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.initialStep != 3,
      child: Scaffold(
        backgroundColor: Hp.fill,
        body: SafeArea(
          child: PageView(
            controller: _pageController,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _buildStep1(context),
              _buildStep2(context),
              _buildStep3(context),
              _buildStep4(context),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sort options for the food picker — mirrors the main food-search screen.
enum _PickerSort { none, caloriesLowToHigh, caloriesHighToLow }

class _FoodPickerOverlay extends ConsumerStatefulWidget {
  final String targetMeal;
  final VoidCallback onClose;
  final Function(FoodModel) onAdd;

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

  /// Manual food entry — the user types a name and its macros for anything
  /// the database doesn't carry (home cooking, a local dish, a restaurant
  /// meal). Produces a normal [FoodModel] so it flows into the meal exactly
  /// like a searched food; the id is prefixed `custom_` so it never collides
  /// with a database food.
  void _showManualFoodSheet({String initialName = ''}) {
    final nameCtrl = TextEditingController(text: initialName);
    final gramsCtrl = TextEditingController(text: '100');
    final kcalCtrl = TextEditingController();
    final proteinCtrl = TextEditingController();
    final carbsCtrl = TextEditingController();
    final fatCtrl = TextEditingController();
    String error = '';

    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      // Root navigator: the tab bar used to float over this form and its
      // submit button.
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.only(
            // On the root navigator now, so only the keyboard and the
            // system inset need clearing — no tab bar floats over it.
            bottom: MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).viewPadding.bottom +
                2.h,
            left: 5.w,
            right: 5.w,
            top: 2.5.h,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.t('Add food manually', 'إضافة طعام يدويًا'),
                  style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  L.t('Enter the food name and its values.',
                      'اكتب اسم الطعام وقيمه الغذائية.'),
                  style: TextStyle(
                      fontSize: 12.5.sp, color: Hp.muted),
                ),
                SizedBox(height: 2.h),
                _manualField(
                  controller: nameCtrl,
                  label: L.t('Food name', 'اسم الطعام'),
                  hint: L.t('e.g. Mansaf', 'مثال: منسف'),
                ),
                SizedBox(height: 1.4.h),
                _manualField(
                  controller: gramsCtrl,
                  label: L.t('Serving weight (g)', 'وزن الحصة (غرام)'),
                  hint: '100',
                  numeric: true,
                ),
                SizedBox(height: 1.4.h),
                _manualField(
                  controller: kcalCtrl,
                  label: L.t('Calories (kcal)', 'السعرات (kcal)'),
                  hint: '0',
                  numeric: true,
                ),
                SizedBox(height: 1.4.h),
                Row(
                  children: [
                    Expanded(
                      child: _manualField(
                        controller: proteinCtrl,
                        label: L.t('Protein (g)', 'بروتين (غ)'),
                        hint: '0',
                        numeric: true,
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: _manualField(
                        controller: carbsCtrl,
                        label: L.t('Carbs (g)', 'كارب (غ)'),
                        hint: '0',
                        numeric: true,
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: _manualField(
                        controller: fatCtrl,
                        label: L.t('Fat (g)', 'دهون (غ)'),
                        hint: '0',
                        numeric: true,
                      ),
                    ),
                  ],
                ),
                if (error.isNotEmpty) ...[
                  SizedBox(height: 1.2.h),
                  Text(
                    error,
                    style: TextStyle(
                        fontSize: 12.5.sp, color: Hp.orangeText),
                  ),
                ],
                SizedBox(height: 2.5.h),
                GestureDetector(
                  onTap: () {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) {
                      setSheet(() => error =
                          L.t('Enter a food name.', 'اكتب اسم الطعام.'));
                      return;
                    }
                    final kcal = double.tryParse(kcalCtrl.text.trim()) ?? 0;
                    if (kcal <= 0) {
                      setSheet(() => error = L.t(
                          'Enter the calories.', 'اكتب عدد السعرات.'));
                      return;
                    }
                    final grams =
                        double.tryParse(gramsCtrl.text.trim()) ?? 100;
                    final food = FoodModel(
                      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                      name: name,
                      nameAr: name,
                      emoji: '🍽️',
                      servingSize: '${grams.toInt()}g',
                      calories: kcal,
                      protein: double.tryParse(proteinCtrl.text.trim()) ?? 0,
                      carbs: double.tryParse(carbsCtrl.text.trim()) ?? 0,
                      fat: double.tryParse(fatCtrl.text.trim()) ?? 0,
                      fiber: 0,
                      gymScore: 0,
                      tags: const ['custom'],
                    );
                    Navigator.pop(ctx);
                    widget.onAdd(food);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content:
                            Text("$name${'added_exclamation'.tr(context)}"),
                        duration: AppDurations.shortDelay,
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                    widget.onClose();
                  },
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(vertical: 1.8.h),
                    decoration: BoxDecoration(
                      color: Hp.orange,
                      borderRadius: BorderRadius.circular(3.5.w),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      L.t('Add to meal', 'أضِف للوجبة'),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.onOrange,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _manualField({
    required TextEditingController controller,
    required String label,
    required String hint,
    bool numeric = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w700,
            color: Hp.muted,
          ),
        ),
        SizedBox(height: 0.5.h),
        TextField(
          controller: controller,
          keyboardType:
              numeric ? const TextInputType.numberWithOptions(decimal: true) : null,
          style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle:
                TextStyle(fontSize: 12.5.sp, color: Hp.faint),
            filled: true,
            fillColor: Hp.fill,
            isDense: true,
            contentPadding:
                EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.4.h),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide:
                  const BorderSide(color: Hp.orange, width: 1.4),
            ),
          ),
        ),
      ],
    );
  }

  /// Sort sheet — same three options as the main food-search screen.
  void _showSortSheet() {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 1.h),
              child: Text(
                L.t('Sort by', 'ترتيب حسب'),
                style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
              ),
            ),
            _sortTile(ctx, L.t('Default', 'الافتراضي'), _PickerSort.none),
            _sortTile(ctx, L.t('Calories: low to high', 'السعرات: من الأقل'),
                _PickerSort.caloriesLowToHigh),
            _sortTile(ctx, L.t('Calories: high to low', 'السعرات: من الأعلى'),
                _PickerSort.caloriesHighToLow),
            SizedBox(height: 1.h),
          ],
        ),
      ),
    );
  }

  Widget _sortTile(BuildContext ctx, String title, _PickerSort option) {
    final selected = _sortOption == option;
    return ListTile(
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14.sp,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
          color: selected ? Hp.orangeText : _kInk,
        ),
      ),
      trailing: selected
          ? AppGlyph(PhosphorIconsDuotone.check,
              color: Hp.orangeText, size: 18.sp)
          : null,
      onTap: () {
        setState(() => _sortOption = option);
        Navigator.pop(ctx);
      },
    );
  }

  /// A new category or include-filter changes what the server should send;
  /// a shelf or an allergen only narrows what's already loaded.
  void _setFilter(FoodFilter next) {
    final reload =
        next.category != _filter.category ||
        (next.category == null &&
            next.includeTags.firstOrNull != _filter.includeTags.firstOrNull) ||
        (next.isEmpty != _filter.isEmpty);
    setState(() {
      _filter = next;
      if (reload && _currentQuery.isEmpty) {
        _lastDoc = null;
        _hasMore = true;
        _searchResults.clear();
      }
    });
    if (reload && _currentQuery.isEmpty) _fetchFoods();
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
                    if (result != null && mounted) {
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
                    if (!mounted) return;
                    final result = await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AIFoodScannerScreen(),
                      ),
                    );
                    if (result != null && result is FoodModel && mounted) {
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
}
