part of '../workout_plan_engine.dart';

/// Max exercises on a SINGLE-muscle day (bro split). 4-8 hard sets per
/// muscle per session is where per-session gains plateau — 4-5 exercises
/// × 3-4 sets already covers it; 6+ is junk volume.
int _singleMuscleCap(String level) =>
    WorkoutPlanEngine.normalizeLevel(level) == 'beginner' ? 4 : 5;

int _perMuscleCap(String level) {
  switch (WorkoutPlanEngine.normalizeLevel(level)) {
    case 'advanced':
      return 4;
    default:
      return 3;
  }
}

/// Small assistance muscles never need a big slice of the day — cap them so
/// the leftover volume flows to the big movers instead.
const Set<String> _accessoryMuscles = {'Traps', 'Forearms', 'Abs'};

/// The big movers. On a day that mixes muscles, each of these gets two
/// exercises before any smaller muscle gets its first.
const List<String> _bigMuscles = ['Chest', 'Back', 'Legs'];

/// Trained ONCE a week, as the last exercise of one day. Rows, pulldowns,
/// presses and curls already work them hard, so a slot for them in every
/// session is volume taken from the muscles that need it.
const List<String> _weeklyOnceMuscles = ['Traps', 'Forearms'];

/// Where a weekly-once muscle goes when no day of the split names it
/// (e.g. Forearms in a 4-day bro split): next to a muscle it works with.
const Map<String, List<String>> _relatedMuscles = {
  'Traps': ['Back', 'Shoulders'],
  'Forearms': ['Biceps', 'Back'],
};

/// The ordered, de-duplicated muscle list of a day made of [cats].
List<String> _musclesForCategories(List<String> cats) {
  final muscles = <String>[];
  for (final c in cats) {
    for (final mg in (_categoryMuscles[c] ?? const <String>[])) {
      if (!muscles.contains(mg)) muscles.add(mg);
    }
  }
  return muscles;
}

/// Exercises per muscle for one day of a PRESET split, by priority:
///  1. the big movers (Chest, Back, Legs) get up to two each;
///  2. every other muscle gets one — the ones trained least so far this
///     week first ([weekCounts]), so on a Full Body week the smaller
///     muscles take turns instead of the same one winning every day;
///  3. a weekly-once muscle hosted today gets its single exercise;
///  4. what is left of [target] goes round by round, big movers first.
/// The day never passes [target]. A muscle may end at 0 when the target
/// runs out before it; the week's gap-fill may then place it elsewhere.
List<int> _allocateDay(
  List<String> muscles, {
  required int target,
  required int effCap,
  required Set<String> weeklyToday,
  required bool beginner,
  Map<String, int> weekCounts = const {},
  List<String> focus = const [],
}) {
  final counts = List<int>.filled(muscles.length, 0);
  var total = 0;
  // A beginner's arm work stays at two exercises on a day that also has a
  // big mover or shoulders (rows and presses already hit the arms); on an
  // arms-only day it may take three.
  final hasAnchor = muscles.any(
      (mg) => _bigMuscles.contains(mg) || mg == 'Shoulders');
  int limit(int m) {
    final mg = muscles[m];
    if (_weeklyOnceMuscles.contains(mg)) {
      return weeklyToday.contains(mg) ? 1 : 0;
    }
    if (_accessoryMuscles.contains(mg)) return min(2, effCap);
    if (beginner && (mg == 'Biceps' || mg == 'Triceps')) {
      return min(hasAnchor ? 2 : 3, effCap);
    }
    return effCap;
  }

  bool grow(int m) {
    if (counts[m] >= limit(m)) return false;
    counts[m]++;
    total++;
    return true;
  }

  final big = <int>[];
  final weekly = <int>[];
  final shoulders = <int>[];
  final rest = <int>[];
  for (int m = 0; m < muscles.length; m++) {
    final mg = muscles[m];
    if (_bigMuscles.contains(mg)) {
      big.add(m);
    } else if (_weeklyOnceMuscles.contains(mg)) {
      weekly.add(m);
    } else if (mg == 'Shoulders') {
      shoulders.add(m);
    } else {
      rest.add(m);
    }
  }
  final smaller = [...shoulders, ...rest];

  // Two each for the big movers — unless the day is so short (a 30-minute
  // session) that two each would leave nothing else: then one each first.
  final bigFirst = target >= 2 * big.length + 1 ? 2 : 1;
  for (final m in big) {
    while (counts[m] < bigFirst && total < target) {
      if (!grow(m)) break;
    }
  }
  // Focus muscles (the player's pick): one exercise more, ahead of the
  // other smaller muscles.
  for (int m = 0; m < muscles.length; m++) {
    if (focus.contains(muscles[m]) && total < target) grow(m);
  }
  // Least-trained-this-week first; ties keep the priority order.
  final firstPass = [...smaller]..sort((a, b) {
      final byWeek = (weekCounts[muscles[a]] ?? 0)
          .compareTo(weekCounts[muscles[b]] ?? 0);
      return byWeek != 0
          ? byWeek
          : smaller.indexOf(a).compareTo(smaller.indexOf(b));
    });
  for (final m in firstPass) {
    if (total < target) grow(m);
  }
  for (final m in weekly) {
    if (total < target) grow(m);
  }
  final order = [...big, ...smaller];
  var placed = true;
  while (placed && total < target) {
    placed = false;
    for (final m in order) {
      if (total < target && grow(m)) placed = true;
    }
  }
  return counts;
}

List<RoutineExercise> _orderDay(
  List<RoutineExercise> list,
  Map<String, bool> compound,
) {
  int group(RoutineExercise e) {
    final mg = e.muscleGroup ?? '';
    if (_weeklyOnceMuscles.contains(mg)) return 3;
    if (mg == 'Abs') return 2;
    return (compound[e.name] ?? false) ? 0 : 1;
  }

  int tier(RoutineExercise e) {
    final mg = e.muscleGroup ?? '';
    if (_bigMuscles.contains(mg)) return 0;
    if (mg == 'Shoulders') return 1;
    return 2;
  }

  final idx = [for (int i = 0; i < list.length; i++) i];
  idx.sort((a, b) {
    final g = group(list[a]).compareTo(group(list[b]));
    if (g != 0) return g;
    final t = tier(list[a]).compareTo(tier(list[b]));
    if (t != 0) return t;
    return a.compareTo(b);
  });
  return [for (final i in idx) list[i]];
}

/// Exercises per muscle for one CUSTOM day (Build My Own) — the even
/// split it has always used, so every muscle the player picked gets at
/// least one exercise.
List<int> _allocateCustomDay(
  List<String> muscles, {
  required int target,
  required int effCap,
}) {
  final nMuscles = muscles.isEmpty ? 1 : muscles.length;
  final base = (target ~/ nMuscles).clamp(1, effCap);
  final remainder = (target - base * nMuscles).clamp(0, nMuscles);

  // Accessory muscles (Traps/Forearms/Abs) stay small, and any leftover
  // volume flows to the big movers.
  final counts = List<int>.filled(muscles.length, 0);
  for (int m = 0; m < muscles.length; m++) {
    final want = base + (m < remainder ? 1 : 0);
    counts[m] = _accessoryMuscles.contains(muscles[m])
        ? min(want, 2)
        : min(want, effCap);
  }
  int leftover = target - counts.fold(0, (a, b) => a + b);
  int guard = 0;
  while (leftover > 0 && guard < 12) {
    bool placed = false;
    for (int m = 0; m < muscles.length && leftover > 0; m++) {
      if (_accessoryMuscles.contains(muscles[m])) continue;
      if (counts[m] < effCap) {
        counts[m]++;
        leftover--;
        placed = true;
      }
    }
    if (!placed) break;
    guard++;
  }
  return [for (final c in counts) c.clamp(1, effCap)];
}

int _focalSets(String level) {
  switch (WorkoutPlanEngine.normalizeLevel(level)) {
    case 'advanced':
      return 5;
    case 'intermediate':
      return 4;
    default:
      return 3;
  }
}

int _normalSets(String level) {
  switch (WorkoutPlanEngine.normalizeLevel(level)) {
    case 'advanced':
      return 4;
    default:
      return 3;
  }
}

// Reps/rest combine the experience level with the player's GOAL:
//  * fat_loss     -> higher reps, shorter rest (more density / conditioning)
//  * muscle_gain  -> moderate/heavier reps, longer rest
//  * recomp/maintain -> level default
// Isolation moves get a higher rep band than compounds at the same slot so
// the session isn't one flat rep-range from start to finish.
String _reps(String level, String goal, bool focal,
    {bool isolation = false}) {
  switch (goal) {
    // Strength: the main lift heavy and low-rep, the rest in the middle
    // range that builds the muscle behind it.
    case 'strength':
      switch (WorkoutPlanEngine.normalizeLevel(level)) {
        case 'advanced':
          return focal ? '3-5' : (isolation ? '8-12' : '6-8');
        case 'intermediate':
          return focal ? '4-6' : (isolation ? '8-12' : '6-8');
        default:
          // A beginner learns the lift before going heavy on it.
          return focal ? '5-8' : (isolation ? '10-12' : '8-10');
      }
    // Power: few reps, each one as fast as possible with clean form —
    // the set ends long before the speed drops.
    case 'power':
      switch (WorkoutPlanEngine.normalizeLevel(level)) {
        case 'beginner':
          return focal ? '5-6' : (isolation ? '10-12' : '8-10');
        default:
          return focal ? '3-5' : (isolation ? '10-12' : '6-8');
      }
    case 'fat_loss':
      return focal ? '12-15' : '15-20';
    case 'muscle_gain':
      switch (WorkoutPlanEngine.normalizeLevel(level)) {
        case 'advanced':
          return focal ? '6-8' : (isolation ? '10-15' : '8-12');
        case 'intermediate':
          return focal ? '8-10' : (isolation ? '12-15' : '10-12');
        default:
          return focal ? '8-12' : (isolation ? '12-15' : '10-12');
      }
    default: // recomp / maintain
      switch (WorkoutPlanEngine.normalizeLevel(level)) {
        case 'advanced':
          return focal ? '6-10' : (isolation ? '10-12' : '8-12');
        case 'intermediate':
          return focal ? '8-12' : (isolation ? '12-15' : '10-12');
        default:
          return focal ? '10-12' : (isolation ? '12-15' : '10-12');
      }
  }
}

/// Rest between sets (seconds). Multi-joint lifts get more than isolation
/// work: a squat or a row tires the whole body, and a short rest there costs
/// reps on the next sets (the volume that builds the muscle), while a curl
/// recovers quickly. Evidence: rests over ~60 s help hypertrophy a little,
/// with no clear gain past ~90 s on average (Singer et al. 2024), but heavy
/// compound work keeps its reps better with 2-3 min (Schoenfeld et al.
/// 2016); heavy strength work 3-5 min (NSCA). Starting points — the player
/// changes any exercise's rest in the session, and the session times the
/// real rest.
///   strength   main lift 2.5-3 min, other compound 2 min, isolation 1.5;
///   power      main lift 2.5 min, other compound 2 min, isolation 1.5;
///   muscle     compound 2 min, isolation 75 s;
///   fat loss   compound 75-90 s, isolation 45 s (density, without
///              gutting the big lifts);
///   recomp / maintain  compound 90 s, isolation 60 s.
int _rest(String level, String goal, bool focal, {bool isolation = false}) {
  switch (goal) {
    // Heavy and fast sets need the full recovery between them.
    case 'strength':
      if (isolation) return 90;
      return focal
          ? (WorkoutPlanEngine.normalizeLevel(level) == 'beginner' ? 150 : 180)
          : 120;
    case 'power':
      if (isolation) return 90;
      return focal ? 150 : 120;
    case 'fat_loss':
      if (isolation) return 45;
      return focal ? 90 : 75;
    case 'muscle_gain':
      return isolation ? 75 : 120;
    default:
      return isolation ? 60 : 90;
  }
}
