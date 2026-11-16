import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/constants/feature_flags.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/services/gemini_proxy_service.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../profile/data/body_data.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../models/injury_catalog.dart';
import '../../models/routine_model.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/health_screen_provider.dart';
import '../../providers/intro_week_provider.dart';
import '../../providers/plan_questionnaire_provider.dart';
import '../../providers/routines_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../services/coach_tip_service.dart';
import '../../services/exercise_alternatives.dart';
import '../../services/plan_explainer.dart';
import '../../services/workout_plan_engine.dart';
import '../widgets/exercise_swap_sheet.dart';
import '../widgets/not_for_me_sheet.dart';
import '../widgets/training_profile_form.dart';

part 'split_setup_wizard_screen/bottom_cta_and_details.dart';
part 'split_setup_wizard_screen/custom_day_editor.dart';
part 'split_setup_wizard_screen/custom_split_rules.dart';
part 'split_setup_wizard_screen/days_step.dart';
part 'split_setup_wizard_screen/level_step.dart';
part 'split_setup_wizard_screen/plan_preview.dart';
part 'split_setup_wizard_screen/review_step.dart';
part 'split_setup_wizard_screen/split_step.dart';
part 'split_setup_wizard_screen/week_step.dart';

class SplitSetupWizardScreen extends ConsumerStatefulWidget {
  const SplitSetupWizardScreen({super.key});

  @override
  ConsumerState<SplitSetupWizardScreen> createState() =>
      _SplitSetupWizardScreenState();
}

class _SplitSetupWizardScreenState
    extends ConsumerState<SplitSetupWizardScreen> {
  final PageController _pageController = PageController();

  int _currentPage = 0;

  /// The day opened in the plan preview (its routine id), if any.
  String? _openDay;

  @override
  void initState() {
    super.initState();
    // Wakes NEXUS's own model while the player is still here: the plan is asked for at the end of these steps,
    // and a cold start would otherwise eat the time it has to answer
    // before the server hands the plan to Gemini.
    GeminiProxy.warmUp();
  }

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  TextDirection get _textDirection =>
      _isAr ? TextDirection.rtl : TextDirection.ltr;

  String _stepTag(int step) =>
      _isAr ? 'الإعداد · الخطوة $step من 6' : 'SETUP · STEP $step OF 6';

  String _dayName(String value) {
    const ar = {
      'MON': 'الاثنين',
      'TUE': 'الثلاثاء',
      'WED': 'الأربعاء',
      'THU': 'الخميس',
      'FRI': 'الجمعة',
      'SAT': 'السبت',
      'SUN': 'الأحد',
    };
    const en = {
      'MON': 'MON',
      'TUE': 'TUE',
      'WED': 'WED',
      'THU': 'THU',
      'FRI': 'FRI',
      'SAT': 'SAT',
      'SUN': 'SUN',
    };
    return (_isAr ? ar : en)[value.toUpperCase()] ?? value;
  }

  String _dayShort(String value) {
    const ar = {
      'MON': 'اث',
      'TUE': 'ثل',
      'WED': 'أر',
      'THU': 'خم',
      'FRI': 'جم',
      'SAT': 'سب',
      'SUN': 'أح',
    };
    return _isAr ? (ar[value.toUpperCase()] ?? value) : value.substring(0, 3);
  }

  String _categoryLabel(String value) {
    if (!_isAr) return value;
    const map = {
      'Chest': 'صدر',
      'Back': 'ظهر',
      'Legs': 'أرجل',
      'Shoulders': 'أكتاف',
      'Biceps': 'بايسبس',
      'Triceps': 'ترايسبس',
      'Core': 'بطن',
      'Arms': 'ذراعين',
      'Recovery': 'استشفاء',
      'Push': 'دفع',
      'Pull': 'سحب',
      'Upper Body': 'علوي',
      'Lower Body': 'سفلي',
      'Full Body': 'شامل',
      'Shoulders & Arms': 'أكتاف وذراعين',
    };
    var result = value;
    for (final entry in map.entries) {
      result = result.replaceAll(entry.key, entry.value);
    }
    return result;
  }

  String _workoutTitle(String value) {
    if (!_isAr) return value;
    const exact = {
      'Upper Body': 'الجزء العلوي',
      'Lower Body': 'الجزء السفلي',
      'Leg Day': 'يوم الأرجل',
      'Legs Day': 'يوم الأرجل',
      'Arms Day': 'يوم الذراعين',
      'Shoulders & Arms Day': 'أكتاف وذراعين',
      'Shoulders & Arms': 'أكتاف وذراعين',
      'Push Day': 'يوم الدفع',
      'Pull Day': 'يوم السحب',
      'Chest Day': 'يوم الصدر',
      'Back Day': 'يوم الظهر',
      'Shoulders Day': 'يوم الأكتاف',
      'Biceps Day': 'يوم البايسبس',
      'Triceps Day': 'يوم الترايسبس',
      'Core Day': 'يوم البطن',
      'Full Body': 'تمرين كامل الجسم',
      'Full Body Day': 'يوم كامل الجسم',
      'Rest Day': 'راحة',
      'Recovery Day': 'يوم استشفاء',
    };
    // Also handle a trailing " Day" the exact map didn't cover (e.g. a new
    // muscle) → "يوم <muscle>" instead of leaving "Day" in English.
    if (exact[value] != null) return exact[value]!;
    if (value.endsWith(' Day')) {
      final base = value.substring(0, value.length - 4);
      return 'يوم ${_categoryLabel(base)}';
    }
    return _categoryLabel(value);
  }

  void _nextPage() {
    if (_currentPage < 5) {
      _pageController.animateToPage(
        _currentPage + 1,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    } else {
      ref.read(splitSetupStatusProvider.notifier).completeSetup();
    }
  }

  void _prevPage() {
    if (_currentPage > 0) {
      _pageController.animateToPage(
        _currentPage - 1,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            _buildTopBar(),
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (index) {
                  setState(() => _currentPage = index);
                  // The page with the plan: the AI builds it right away.
                  if (index == 4) _autoBuildAi();
                },
                children: [
                  _buildStepLevel(context),
                  _buildStepProfile(),
                  _buildStep1(context),
                  _buildStep2(),
                  _buildStep3(context),
                  _buildStep4(context),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomCTA(),
    );
  }

  // Muscle groups the player can assign to a custom day (Firebase groups).
  static const List<String> _customMuscleOptions = [
    'Chest',
    'Back',
    'Shoulders',
    'Legs',
    'Biceps',
    'Triceps',
    'Abs',
    'Traps',
    'Forearms',
  ];

  /// Recommended maximum muscle groups to train in a single custom day — keeps
  /// the session focused and recoverable.
  static const int _maxMusclesPerDay = 4;

  /// Large muscles need ~48h recovery: max 2x/week and never on back-to-back
  /// days. Everything else recovers faster: up to 3x/week, consecutive allowed.
  static const Set<String> _largeMuscles = {'Chest', 'Back', 'Legs'};

  /// Core muscle groups a balanced week must cover. With 5+ training days each
  /// of these should be hit at least twice (optimal frequency).
  static const Set<String> _majorMuscles = {
    'Chest',
    'Back',
    'Legs',
    'Shoulders',
  };

  static const List<String> _weekOrder = [
    'MON',
    'TUE',
    'WED',
    'THU',
    'FRI',
    'SAT',
    'SUN',
  ];

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
