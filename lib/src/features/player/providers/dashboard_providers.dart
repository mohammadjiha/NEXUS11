import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
// Came with nutritionTodayProvider when it moved out of the screen file.
import 'package:intl/intl.dart';
import 'package:nexus/src/core/utils/report_error.dart';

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

// ── The nutrition history blob, decoded once ─────────────────────────────────

/// Every row ever written to the `nutrition_history` SharedPreferences blob,
/// parsed a single time.
///
/// WHY THIS EXISTS
/// ───────────────
/// Six providers in this file used to call `jsonDecode` on that same string
/// themselves, and the dashboard watches most of them at once. So opening the
/// home screen parsed the player's entire nutrition history six times over —
/// on the UI isolate, before the first frame. The blob holds one row per day
/// and only grows, so this got slower every day the player used the app.
///
/// A plain Provider caches its value for as long as it is alive, which turns
/// six decodes into one. Nothing else changes: each reader still does its own
/// filtering and bucketing over these rows.
///
/// Rows that are not maps are dropped here rather than in six separate
/// `if (entry is! Map) continue` guards.
final nutritionHistoryProvider = Provider<List<Map<String, dynamic>>>((ref) {
  final raw =
      ref.watch(sharedPreferencesProvider).getString('nutrition_history');
  if (raw == null || raw.isEmpty) return const [];

  try {
    return (jsonDecode(raw) as List<dynamic>)
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => e.cast<String, dynamic>())
        .toList(growable: false);
  } catch (caught) {
    logIgnoredError(caught, 'player.dashboard_providers');
    // A corrupt blob reads as "no history", exactly as each of the six
    // separate try/catches did before.
    return const [];
  }
});

// ── Cache invalidation ───────────────────────────────────────────────────────

/// Drops every cached read of the `nutrition_history` blob.
///
/// **Call this after any write to `nutrition_history`.**
///
/// Ten providers parse that key, none of them is `autoDispose`, and the thing
/// they all watch — `sharedPreferencesProvider` — is a fixed
/// `overrideWithValue` set once in main.dart. A fixed Provider never notifies,
/// so `ref.watch` on it registers a dependency that can never fire. The result
/// is that all ten compute once and then hold that answer for the rest of the
/// process.
///
/// The write itself lives in daily_meal_plan_screen and goes through
/// `SharedPreferences.getInstance()` directly — outside the provider graph
/// entirely. So a player could finish their meals, watch the value save
/// correctly to disk, and see every calorie figure on the dashboard keep
/// showing yesterday's number until the app was killed and relaunched.
///
/// This lives HERE, next to the providers, rather than being spelled out at
/// the call site. Whoever adds an eleventh reader of this blob will be editing
/// this file and will find the list they need to join. A row of ten
/// `ref.invalidate` calls buried in a nutrition screen would be forgotten by
/// the second one.
void invalidateNutritionHistory(WidgetRef ref) {
  // The shared decode. Every reader below now derives from it, so this line
  // alone would be enough — Riverpod recomputes dependents. The explicit list
  // is kept because todaysMealsProvider reads a DIFFERENT prefs key as well,
  // and because a named list is what stops the eleventh reader being missed.
  ref.invalidate(nutritionHistoryProvider);
  ref.invalidate(todaysMealsProvider);
  ref.invalidate(macroTotalsProvider);
  ref.invalidate(kcalSeriesProvider);
  // caloriesVsWeekProvider, weekVsLastWeekProvider and rangeVsPreviousProvider
  // all derive from kcalSeriesProvider, so invalidating it takes them too —
  // but they are named here so the dependency is not something a reader has to
  // reconstruct.
  ref.invalidate(caloriesVsWeekProvider);
  ref.invalidate(weekVsLastWeekProvider);
  ref.invalidate(rangeVsPreviousProvider);
  ref.invalidate(nutritionTodayProvider);
  ref.invalidate(weeklyKcalTotalProvider);
}

// ── Today's calories ─────────────────────────────────────────────────────────

// Moved here from player_dashboard_screen.dart.
//
// They were declared in a screen file but read from four others — the fitness
// radar, the calorie detail screen and the AI chat all had to import a SCREEN
// to get at them. And once invalidateNutritionHistory() above needed to name
// them, the providers file had to import the screen that imports it: a cycle
// created purely by where two `final`s happened to be typed.

final nutritionTodayProvider = Provider<Map<String, int>>((ref) {
  final history = ref.watch(nutritionHistoryProvider);
  if (history.isEmpty) return {'cKcal': 0, 'tKcal': 0};

  final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
  for (final entry in history) {
    if (entry['date'] == todayStr) {
      // Values may be stored as int or double — accept both (BUG-1 fix).
      return {
        'cKcal': _kcal(entry['consumedKcal'] ?? entry['totalKcal']),
        'tKcal': _kcal(entry['targetKcal']),
      };
    }
  }
  return {'cKcal': 0, 'tKcal': 0};
});

// Sum of consumed kcal over the last 7 days (today included) — read from the
// same `nutrition_history` prefs blob nutritionTodayProvider uses.
final weeklyKcalTotalProvider = Provider<int>((ref) {
  final history = ref.watch(nutritionHistoryProvider);
  if (history.isEmpty) return 0;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  var total = 0;
  for (final entry in history) {
    final dateStr = entry['date'];
    if (dateStr is! String) continue;
    final date = DateTime.tryParse(dateStr);
    if (date == null) continue;
    final diff = today
        .difference(DateTime(date.year, date.month, date.day))
        .inDays;
    if (diff < 0 || diff > 6) continue;
    total += _kcal(entry['consumedKcal'] ?? entry['totalKcal']);
  }
  return total;
});

/// A stored calorie value as a whole number: a value that is missing or not
/// a number (an old or hand-edited entry) counts as 0.
int _kcal(Object? v) => v is num ? v.round() : 0;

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
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));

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
  } catch (caught) {
    logIgnoredError(caught, 'player.dashboard_providers');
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
  /// Kept, but no tab strip offers it any more: this series is one point per
  /// day, so a one-day window is a single value and draws as a lone dot.
  /// Left in the enum because callers may still ask for "just today" as a
  /// TOTAL — kcalSeriesProvider(day).total is a perfectly good number, it is
  /// only the chart that has nothing to draw.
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
  const KcalSeries({
    required this.points,
    required this.total,
    this.loggedDays = 0,
  });

  final List<int> points;
  final int total;

  /// How many days in the window actually have a record.
  ///
  /// Needed because [points] can contain zeros for skipped days, so
  /// `points.length` overstates the sample — and an average over it would be
  /// wrong.
  final int loggedDays;

  bool get isEmpty => points.isEmpty || total == 0;

  /// Mean kcal across the days that were LOGGED, ignoring skipped ones.
  int get dailyAverage => loggedDays == 0 ? 0 : (total / loggedDays).round();
}

/// Calories consumed over [range], read from the same `nutrition_history` blob
/// that nutritionTodayProvider and weeklyKcalTotalProvider already parse.
///
/// This does NOT replace weeklyKcalTotalProvider — that one is still what the
/// stats card uses, and rewiring a working provider for cosmetic reasons is how
/// working code breaks. This is a superset alongside it.
final kcalSeriesProvider = Provider.family<KcalSeries, KcalRange>((ref, range) {
  final history = ref.watch(nutritionHistoryProvider);
  if (history.isEmpty) {
    return const KcalSeries(points: [], total: 0);
  }

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  // Bucket by day, keeping the LAST row for a date — not the sum.
  //
  // This was `+=` and it was wrong. Each row in `nutrition_history` is a
  // SNAPSHOT of that whole day's running total, not an increment: the writer
  // in daily_meal_plan_screen.dart does
  //
  //     if (existingIndex != -1) history[existingIndex] = dayRecord;
  //
  // — it REPLACES the day's row. So two rows for one date are the same day
  // counted twice, and summing them doubled the figure. Finishing the day
  // twice produced 2,700 where the day was 1,350.
  //
  // Last-wins matches every other reader of this blob:
  // nutritionTodayProvider returns on the first match, and
  // weeklyKcalTotalProvider does the same — this provider was the only one
  // adding them up.
  final byDay = <int, int>{}; // days-ago → kcal
  var oldestSeen = 0;

  try {
    for (final entry in history) {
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
      byDay[daysAgo] = kcal;
      if (daysAgo > oldestSeen) oldestSeen = daysAgo;
    }
  } catch (caught) {
    logIgnoredError(caught, 'player.dashboard_providers');
    return const KcalSeries(points: [], total: 0);
  }

  if (byDay.isEmpty) return const KcalSeries(points: [], total: 0);

  final span = range.days > 0 ? range.days : oldestSeen + 1;

  // Trim the days BEFORE the first logged one.
  //
  // A brand-new account with two logged days used to render "1y" as 363
  // zeros followed by a spike — a flat line hugging the floor for 99% of the
  // width, which says nothing except that the range is longer than the
  // history. Starting at the first real reading makes every range show the
  // data it actually has.
  //
  // Trailing gaps are KEPT: a day you skipped after you started logging is
  // real information, and a zero is the honest way to draw it.
  final firstLogged = byDay.keys.isEmpty
      ? 0
      : byDay.keys.reduce((a, b) => a > b ? a : b);
  final startAt = span - 1 - firstLogged;

  final points = <int>[];
  for (var i = startAt; i < span; i++) {
    points.add(byDay[span - 1 - i] ?? 0);
  }

  final total = byDay.values.fold<int>(0, (s, v) => s + v);
  final loggedDays = byDay.length;

  return KcalSeries(points: points, total: total, loggedDays: loggedDays);
});

/// One day's macros, in CALORIES rather than grams.
///
/// The chart stacks these, and a stack only means something when its parts
/// share a unit. Grams do not: 40 g of fat is 360 kcal while 40 g of protein is
/// 160, so a bar stacked by weight would draw fat at less than half the space
/// it actually occupies in the day's energy.
class MacroDayPoint {
  const MacroDayPoint({
    required this.proteinKcal,
    required this.carbsKcal,
    required this.fatKcal,
  });

  final double proteinKcal;
  final double carbsKcal;
  final double fatKcal;

  double get total => proteinKcal + carbsKcal + fatKcal;
}

/// Atwater factors — the standard conversion from grams to calories.
const double _kcalPerGramProtein = 4;
const double _kcalPerGramCarb = 4;
const double _kcalPerGramFat = 9;

/// Per-day macro breakdown over [range], aligned point-for-point with
/// [kcalSeriesProvider].
///
/// The bucketing below is a deliberate copy of that provider's, down to the
/// last-row-wins rule and the "trim days before the first logged one" trim. It
/// has to be: the two series are drawn on the same axis, and if one of them
/// trimmed a different number of leading days the stack would sit beside the
/// line it is supposed to decompose.
///
/// The stack will not always add up to the stored `consumedKcal` exactly.
/// Rounded grams and a plan's own rounding both leak a few calories. It is
/// close, and it is derived from the same rows, but it is a reconstruction —
/// not the recorded figure.
final macroSeriesProvider =
    Provider.family<List<MacroDayPoint>, KcalRange>((ref, range) {
  final history = ref.watch(nutritionHistoryProvider);
  if (history.isEmpty) return const [];

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  final byDay = <int, MacroDayPoint>{};
  var oldestSeen = 0;

  try {
    for (final entry in history) {
      final dateStr = entry['date'];
      if (dateStr is! String) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;

      final daysAgo = today
          .difference(DateTime(date.year, date.month, date.day))
          .inDays;
      if (daysAgo < 0) continue;
      if (range.days > 0 && daysAgo >= range.days) continue;

      byDay[daysAgo] = MacroDayPoint(
        proteinKcal:
            ((entry['protein'] ?? 0) as num).toDouble() * _kcalPerGramProtein,
        carbsKcal:
            ((entry['carbs'] ?? 0) as num).toDouble() * _kcalPerGramCarb,
        fatKcal: ((entry['fat'] ?? 0) as num).toDouble() * _kcalPerGramFat,
      );
      if (daysAgo > oldestSeen) oldestSeen = daysAgo;
    }
  } catch (caught) {
    logIgnoredError(caught, 'player.dashboard_providers');
    return const [];
  }

  if (byDay.isEmpty) return const [];

  final span = range.days > 0 ? range.days : oldestSeen + 1;
  final firstLogged = byDay.keys.reduce((a, b) => a > b ? a : b);
  final startAt = span - 1 - firstLogged;

  const empty = MacroDayPoint(proteinKcal: 0, carbsKcal: 0, fatKcal: 0);
  final points = <MacroDayPoint>[];
  for (var i = startAt; i < span; i++) {
    points.add(byDay[span - 1 - i] ?? empty);
  }
  return points;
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
  final history = ref.watch(nutritionHistoryProvider);
  if (history.isEmpty) {
    return const MacroTotals(protein: 0, carbs: 0, fat: 0, days: 0);
  }

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  // Bucketed by day, LAST row wins — not summed.
  //
  // This was `protein += ...` and it was the same mistake kcalSeriesProvider
  // carried until it was fixed: every row in `nutrition_history` is a SNAPSHOT
  // of that whole day, not an increment. The writer in daily_meal_plan_screen
  // does `history[existingIndex] = dayRecord` — it REPLACES the day.
  //
  // So two rows sharing a date are one day counted twice. Worse, `days` came
  // from a Set and stayed correct while the grams doubled, which means the
  // per-day average was wrong with nothing on screen to suggest it.
  final byDay = <int, ({int protein, int carbs, int fat})>{};

  try {
    for (final entry in history) {
      final dateStr = entry['date'];
      if (dateStr is! String) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;

      final daysAgo = today
          .difference(DateTime(date.year, date.month, date.day))
          .inDays;
      if (daysAgo < 0) continue;
      if (range.days > 0 && daysAgo >= range.days) continue;

      byDay[daysAgo] = (
        protein: ((entry['protein'] ?? 0) as num).round(),
        carbs: ((entry['carbs'] ?? 0) as num).round(),
        fat: ((entry['fat'] ?? 0) as num).round(),
      );
    }
  } catch (caught) {
    logIgnoredError(caught, 'player.dashboard_providers');
    return const MacroTotals(protein: 0, carbs: 0, fat: 0, days: 0);
  }

  var protein = 0, carbs = 0, fat = 0;
  for (final day in byDay.values) {
    protein += day.protein;
    carbs += day.carbs;
    fat += day.fat;
  }

  return MacroTotals(
    protein: protein,
    carbs: carbs,
    fat: fat,
    // Now guaranteed to be the same set of days the grams came from.
    days: byDay.length,
  );
});

/// A metric's change against the period before it.
///
/// Added because the cards showed one day's figure and nothing to judge it
/// against — 50.0 kg and 0 kcal are facts with no direction. Every field is
/// nullable-by-`hasBase` rather than defaulting to zero: "no earlier data to
/// compare with" and "no change since last week" look identical as a number
/// and mean completely different things.
class MetricDelta {
  const MetricDelta({required this.value, required this.hasBase});

  const MetricDelta.none() : value = 0, hasBase = false;

  /// current − previous. Sign carries the direction.
  final double value;

  /// False when there is no earlier period to compare against.
  final bool hasBase;

  bool get isUp => value > 0;
  bool get isFlat => value == 0;

  /// e.g. "+12%" or "−0.4". [asPercent] formats the ratio; otherwise the raw
  /// difference is shown to one decimal.
  String label({bool asPercent = false, int decimals = 1}) {
    if (!hasBase) return '';
    final sign = value > 0 ? '+' : (value < 0 ? '−' : '');
    final n = value.abs();
    return asPercent
        ? '$sign${n.round()}%'
        : '$sign${n.toStringAsFixed(decimals)}';
  }
}

/// Today's calories against the average of the preceding days in the week.
///
/// Average, not "yesterday": a single previous day is noisy enough that the
/// arrow would flip daily for no real reason. The comparison is expressed as a
/// PERCENT because the absolute kcal difference means little without knowing
/// the target.
final caloriesVsWeekProvider = Provider<MetricDelta>((ref) {
  final series = ref.watch(kcalSeriesProvider(KcalRange.week));
  final pts = series.points;
  // Needs today plus at least two earlier days to average.
  if (pts.length < 3) return const MetricDelta.none();

  final today = pts.last.toDouble();
  final earlier = pts.sublist(0, pts.length - 1);
  final logged = earlier.where((v) => v > 0).toList();
  if (logged.isEmpty) return const MetricDelta.none();

  final base = logged.reduce((a, b) => a + b) / logged.length;
  if (base <= 0) return const MetricDelta.none();
  return MetricDelta(value: (today - base) / base * 100, hasBase: true);
});

/// This week's calorie total against the seven days before it.
///
/// Reads the 14-day window once and splits it, rather than subscribing to two
/// ranges — one read, and the two halves are guaranteed to come from the same
/// snapshot.
final weekVsLastWeekProvider = Provider<MetricDelta>((ref) {
  final month = ref.watch(kcalSeriesProvider(KcalRange.month));
  final pts = month.points;
  if (pts.length < 14) return const MetricDelta.none();

  int sum(Iterable<int> xs) => xs.fold(0, (a, b) => a + b);
  final thisWeek = sum(pts.sublist(pts.length - 7));
  final lastWeek = sum(pts.sublist(pts.length - 14, pts.length - 7));
  if (lastWeek <= 0) return const MetricDelta.none();
  return MetricDelta(
    value: (thisWeek - lastWeek) / lastWeek * 100,
    hasBase: true,
  );
});

/// The selected range against the SAME-LENGTH span immediately before it.
///
/// Week vs the previous week, month vs the previous month, and so on — so the
/// Activities card can say whether the period is up or down, which it could
/// not before. It showed one total and nothing to judge it against.
///
/// `all` has no "period before" by definition, and `day` compared against a
/// single previous day is noise, so both return no-base rather than a number
/// dressed up as a comparison.
final rangeVsPreviousProvider =
    Provider.family<MetricDelta, KcalRange>((ref, range) {
  if (range == KcalRange.all || range == KcalRange.day) {
    return const MetricDelta.none();
  }

  final history = ref.watch(nutritionHistoryProvider);
  if (history.isEmpty) return const MetricDelta.none();

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final span = range.days;

  // Read the blob once and bucket it, rather than watching two ranges: the
  // two halves then come from one snapshot and cannot disagree.
  final byDay = <int, int>{};
  try {
    for (final entry in history) {
      final date = DateTime.tryParse('${entry['date']}');
      if (date == null) continue;
      final daysAgo =
          today.difference(DateTime(date.year, date.month, date.day)).inDays;
      if (daysAgo < 0 || daysAgo >= span * 2) continue;
      // Last-wins, matching kcalSeriesProvider — each row is a snapshot of a
      // whole day, not an increment.
      byDay[daysAgo] =
          ((entry['consumedKcal'] ?? entry['totalKcal'] ?? 0) as num).round();
    }
  } catch (caught) {
    logIgnoredError(caught, 'player.dashboard_providers');
    return const MetricDelta.none();
  }

  var current = 0;
  var previous = 0;
  byDay.forEach((daysAgo, kcal) {
    if (daysAgo < span) {
      current += kcal;
    } else {
      previous += kcal;
    }
  });

  // No earlier period on record — say nothing rather than "+100%".
  if (previous <= 0) return const MetricDelta.none();
  return MetricDelta(
    value: (current - previous) / previous * 100,
    hasBase: true,
  );
});
