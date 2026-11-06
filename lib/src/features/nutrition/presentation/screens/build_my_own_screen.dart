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
import '../../../../core/design/home_palette.dart';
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

part 'build_my_own_screen/food_picker_overlay.dart';
part 'build_my_own_screen/food_picker_sheets.dart';
part 'build_my_own_screen/goal_step.dart';
part 'build_my_own_screen/macros_step.dart';
part 'build_my_own_screen/meals_step.dart';
part 'build_my_own_screen/plan_calculations.dart';
part 'build_my_own_screen/plan_storage_and_flow.dart';
part 'build_my_own_screen/summary_step.dart';

// Local aliases for the shared tokens, so the widget code below stays
// readable. Change a colour in NexusPalette, not here.
const _kInk = Hp.ink;
const _kMuted = Hp.muted;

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

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
