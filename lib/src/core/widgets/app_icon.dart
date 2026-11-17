import 'package:flutter/material.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import '../utils/image_decode.dart';

/// Paths to the PNG icons under assets/icons/.
///
/// Kept in one place so a swapped file only has to be renamed on disk, and so
/// a typo'd path fails here rather than silently rendering an empty box.
class AppIcons {
  const AppIcons._();

  static const _base = 'assets/icons';

  // Nutrition
  static const aiPlan = '$_base/ai-plan.png';
  static const coachPlan = '$_base/coach-plan.png';
  static const customPlan = '$_base/custom-plan.png';
  static const foodSearch = '$_base/food-search.png';
  static const supplements = '$_base/supplements.png';

  // Hub
  static const foodScan = '$_base/food-scan.png';
  static const formCoach = '$_base/form-coach.png';
  static const aiTracking = '$_base/ai-tracking.png';
  static const aiChat = '$_base/ai-chat.png';
  static const exercises = '$_base/exercises.png';
  static const profile = '$_base/profile.png';
  static const shop = '$_base/shop.png';
  static const humanCoach = '$_base/human-coach.png';

  // Photoreal 3D renders (WebP, full colour: pass tintable: false).
  static const workoutToday = '$_base/workout-today.webp';
  static const restDay = '$_base/rest-day.webp';
  static const workoutAiPlan = '$_base/workout-ai-plan.webp';
  static const workoutDone = '$_base/workout-done.webp';
  static const humanCoach3d = '$_base/human-coach.webp';
  static const aiChat3d = '$_base/ai-chat.webp';
  static const aiTracking3d = '$_base/ai-tracking.webp';
  static const steps = '$_base/steps.webp';
  static const calories = '$_base/calories.webp';
  static const heartRate = '$_base/heart-rate.webp';
  static const sleep = '$_base/sleep.webp';
  static const activeEnergy = '$_base/active-energy.webp';
  static const weatherClear = '$_base/weather-clear.webp';
  static const weatherPartlyCloudy = '$_base/weather-partly-cloudy.webp';
  static const weatherSnow = '$_base/weather-snow.webp';
  static const weatherStorm = '$_base/weather-storm.webp';
  static const weatherCloudy = '$_base/weather-cloudy.webp';
  static const weatherRain = '$_base/weather-rain.webp';
  static const calendar = '$_base/calendar.webp';
  static const splitAi = '$_base/split-ai.webp';
  static const splitAdvanced = '$_base/split-advanced.webp';
  static const planCycle = '$_base/plan-cycle.webp';
  static const introWeek = '$_base/intro-week.webp';
  static const weeklyVolume = '$_base/weekly-volume.webp';
}


/// Renders a PNG icon from assets/icons at a consistent size.
///
/// The set is deliberately mixed: some files are flat monochrome glyphs, some
/// are thin outlines, some are full-colour 3D clipart. That's a design choice
/// the app owner made knowingly.
///
/// This widget does what can still be normalised without editing the artwork:
///
///  • **One size for all.** The source files are 512×512 but their subjects
///    occupy very different fractions of the canvas, so identical box sizes
///    still read as different weights. [scale] lets a too-small subject be
///    nudged up per-icon without touching the file.
///  • **Tint only where it's safe.** Monochrome glyphs are recoloured to match
///    their card ([color]); colourful clipart is left alone, because tinting it
///    would flatten it into a coloured blob.
///
/// Set [tintable] false for any icon that carries its own colours.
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
    this.tintable = true,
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
          // Every icon file is 512x512 — 1 MB of RAM each once decoded, for a
          // glyph drawn at about 24 points. Thirteen of them on the hub was
          // thirteen megabytes of artwork that needs well under one.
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
