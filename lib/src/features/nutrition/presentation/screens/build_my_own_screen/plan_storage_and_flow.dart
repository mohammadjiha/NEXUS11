part of '../build_my_own_screen.dart';

extension _PlanStorageAndFlow on _BuildMyOwnScreenState {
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
                .map((e) => FoodModel.fromJson(e as String))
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

        _rebuild(() {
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

    final mealsMap = <dynamic, dynamic>{};
    _meals.forEach((key, val) {
      mealsMap[key] = val.map((e) => e.toJson()).toList();
    });

    final timesMap = <dynamic, dynamic>{};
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
      _rebuild(() {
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
    showModalBottomSheet<void>(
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
      _rebuild(() {
        _currentStep--;
      });
      unawaited(_pageController.previousPage(
        duration: AppDurations.standard,
        curve: Curves.easeInOut,
      ));
    } else {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('nutrition_last_flow_path');
      if (mounted) Navigator.pop(context);
    }
  }

  // ============== HELPER METHODS ==============

  int _getLoggedKcal() => _meals.values
      .expand((e) => e)
      .fold(0, (total, item) => total + item.totalCalories.round());

  int _getLoggedProtein() => _meals.values
      .expand((e) => e)
      .fold(0, (total, item) => total + item.totalProtein.round());

  int _getLoggedCarbs() => _meals.values
      .expand((e) => e)
      .fold(0, (total, item) => total + item.totalCarbs.round());

  int _getLoggedFat() => _meals.values
      .expand((e) => e)
      .fold(0, (total, item) => total + item.totalFat.round());

  void _checkWarningsAndStartTimer() {
    _warningTimer?.cancel();
    _rebuild(() {});
  }

  void _showFiberInfoDialog(BuildContext context) {
    showDialog<void>(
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
}
