import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/shared_preferences_provider.dart';
import '../../auth/data/auth_repository.dart';
import '../../nutrition/data/coach_nutrition_repository.dart';
import '../../nutrition/domain/models/diet_template_model.dart';

/// Read-only providers backing the redesigned player dashboard.
///
/// Everything here READS state that other features already own and write. No
/// provider in this file mutates anything, opens a new Firestore listener that
/// wasn't already open, or replaces an existing provider — the redesign needed
/// the dashboard to *see* data it previously had no access to, nothing more.

// ── Today's meals ────────────────────────────────────────────────────────────

/// One meal, flattened to exactly what the dashboard card renders.
///
/// The two plan sources model meals differently — the coach's [CoachMeal]
/// carries per-food rows that have to be summed, while [DietTemplateMeal] has
/// its macros precomputed. Normalising here keeps that difference out of the
/// widget layer.
class DashMeal {
  const DashMeal({
    required this.name,
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.time = '',
    this.icon = '',
  });

  final String name;
  final int kcal;
  final int protein;
  final int carbs;
  final int fat;

  /// Free-text time from the coach's plan (e.g. "8:00 AM"). Empty for
  /// self-selected templates, which don't carry per-meal times.
  final String time;

  /// The emoji the coach picked for this meal. Empty for template meals.
  ///
  /// Coach meal names are free text ("سناك ما بعد التمرين"), so there is no
  /// closed set to map to photographs the way template names allow. The coach
  /// already chose a glyph, though — showing it beats guessing at a picture.
  final String icon;
}

/// Today's meals, coach plan first, then the player's own saved template.
///
/// Returns an empty list when the player has neither — the dashboard hides the
/// whole section in that case rather than showing an empty shell.
///
/// Priority matches the rest of the nutrition feature: a coach-written plan
/// always wins. It is never blended with the self-plan, for the same reason
/// todaysRoutineProvider refuses to blend workout sources — a half-coach,
/// half-self day is a plan neither of them prescribed.
final todaysMealsProvider = Provider<List<DashMeal>>((ref) {
  final uid = ref.watch(authStateProvider).asData?.value?.uid;

  // ── Coach plan ─────────────────────────────────────────────────────────────
  if (uid != null && uid.isNotEmpty) {
    final coachPlan = ref.watch(coachNutritionPlanProvider(uid)).asData?.value;
    final coachMeals = coachPlan?.meals ?? const [];
    if (coachMeals.isNotEmpty) {
      return coachMeals
          .map(
            (m) => DashMeal(
              name: m.name,
              kcal: m.totalCalories,
              // The coach model stores macros as doubles (grams, summed across
              // foods); the card shows whole grams.
              protein: m.totalProtein.round(),
              carbs: m.totalCarbs.round(),
              fat: m.totalFat.round(),
              time: m.time,
              icon: m.icon.trim(),
            ),
          )
          .toList();
    }
  }

  // ── Player's own template ──────────────────────────────────────────────────
  // Same prefs key nutrition_flow_coordinator.dart reads to decide whether the
  // player has an active plan at all, so the two can never disagree.
  final raw = ref
      .watch(sharedPreferencesProvider)
      .getString('nutrition_active_template_json');
  if (raw == null || raw.isEmpty) return const [];

  try {
    final template = DietTemplateModel.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
    return template.meals
        .map(
          (m) => DashMeal(
            name: m.mealName,
            kcal: m.calories,
            protein: m.macros.protein,
            carbs: m.macros.carbs,
            fat: m.macros.fat,
          ),
        )
        .toList();
  } catch (_) {
    // A corrupt blob must not take the dashboard down with it.
    return const [];
  }
});

/// Maps a meal name to its card photo.
///
/// The 90-plan JSON contains exactly seven meal names, so this covers every
/// template meal. "Meal 2/3/4/5" are positional labels that describe no
/// particular dish, so they cycle through three neutral balanced plates rather
/// than claiming the plan calls for a specific food.
String mealImageFor(String mealName) {
  final n = mealName.toLowerCase().trim();
  if (n.contains('breakfast')) return 'breakfast';
  if (n.contains('dinner')) return 'dinner';
  if (n.contains('snack')) return 'snack';

  final match = RegExp(r'meal\s*(\d+)').firstMatch(n);
  if (match != null) {
    final index = int.tryParse(match.group(1) ?? '') ?? 0;
    // Meal 2 → a, Meal 3 → b, Meal 4 → c, Meal 5 → a again.
    const variants = ['meal_a', 'meal_b', 'meal_c'];
    return variants[(index - 2).clamp(0, 999) % variants.length];
  }
  return 'default';
}

// ── Calorie history over a range ─────────────────────────────────────────────

/// Time spans offered by the Activities chart's tab strip.
enum KcalRange {
  day(1),
  week(7),
  month(30),
  year(365),
  all(0);

  const KcalRange(this.days);

  /// Number of days back to include. `0` means "everything on record".
  final int days;
}

/// One point per day, oldest first, plus the total across the span.
class KcalSeries {
  const KcalSeries({required this.points, required this.total});

  final List<int> points;
  final int total;

  bool get isEmpty => points.isEmpty || total == 0;
}

/// Calories consumed over [range], read from the same `nutrition_history` blob
/// that nutritionTodayProvider and weeklyKcalTotalProvider already parse.
///
/// This does NOT replace weeklyKcalTotalProvider — that one is still what the
/// stats card uses, and rewiring a working provider for cosmetic reasons is how
/// working code breaks. This is a superset alongside it.
final kcalSeriesProvider = Provider.family<KcalSeries, KcalRange>((ref, range) {
  final raw = ref.watch(sharedPreferencesProvider).getString(
    'nutrition_history',
  );
  if (raw == null || raw.isEmpty) {
    return const KcalSeries(points: [], total: 0);
  }

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  // Bucket by day so duplicate rows for one date sum instead of overwriting.
  final byDay = <int, int>{}; // days-ago → kcal
  var oldestSeen = 0;

  try {
    final entries = jsonDecode(raw) as List<dynamic>;
    for (final entry in entries) {
      if (entry is! Map) continue;
      final dateStr = entry['date'];
      if (dateStr is! String) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;

      final daysAgo = today
          .difference(DateTime(date.year, date.month, date.day))
          .inDays;
      // Future-dated rows are corrupt (or the device clock moved) — skip.
      if (daysAgo < 0) continue;
      if (range.days > 0 && daysAgo >= range.days) continue;

      final kcal = ((entry['consumedKcal'] ?? entry['totalKcal'] ?? 0) as num)
          .round();
      byDay[daysAgo] = (byDay[daysAgo] ?? 0) + kcal;
      if (daysAgo > oldestSeen) oldestSeen = daysAgo;
    }
  } catch (_) {
    return const KcalSeries(points: [], total: 0);
  }

  if (byDay.isEmpty) return const KcalSeries(points: [], total: 0);

  final span = range.days > 0 ? range.days : oldestSeen + 1;
  final points = List<int>.generate(span, (i) => byDay[span - 1 - i] ?? 0);
  final total = byDay.values.fold<int>(0, (s, v) => s + v);

  return KcalSeries(points: points, total: total);
});

/// "SAT 22 AUG" style label for the header chip.
///
/// Locale-aware DateFormat works fine in this app (_buildTopBar already uses
/// it — flutter_localizations initialises intl's date symbols for the active
/// locale), so this map is not a workaround. It exists because the design's
/// chip wants an ALL-CAPS short form: DateFormat('EEE') yields "Sat", and
/// Arabic has no conventional three-letter abbreviation to match it. Hardcoding
/// the twelve months is the smaller evil next to post-processing DateFormat's
/// output differently per language.
String dashboardDateLabel(DateTime date, bool isAr) {
  const daysEn = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  const daysAr = [
    'الاثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];
  const monthsEn = [
    'JAN',
    'FEB',
    'MAR',
    'APR',
    'MAY',
    'JUN',
    'JUL',
    'AUG',
    'SEP',
    'OCT',
    'NOV',
    'DEC',
  ];
  const monthsAr = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  final day = isAr ? daysAr[date.weekday - 1] : daysEn[date.weekday - 1];
  final month = isAr ? monthsAr[date.month - 1] : monthsEn[date.month - 1];
  return '$day ${date.day} $month';
}

// ── Macro history ────────────────────────────────────────────────────────────

/// Grams of each macro over a span, summed from `nutrition_history`.
class MacroTotals {
  const MacroTotals({
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.days,
  });

  final int protein;
  final int carbs;
  final int fat;

  /// How many days actually contributed. Zero means nothing was logged in the
  /// span — distinct from three days of logging that all came to zero grams.
  final int days;

  int get total => protein + carbs + fat;
  bool get isEmpty => days == 0 || total == 0;

  /// Share of total grams, 0..1. Note this is grams, not calories: protein and
  /// carbs carry 4 kcal/g against fat's 9, so a 40% fat slice by weight is a
  /// much larger share of the energy. The screen labels the unit to match.
  double share(int grams) => total == 0 ? 0 : grams / total;
}

/// Macros consumed over [range].
///
/// daily_meal_plan_screen writes `protein` / `carbs` / `fat` into each day's
/// nutrition_history record alongside the calories, so this is the same blob
/// kcalSeriesProvider reads — no extra storage, no extra sync.
final macroTotalsProvider = Provider.family<MacroTotals, KcalRange>((
  ref,
  range,
) {
  final raw = ref.watch(sharedPreferencesProvider).getString(
    'nutrition_history',
  );
  if (raw == null || raw.isEmpty) {
    return const MacroTotals(protein: 0, carbs: 0, fat: 0, days: 0);
  }

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  var protein = 0, carbs = 0, fat = 0;
  final seenDays = <int>{};

  try {
    final entries = jsonDecode(raw) as List<dynamic>;
    for (final entry in entries) {
      if (entry is! Map) continue;
      final dateStr = entry['date'];
      if (dateStr is! String) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;

      final daysAgo = today
          .difference(DateTime(date.year, date.month, date.day))
          .inDays;
      if (daysAgo < 0) continue;
      if (range.days > 0 && daysAgo >= range.days) continue;

      protein += ((entry['protein'] ?? 0) as num).round();
      carbs += ((entry['carbs'] ?? 0) as num).round();
      fat += ((entry['fat'] ?? 0) as num).round();
      seenDays.add(daysAgo);
    }
  } catch (_) {
    return const MacroTotals(protein: 0, carbs: 0, fat: 0, days: 0);
  }

  return MacroTotals(
    protein: protein,
    carbs: carbs,
    fat: fat,
    days: seenDays.length,
  );
});
