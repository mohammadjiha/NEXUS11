import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../profile/providers/body_metrics_provider.dart';
import '../../wearables/providers/wearables_provider.dart';
import '../../wearables/services/health_service.dart';
import '../presentation/screens/player_dashboard_screen.dart'
    show nutritionTodayProvider;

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
  final metrics = ref.watch(bodyMetricsProvider).value ?? BodyMetrics();
  final nutrition = ref.watch(nutritionTodayProvider);
  final bpm = ref.watch(heartRateProvider).asData?.value;
  final steps = ref.watch(stepsProvider).asData?.value;
  final sleep = ref.watch(sleepSummaryProvider).asData?.value;

  final axes = <AxisScore>[
    _calorieAxis(nutrition),
    _bmiAxis(metrics),
    _bpmAxis(bpm),
    _hydrationAxis(metrics),
    _sleepAxis(sleep),
    _stepsAxis(steps),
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
  const low = 18.5, high = 24.9, falloff = 6.0;
  final double score;
  if (bmi >= low && bmi <= high) {
    score = 1;
  } else {
    final distance = bmi < low ? low - bmi : bmi - high;
    score = (1 - distance / falloff).clamp(0.0, 1.0).toDouble();
  }
  return AxisScore(
    axis: ScoreAxis.bmi,
    ratio: score,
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
  const low = 50, high = 85, falloff = 40.0;
  final double score;
  if (bpm >= low && bpm <= high) {
    score = 1;
  } else {
    final distance = bpm < low ? low - bpm : bpm - high;
    score = (1 - distance / falloff).clamp(0.0, 1.0).toDouble();
  }
  return AxisScore(axis: ScoreAxis.bpm, ratio: score, display: '$bpm');
}

/// Total-body-water percentage from the InBody scan — NOT how much the player
/// drank today, which the app does not track at all. Healthy reference ranges
/// differ by sex: roughly 50–65% for men, 45–60% for women.
AxisScore _hydrationAxis(BodyMetrics m) {
  // Percentage, derived from the absolute litres the scan reports.
  final percent = (m.weight > 0 && m.water > 0)
      ? (m.water / m.weight) * 100
      : 0.0;
  if (percent <= 0) {
    return const AxisScore(
      axis: ScoreAxis.hydration,
      ratio: null,
      display: '--',
    );
  }
  // Mirrors the exact check BodyMetrics.withCalculatedDefaults uses, so the
  // two never disagree about who is female.
  final isFemale = m.gender.trim().toLowerCase() == 'female';
  final low = isFemale ? 45.0 : 50.0;
  final high = isFemale ? 60.0 : 65.0;
  const falloff = 10.0;

  final double score;
  if (percent >= low && percent <= high) {
    score = 1;
  } else {
    final distance = percent < low ? low - percent : percent - high;
    score = (1 - distance / falloff).clamp(0.0, 1.0).toDouble();
  }
  return AxisScore(
    axis: ScoreAxis.hydration,
    ratio: score,
    display: '${percent.toStringAsFixed(0)}%',
  );
}

/// 7–9 hours is the adult recommendation; full marks in that band.
AxisScore _sleepAxis(SleepSummary? sleep) {
  final minutes = sleep?.totalAsleep.inMinutes ?? 0;
  if (minutes <= 0) {
    return const AxisScore(axis: ScoreAxis.sleep, ratio: null, display: '--');
  }
  final hours = minutes / 60.0;
  const low = 7.0, high = 9.0, falloff = 3.0;
  final double score;
  if (hours >= low && hours <= high) {
    score = 1;
  } else {
    final distance = hours < low ? low - hours : hours - high;
    score = (1 - distance / falloff).clamp(0.0, 1.0).toDouble();
  }
  return AxisScore(
    axis: ScoreAxis.sleep,
    ratio: score,
    display: '${hours.toStringAsFixed(1)}h',
  );
}

/// The familiar 10,000-step goal. Linear, capped — walking 20,000 is good but
/// it doesn't make the rest of the radar better.
AxisScore _stepsAxis(int? steps) {
  if (steps == null || steps <= 0) {
    return const AxisScore(axis: ScoreAxis.steps, ratio: null, display: '--');
  }
  return AxisScore(
    axis: ScoreAxis.steps,
    ratio: (steps / 10000).clamp(0.0, 1.0).toDouble(),
    display: '$steps',
  );
}
