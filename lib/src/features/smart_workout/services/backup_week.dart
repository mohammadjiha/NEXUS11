import 'dart:math';

import '../models/routine_model.dart';
import 'plan_explainer.dart' show routineMinutes;

/// «الجدول الاحتياطي» — a busy week, fewer days than workouts left.
///
/// The workouts still to do are folded into the days the player has: the
/// first [days] of them stay (the plan's own order), and the KEY exercises of
/// the others — each muscle's first exercise in its workout, the main lift —
/// move into them. Then, if there is room, each muscle's second one.
///
/// What it never does:
///   • two sessions on one day — one merged session per day;
///   • a session longer than the player's time (+[kBackupOverMinutes]) — to
///     make room a moved main lift may push out an accessory of the day it
///     joins, never the other way round;
///   • more than [kBackupSetsPerMuscle] sets of a muscle in one session — and
///     across the week a muscle only ever gets fewer sets than planned, since
///     nothing is added that wasn't already in the week;
///   • a muscle moved into a session the day before or after another one
///     that trains it.
/// What doesn't fit is listed ([BackupWeek.left]) — the player sees it.
///
/// Pure Dart; see test/unit/utils/plan_building_test.dart.

/// How far over the player's session time a merged day may run.
const kBackupOverMinutes = 10;

/// Most working sets of one muscle in one session.
const kBackupSetsPerMuscle = 10;

class BackupWeek {
  const BackupWeek({
    required this.sessions,
    required this.days,
    required this.left,
    required this.moved,
  });

  /// The merged sessions, in order; [days] — the suggested day of each.
  final List<RoutineModel> sessions;
  final List<DateTime> days;

  /// Exercises that found no room (names).
  final List<String> left;

  /// Per session id, the exercises moved into it (names).
  final Map<String, List<String>> moved;
}

/// [n] of [open] (sorted dates), as far apart as they go.
List<DateTime> spreadDays(List<DateTime> open, int n) {
  final days = [...open]..sort();
  if (n <= 0 || days.isEmpty) return const [];
  if (n >= days.length) return days;
  if (n == 1) return [days.first];
  return [
    for (var i = 0; i < n; i++)
      days[(i * (days.length - 1) / (n - 1)).round()],
  ];
}

String _muscle(RoutineExercise e) => (e.muscleGroup ?? '').trim().toLowerCase();

/// Each exercise's rank within its workout: 0 for a muscle's first
/// exercise (its main lift), 1 for the second, …
List<int> _ranks(RoutineModel r) {
  final seen = <String, int>{};
  return [
    for (final e in r.exercises)
      seen.update(_muscle(e), (n) => n + 1, ifAbsent: () => 0),
  ];
}

bool _nextTo(DateTime a, DateTime b) =>
    DateTime(a.year, a.month, a.day)
        .difference(DateTime(b.year, b.month, b.day))
        .inDays
        .abs() ==
    1;

/// The backup week for [remaining] in [days] sessions over [openDays], or
/// null when there is nothing to fold ([days] covers them all, or none).
/// [sessionMinutes] 0 = not set (60). [idSuffix] keeps the ids of one week
/// apart from another's (the week's start, say).
BackupWeek? backupWeekOf({
  required List<RoutineModel> remaining,
  required List<DateTime> openDays,
  required int days,
  required int sessionMinutes,
  String idSuffix = '',
}) {
  final n = min(days, min(openDays.length, remaining.length));
  if (n < 1 || n >= remaining.length) return null;
  final limit = (sessionMinutes <= 0 ? 60 : sessionMinutes) + kBackupOverMinutes;
  final dates = spreadDays(openDays, n);

  final kept = remaining.take(n).toList();
  final dropped = remaining.skip(n).toList();

  // Each session: its exercises with their rank (moved ones keep theirs).
  final sessions = [
    for (final r in kept)
      [
        for (final (i, e) in r.exercises.indexed) (e, _ranks(r)[i], false),
      ],
  ];
  final moved = List.generate(n, (_) => <String>[]);
  final left = <String>[];

  int minutesOf(List<(RoutineExercise, int, bool)> s) => routineMinutes(
        RoutineModel(
          id: '',
          category: '',
          routineName: '',
          description: '',
          exercises: [for (final x in s) x.$1],
        ),
      );
  int setsOf(List<(RoutineExercise, int, bool)> s, String m) => s
      .where((x) => _muscle(x.$1) == m)
      .fold(0, (a, x) => a + x.$1.sets);
  bool trains(int k, String m) => sessions[k].any((x) => _muscle(x.$1) == m);

  // The candidates: main lifts first, then second exercises, in plan order.
  final candidates = <(RoutineExercise, int)>[
    for (final r in dropped)
      for (final (i, e) in r.exercises.indexed) (e, _ranks(r)[i]),
  ]..sort((a, b) => a.$2.compareTo(b.$2));

  for (final (c, rank) in candidates) {
    if (rank > 1) {
      left.add(c.name);
      continue;
    }
    final m = _muscle(c);
    // The emptiest session first.
    final order = [for (var k = 0; k < n; k++) k]
      ..sort((a, b) => minutesOf(sessions[a]).compareTo(minutesOf(sessions[b])));
    var placed = false;
    for (final k in order) {
      final s = sessions[k];
      if (s.any((x) => x.$1.name == c.name)) continue;
      if (setsOf(s, m) + c.sets > kBackupSetsPerMuscle) continue;
      // Not the day after or before another session for this muscle.
      if (m.isNotEmpty &&
          [
            for (var j = 0; j < n; j++)
              if (j != k && _nextTo(dates[j], dates[k])) j,
          ].any((j) => trains(j, m))) {
        continue;
      }
      final trial = [...s, (c, rank, true)];
      // Too long: a moved main lift may push out the day's last accessory.
      final pushedOut = <RoutineExercise>[];
      while (minutesOf(trial) > limit) {
        final i = trial.lastIndexWhere((x) => !x.$3 && x.$2 > rank);
        if (i < 0) break;
        pushedOut.add(trial.removeAt(i).$1);
      }
      if (minutesOf(trial) > limit) continue;
      // A main lift goes in with the day's main lifts, not at the end.
      trial.removeLast();
      final at = rank == 0
          ? trial.lastIndexWhere((x) => x.$2 == 0) + 1
          : trial.length;
      trial.insert(at, (c, rank, true));
      sessions[k]
        ..clear()
        ..addAll(trial);
      moved[k].add(c.name);
      left.addAll(pushedOut.map((e) => e.name));
      placed = true;
      break;
    }
    if (!placed) left.add(c.name);
  }

  final routines = [
    for (var k = 0; k < n; k++)
      kept[k].copyWith(
        id: 'gen_bk${k}_$idSuffix',
        exercises: [for (final x in sessions[k]) x.$1],
      ),
  ];
  return BackupWeek(
    sessions: routines,
    days: dates,
    left: left,
    moved: {
      for (var k = 0; k < n; k++) routines[k].id: moved[k],
    },
  );
}
