import 'package:flutter/material.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import '../utils/image_decode.dart';

/// Paths to the icon images under assets/icons/.
///
/// Kept in one place so a swapped file only has to be renamed on disk, and so
/// a typo'd path fails here rather than silently rendering an empty box.
///
/// Every file is a photoreal 3D render on a transparent background, 256x256
/// WebP (10-25 KB each). They carry their own colours, so [AppIcon] does not
/// tint them.
class AppIcons {
  const AppIcons._();

  static const _base = 'assets/icons';

  // Nutrition
  static const aiPlan = '$_base/ai-plan.webp';
  static const coachPlan = '$_base/coach-plan.webp';
  static const customPlan = '$_base/custom-plan.webp';
  static const foodSearch = '$_base/food-search.webp';
  static const supplements = '$_base/supplements.webp';

  // Hub and the «+» sheet
  static const foodScan = '$_base/food-scan.webp';
  static const formCoach = '$_base/form-coach.webp';
  static const aiTracking = '$_base/ai-tracking.webp';
  static const aiChat = '$_base/ai-chat.webp';
  static const exercises = '$_base/exercises.webp';
  static const profile = '$_base/profile.webp';
  static const shop = '$_base/shop.webp';
  static const humanCoach = '$_base/human-coach.webp';

  // Workout
  static const workoutToday = '$_base/workout-today.webp';
  static const restDay = '$_base/rest-day.webp';
  static const workoutAiPlan = '$_base/workout-ai-plan.webp';
  static const workoutDone = '$_base/workout-done.webp';
  static const restTimer = '$_base/rest-timer.webp';
  static const plateCalculator = '$_base/plate-calculator.webp';
  static const spotMe = '$_base/spot-me.webp';
  static const machineScan = '$_base/machine-scan.webp';
  static const watchForm = '$_base/watch-form.webp';

  // Home metrics
  static const calories = '$_base/calories.webp';
  static const heartRate = '$_base/heart-rate.webp';
  static const sleep = '$_base/sleep.webp';
  static const activeEnergy = '$_base/active-energy.webp';
  static const steps = '$_base/steps.webp';
  static const water = '$_base/water.webp';

  // Plan wizard
  static const levelBeginner = '$_base/level-beginner.webp';
  static const levelAdvanced = '$_base/level-advanced.webp';
  static const splitAi = '$_base/split-ai.webp';
  static const splitFullBody = '$_base/split-full-body.webp';
  static const splitUpperLower = '$_base/split-upper-lower.webp';
  static const splitPpl = '$_base/split-ppl.webp';
  static const splitBro = '$_base/split-bro.webp';
  static const splitAdvanced = '$_base/split-advanced.webp';
  static const splitCustom = '$_base/split-custom.webp';
  static const focusMuscle = '$_base/focus-muscle.webp';

  // Workout tab and home cards
  static const welcomeGym = '$_base/welcome-gym.webp';
  static const planCycle = '$_base/plan-cycle.webp';
  static const introWeek = '$_base/intro-week.webp';
  static const weeklyVolume = '$_base/weekly-volume.webp';

  // Nutrition: «build my own» goals and macros
  static const goalBulk = '$_base/goal-bulk.webp';
  static const goalFatLoss = '$_base/goal-fat-loss.webp';
  static const goalMaintain = '$_base/goal-maintain.webp';
  static const goalCustom = '$_base/goal-custom.webp';
  static const macroProtein = '$_base/macro-protein.webp';
  static const macroCarbs = '$_base/macro-carbs.webp';
  static const macroFat = '$_base/macro-fat.webp';

  // Home: weather and the header
  static const weatherClear = '$_base/weather-clear.webp';
  static const weatherPartlyCloudy = '$_base/weather-partly-cloudy.webp';
  static const weatherSnow = '$_base/weather-snow.webp';
  static const weatherStorm = '$_base/weather-storm.webp';
  static const notifications = '$_base/notifications.webp';
  static const calendar = '$_base/calendar.webp';
}

/// Renders an image from assets/icons at a consistent size.
///
/// The set is full-colour artwork, so tinting is off by default: a [color]
/// on a photoreal render would flatten it into a coloured blob. [tintable]
/// stays for a future flat glyph that should take its card's colour.
///
/// [scale] lets a subject that sits small inside its canvas be nudged up
/// per-icon without touching the file.
class AppIcon extends StatelessWidget {
  final String asset;
  final double size;

  /// Applied to monochrome icons only. Ignored when [tintable] is false.
  final Color? color;

  /// False for full-colour artwork that must keep its own palette.
  final bool tintable;

  /// Multiplier on [size] for artwork whose subject sits small inside its
  /// canvas. 1.0 = leave as-is.
  final double scale;

  const AppIcon(
    this.asset, {
    super.key,
    this.size = 26,
    this.color,
    this.tintable = false,
    this.scale = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Image.asset(
          asset,
          width: size * scale,
          height: size * scale,
          // Decode at the drawn size, not the file's 256x256, so a 24-point
          // icon costs a few KB of RAM.
          cacheWidth: decodePx(context, size * scale),
          fit: BoxFit.contain,
          color: tintable ? color : null,
          // A missing/renamed file would otherwise crash the whole screen.
          errorBuilder: (_, _, _) => Icon(
            Icons.image_not_supported_rounded,
            size: size * 0.8,
            color: Hp.faint,
          ),
        ),
      ),
    );
  }
}
