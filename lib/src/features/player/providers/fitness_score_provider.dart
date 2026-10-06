import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../nutrition/data/water_repository.dart';
import '../../profile/providers/body_metrics_provider.dart';
import '../../wearables/providers/wearables_provider.dart';
import '../../wearables/services/health_service.dart';
import 'dashboard_providers.dart' show nutritionTodayProvider;

/// The six axes of the fitness radar.
enum ScoreAxis { calorie, bmi, bpm, hydration, sleep, steps }

/// One axis of the radar.
///
/// [ratio] is null when the underlying data simply isn't there — no meal plan,
/// no InBody scan, no watch connected. That is deliberately distinct from a
/// ratio of 0.0, which means "we measured you and you scored badly". The radar
/// draws the first as a gap and the second as a point near the centre.
class AxisScore {
  const AxisScore({
    required this.axis,
    required this.ratio,
    required this.display,
  });

  final ScoreAxis axis;
  final double? ratio;
  final String display;

  bool get hasData => ratio != null;
}

class FitnessScore {
  const FitnessScore({required this.axes, required this.overall});

  final List<AxisScore> axes;

  /// 0–100, or null when fewer than [_minAxesForScore] axes have data. A score
  /// averaged over one or two axes isn't a fitness score, it's a coin flip with
  /// extra steps — and printing it would imply a completeness the data lacks.
  final int? overall;

  Iterable<AxisScore> get measured => axes.where((a) => a.hasData);
}

/// Below this many measured axes the overall number is withheld.
const int _minAxesForScore = 3;

/// Scores the player across six axes, from data the app already collects.
///
/// Every axis is normalised to 0..1 where 1 is "ideal", using published healthy
/// ranges rather than invented curves. The ranges are written out beside each
/// calculation so they can be argued with — they are judgement calls, not
/// measurements, and a coach may well want to move them.
final fitnessScoreProvider = Provider<FitnessScore>((ref) {
  final metrics = ref.watch(bodyMetricsProvider).value ?? const BodyMetrics();
  final nutrition = ref.watch(nutritionTodayProvider);
  final bpm = ref.watch(heartRateProvider).asData?.value;
  final steps = ref.watch(stepsProvider).asData?.value;
  final sleep = ref.watch(sleepSummaryProvider).asData?.value;
  final waterMl = ref.watch(waterTodayProvider).asData?.value;
  final waterGoalMl = ref.watch(waterGoalProvider);

  final axes = <AxisScore>[
    _calorieAxis(nutrition),
    _bmiAxis(metrics),
    _bpmAxis(bpm),
    _waterAxis(waterMl, waterGoalMl),
    _sleepAxis(sleep),
    _stepsAxis(steps, ref.watch(stepGoalProvider)),
  ];

  final measured = axes.where((a) => a.hasData).toList();
  final int? overall;
  if (measured.length < _minAxesForScore) {
    overall = null;
  } else {
    final sum = measured.fold<double>(0, (s, a) => s + a.ratio!);
    overall = ((sum / measured.length) * 100).round();
  }

  return FitnessScore(axes: axes, overall: overall);
});

// ── Axis calculations ────────────────────────────────────────────────────────

/// Scores [value] against a healthy band, graded rather than pass/fail.
///
/// The first version of this returned a flat 1.0 anywhere inside [low]..[high].
/// That made the radar useless: a BMI of 18.6 and one of 24.8 both drew a spike
/// pinned to the outer ring, so two very different players produced identical
/// shapes and nearly identical scores. A plateau at the maximum erases exactly
/// the variation the chart exists to show.
///
/// Now the curve peaks at the band's midpoint and tapers outwards:
///
///   midpoint          → 1.00
///   band edge         → [edgeScore]
///   [falloff] beyond  → 0.00
///
/// So "inside the healthy range" still scores well — the edge never drops below
/// [edgeScore] — but where inside it you sit is visible.
double gradedBand(
  double value, {
  required double low,
  required double high,
  required double falloff,
  double edgeScore = 0.75,
}) {
  final mid = (low + high) / 2;
  final halfWidth = (high - low) / 2;

  if (value >= low && value <= high) {
    if (halfWidth <= 0) return 1;
    final offset = (value - mid).abs() / halfWidth; // 0 at mid, 1 at an edge
    return (1 - (1 - edgeScore) * offset).clamp(0.0, 1.0).toDouble();
  }

  final distance = value < low ? low - value : value - high;
  return (edgeScore * (1 - distance / falloff)).clamp(0.0, 1.0).toDouble();
}


/// Peaks when the day's intake matches the plan's target, falling away in BOTH
/// directions: eating double the target is as far from the plan as eating none.
AxisScore _calorieAxis(Map<String, int> nutrition) {
  final consumed = nutrition['cKcal'] ?? 0;
  final target = nutrition['tKcal'] ?? 0;
  if (target <= 0) {
    // No plan means no target to be measured against — not a score of zero.
    return const AxisScore(
      axis: ScoreAxis.calorie,
      ratio: null,
      display: '--',
    );
  }
  final ratio = consumed / target;
  final score = (1 - (1 - ratio).abs()).clamp(0.0, 1.0);
  return AxisScore(
    axis: ScoreAxis.calorie,
    ratio: score.toDouble(),
    display: '$consumed / $target',
  );
}

/// WHO healthy range is 18.5–24.9. Full marks inside it, tapering to zero six
/// points outside on either side.
AxisScore _bmiAxis(BodyMetrics m) {
  final bmi = m.bmi;
  if (bmi <= 0) {
    return const AxisScore(axis: ScoreAxis.bmi, ratio: null, display: '--');
  }
  return AxisScore(
    axis: ScoreAxis.bmi,
    ratio: gradedBand(bmi, low: 18.5, high: 24.9, falloff: 6),
    display: bmi.toStringAsFixed(1),
  );
}

/// CAVEAT: healthService.getLatestHeartRate() returns the most recent reading
/// in the last 24h, which is not necessarily a RESTING rate — a reading taken
/// mid-set will be high and will score badly through no fault of the player.
/// Scored generously for that reason: anything from 50 to 85 is full marks.
AxisScore _bpmAxis(int? bpm) {
  if (bpm == null || bpm <= 0) {
    return const AxisScore(axis: ScoreAxis.bpm, ratio: null, display: '--');
  }
  return AxisScore(
    axis: ScoreAxis.bpm,
    ratio: gradedBand(bpm.toDouble(), low: 50, high: 85, falloff: 40),
    display: '$bpm',
  );
}

/// Water DRUNK today against the plan's target.
///
/// This axis used to show total-body-water percentage from the InBody scan.
/// That was a poor fit for a daily radar in two ways: the number only moves
/// when someone enters a new scan, so the axis looked frozen; and the row
/// already opened WaterDetailScreen, which logs drinking water — the chart said
/// one thing and its own tap target said another.
///
/// Body-water percentage is still a real measurement, and it still shows on the
/// profile alongside the rest of the InBody fields. It just isn't a *daily*
/// habit, which is what every other axis here measures.
///
/// No penalty for exceeding the target: unlike calories, drinking somewhat more
/// than the plan asks for is not a miss.
AxisScore _waterAxis(int? drankMl, int goalMl) {
  if (drankMl == null || goalMl <= 0) {
    return const AxisScore(
      axis: ScoreAxis.hydration,
      ratio: null,
      display: '--',
    );
  }
  return AxisScore(
    axis: ScoreAxis.hydration,
    ratio: (drankMl / goalMl).clamp(0.0, 1.0).toDouble(),
    display: '$drankMl / $goalMl',
  );
}

/// 7–9 hours is the adult recommendation; full marks in that band.
AxisScore _sleepAxis(SleepSummary? sleep) {
  final minutes = sleep?.totalAsleep.inMinutes ?? 0;
  if (minutes <= 0) {
    return const AxisScore(axis: ScoreAxis.sleep, ratio: null, display: '--');
  }
  final hours = minutes / 60.0;
  return AxisScore(
    axis: ScoreAxis.sleep,
    ratio: gradedBand(hours, low: 7, high: 9, falloff: 3),
    display: '${hours.toStringAsFixed(1)}h',
  );
}

/// The player's own daily goal (10,000 unless they changed it). Linear,
/// capped — walking twice the goal is good but it doesn't make the rest of
/// the radar better.
AxisScore _stepsAxis(int? steps, int goal) {
  if (steps == null || steps <= 0) {
    return const AxisScore(axis: ScoreAxis.steps, ratio: null, display: '--');
  }
  return AxisScore(
    axis: ScoreAxis.steps,
    // The same goal the steps detail ring fills against, so the two cannot
    // disagree about what "100%" means.
    ratio: (steps / goal).clamp(0.0, 1.0).toDouble(),
    display: '$steps',
  );
}
