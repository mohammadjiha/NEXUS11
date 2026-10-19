import 'dart:math';

/// «أسبوع التعرّف» — a brand-new player's first week on the app's own plan.
///
/// The plan's first weights are a cautious guess from body weight, sex and
/// level (WorkoutPlanEngine.suggestedWeight). Nobody is asked to test a max.
/// Instead the first week runs a little lighter still, the player logs reps
/// and how many were left in the tank (RIR), and from then on each exercise's
/// weight comes from what they actually did — not from the guess.
///
/// Pure Dart; see test/unit/utils/intro_week_test.dart.

/// How far below the cautious estimate the first week starts.
const kIntroStartFactor = 0.8;

/// An intro that never finishes (they trained once and stopped) is over
/// after this long — they are not new any more.
const kIntroMaxDays = 10;

/// Where a player stands in their intro week.
class IntroWeek {
  const IntroWeek({required this.active, this.done = 0, this.total = 0});
  final bool active;

  /// Workouts done / the week's count (days a week).
  final int done;
  final int total;

  static const off = IntroWeek(active: false);
}

/// [ownSessions] — the times of the player's sessions on their own plan,
/// any order. [daysPerWeek] — how many make the week. [coachPlan] — on a
/// coach's plan the coach sets the weights; no intro.
IntroWeek introWeekOf({
  required List<DateTime> ownSessions,
  required int daysPerWeek,
  required DateTime now,
  bool coachPlan = false,
}) {
  if (coachPlan) return IntroWeek.off;
  final total = daysPerWeek.clamp(2, 6);
  if (ownSessions.isEmpty) return IntroWeek(active: true, total: total);
  final first = ownSessions.reduce((a, b) => a.isBefore(b) ? a : b);
  if (ownSessions.length >= total ||
      now.difference(first).inDays >= kIntroMaxDays) {
    return IntroWeek.off;
  }
  return IntroWeek(active: true, done: ownSessions.length, total: total);
}

double _floorTo(double kg, double step) =>
    step <= 0 ? kg : (kg / step).floor() * step;

/// The intro's first weight for an exercise the plan estimated at
/// [planned] kg: [kIntroStartFactor] of it, down to the equipment's step —
/// never under an empty bar for a barbell, nor under one step.
double introStartWeight(double planned, String equipment, double step) {
  if (planned <= 0) return planned;
  final eq = equipment.toLowerCase().trim();
  final floor = eq == 'barbell' ? 20.0 : (eq == 'ez bar' ? 10.0 : step);
  return max(floor, _floorTo(planned * kIntroStartFactor, step));
}

/// The working weight for the next session, from an intro session's best
/// set: [weight] × [reps] with [rir] left (null = not answered, -1 = unsure).
///
/// Estimated one-rep max with the reps that were left counted in (Epley:
/// w × (1 + (reps + rir) / 30)), then back down to [targetReps] with
/// [targetRir] in reserve. Conservative on purpose, because early RIR answers
/// are mostly guesses (the server's suggestions ignore them for the first
/// weeks for the same reason): an unknown RIR counts as 2, it never moves
/// more than −20 % / +30 % from what was actually lifted, and it is rounded
/// DOWN to the equipment's [step]. (A 95 % margin on top of the rounding was
/// tried and was conservative twice: 40 kg × 10 with 4 left came back as
/// 40 kg for 8 reps with 2 left — no step up for a set that plainly had one.)
double calibratedWeight({
  required double weight,
  required int reps,
  required int? rir,
  required int targetReps,
  required int targetRir,
  required double step,
}) {
  if (weight <= 0 || reps <= 0 || targetReps <= 0) return weight;
  final left = (rir == null || rir < 0) ? 2 : min(rir, 5);
  final e1rm = weight * (1 + (reps + left) / 30);
  final target = e1rm / (1 + (targetReps + targetRir) / 30);
  final bounded = target.clamp(weight * 0.8, weight * 1.3);
  return max(step, _floorTo(bounded, step));
}
