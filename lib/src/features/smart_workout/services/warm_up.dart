import 'dart:math';

/// «إحماء» — the ramp-up sets before an exercise's working weight.
///
/// The coach guide's example: an 80 kg squat is warmed up 40 → 60 → 70,
/// then the work sets at 80. Warm-up sets are not work sets: they are not
/// logged as sets, so they never count in the weekly volume or in the
/// progression decision (progression_engine.dart). A practical ramp, not a
/// rule — the player can skip or change it.
///
/// Pure Dart; see test/unit/utils/warm_up_test.dart.

/// One warm-up set.
class WarmUpSet {
  const WarmUpSet(this.kg, this.reps);
  final double kg;
  final int reps;
}

/// The ramp for a multi-joint lift worked at [workKg] on [equipment], on
/// [step] increments; empty when the work weight is too light to need one
/// (the general warm-up covers it) or for bodyweight.
///
///   barbell-type   ~50 % × 5, ~75 % × 3, ~87.5 % × 1–2 (from 60 kg up),
///                  never under the empty bar;
///   other loads    one set at ~50 % × 8.
List<WarmUpSet> warmUpRamp({
  required double workKg,
  required String equipment,
  required double step,
}) {
  if (workKg <= 0 || step <= 0) return const [];
  final eq = equipment.trim().toLowerCase();
  final barbell = eq == 'barbell' || eq == 'trap bar' || eq == 'smith machine';
  double at(double share, double floor) =>
      max(floor, (workKg * share / step).round() * step);
  if (barbell) {
    const bar = 20.0;
    if (workKg < bar + 2 * step) return const [];
    final out = <WarmUpSet>[
      WarmUpSet(at(0.5, bar), 5),
      WarmUpSet(at(0.75, bar), 3),
      if (workKg >= 60) WarmUpSet(at(0.875, bar), 2),
    ];
    // Drop repeats and anything at or above the work weight.
    final seen = <double>{};
    return [
      for (final w in out)
        if (w.kg < workKg - 1e-9 && seen.add(w.kg)) w,
    ];
  }
  if (workKg < 4 * step) return const [];
  return [WarmUpSet(at(0.5, step), 8)];
}
