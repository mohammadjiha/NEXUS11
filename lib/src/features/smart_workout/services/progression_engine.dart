import 'dart:math';

import 'intro_week.dart' show calibratedWeight;

/// «قرار الكوتش» — the one place that decides what an exercise's load does
/// next, from what the player actually did, the way a coach following them
/// session after session would.
///
/// Before this, three places decided it with three different rules:
///   * the session screen put one step up on the bar after ONE session with
///     every set at the top of the range — whatever the effort, pain or form;
///   * the plan engine did the same for the weight it shows;
///   * the server suggestions (functions/adaptive_coaching.js) waited for
///     TWO such sessions and read the effort.
/// So a 12/12/12 ground out at 0 reps in reserve, or one done with pain, came
/// back heavier the next time. Now the session and the plan both ask here.
///
/// What it reads per exercise (newest first): weight × reps of every set,
/// the reps left in the tank when the player said (RIR, optional), the
/// "form slipped" and "pain" flags of the set check, how long the rest
/// between sets really was, and the machine it was done on.
///
/// What it is NOT:
///   * a diagnosis. Pain never becomes a weight change by itself — it stops
///     the progression and asks for a look (the coach / a professional);
///   * a % table. The steps are the smallest practical ones for the
///     equipment, and a step too big for a light isolation lift becomes more
///     reps first, not a 40 % jump;
///   * certain. Every decision carries a confidence and the reason in plain
///     words, and RIR answers are treated as the estimates they are.
///
/// Evidence behind the rules (see docs/training/TRAINING_SYSTEM_REVIEW.md):
/// progression on performance, not on the calendar (ACSM 2009 position
/// stand; ACSM 2026 update); double progression as a practical method, not
/// a proven-best one; RIR-based autoregulation (Helms et al. 2016; Zourdos
/// et al. 2016) with the caveat that novices misjudge RIR (Halperin et al.
/// 2022); failure is not required for growth (Refalo et al. 2023, 2024).
///
/// Pure Dart; see test/unit/utils/progression_engine_test.dart.

// ── What was logged ─────────────────────────────────────────────────────────

/// One set as it was logged.
class LoggedSet {
  const LoggedSet({
    required this.kg,
    required this.reps,
    this.rir,
    this.done = true,
    this.pain = false,
    this.formBreak = false,
    this.restSec,
  });

  /// Working weight in kg (0 for bodyweight).
  final double kg;
  final int reps;

  /// Reps left in the tank (0–4, 4 = "4 or more"); null when not answered
  /// or "not sure".
  final int? rir;

  /// Performed (not skipped).
  final bool done;

  /// The set check: the player felt pain / the form slipped on this set.
  final bool pain;
  final bool formBreak;

  /// Seconds since the previous set ended (the real rest, roughly); null on
  /// the first set or when it wasn't measured.
  final int? restSec;
}

/// One appearance of an exercise in a logged session.
class ExerciseAppearance {
  const ExerciseAppearance({
    required this.at,
    required this.sets,
    this.repsTarget = '',
    this.targetSets = 0,
    this.targetRir,
    this.targetWeight = 0,
    this.machineId,
    this.plannedRestSec,
    this.painCheck,
  });

  final DateTime at;
  final List<LoggedSet> sets;

  /// What the plan asked for that day ("8-12").
  final String repsTarget;
  final int targetSets;
  final int? targetRir;
  final double targetWeight;

  /// NEXUS Scan: the machine it was done on. Different machines are
  /// different records — a stack's 50 kg is not another stack's 50 kg.
  final String? machineId;
  final int? plannedRestSec;

  /// The answer to «المرة الماضية حسّيت بألم هون — كيف هلق؟» at the start of
  /// this exercise, after a session with pain on it: 'none' | 'mild' |
  /// 'worse'; null when it wasn't asked.
  final String? painCheck;

  /// The working sets: performed, with reps. Sets with impossible numbers
  /// (negative, > 500 kg, > 100 reps) were dropped when parsing.
  List<LoggedSet> get working => [
    for (final s in sets)
      if (s.done && s.reps > 0) s,
  ];

  /// The heaviest working weight.
  double get workWeight => working.fold(0.0, (m, s) => s.kg > m ? s.kg : m);

  /// Every planned set performed.
  bool get allDone =>
      sets.isNotEmpty &&
      working.length == sets.length &&
      (targetSets <= 0 || working.length >= targetSets);

  int? get bottom => repsBottom(repsTarget);
  int? get top => repsTop(repsTarget);

  /// The fewest reps of a working set at the working weight.
  int get minReps {
    final w = working.where((s) => s.kg >= workWeight - 0.01);
    return w.isEmpty ? 0 : w.map((s) => s.reps).reduce(min);
  }

  bool get allAtTop {
    final t = top;
    if (t == null || !allDone) return false;
    return working.every((s) => s.reps >= t);
  }

  bool get anyUnderBottom {
    final b = bottom;
    if (b == null) return false;
    return working.any((s) => s.reps < b);
  }

  /// Pain on a set, or pain still there when asked before the first set.
  bool get anyPain =>
      sets.any((s) => s.pain) || painCheck == 'mild' || painCheck == 'worse';

  /// The hardest set by reps left (the lowest answered RIR); null when none
  /// was answered. An average can hide a last set ground out to failure.
  int? get minRir {
    int? m;
    for (final s in working) {
      final r = s.rir;
      if (r != null && r >= 0 && (m == null || r < m)) m = r;
    }
    return m;
  }

  /// The rests were much shorter than planned: reps lost that way don't
  /// say the weight is too heavy.
  bool get shortRests {
    final planned = plannedRestSec;
    if (planned == null || planned < 60) return false;
    final rests = [
      for (final s in working)
        if (s.restSec != null && s.restSec! > 0) s.restSec!,
    ]..sort();
    if (rests.length < 2) return false;
    return rests[rests.length ~/ 2] < planned * 0.6;
  }
  bool get anyFormBreak => sets.any((s) => s.formBreak);

  /// Mean of the answered reps-in-reserve; null when none was answered.
  double? get avgRir {
    final r = [
      for (final s in working)
        if (s.rir != null && s.rir! >= 0) s.rir!,
    ];
    if (r.isEmpty) return null;
    return r.reduce((a, b) => a + b) / r.length;
  }

  /// Best estimated one-rep max of the session (Epley, reps capped at 15
  /// where the formula still means something). 0 for bodyweight.
  double get bestE1rm {
    var best = 0.0;
    for (final s in working) {
      if (s.kg <= 0) continue;
      final e = s.kg * (1 + min(s.reps, 15) / 30);
      if (e > best) best = e;
    }
    return best;
  }

  /// The rests were much longer than planned: reps gained that way are not
  /// yet a sign the load got easier.
  bool get longRests {
    final planned = plannedRestSec;
    if (planned == null || planned <= 0) return false;
    final rests = [
      for (final s in working)
        if (s.restSec != null && s.restSec! > 0) s.restSec!,
    ]..sort();
    if (rests.length < 2) return false;
    final median = rests[rests.length ~/ 2];
    return median > max(planned * 2, planned + 120);
  }

  /// Parses one entry of a session's `exercisesLog` (as saved by the
  /// session screen). Tolerant of old docs: numbers as strings, missing
  /// fields, nonsense values. Returns null when nothing usable is there.
  static ExerciseAppearance? fromLog(Object? raw, DateTime at) {
    if (raw is! Map) return null;
    final rawSets = raw['sets'];
    if (rawSets is! List) return null;
    final sets = <LoggedSet>[];
    for (final s in rawSets) {
      if (s is! Map) continue;
      final kg = _num(s['kg']) ?? 0;
      final reps = _num(s['reps'])?.round() ?? 0;
      // Impossible numbers are typos, not data.
      if (kg < 0 || kg > 500 || reps < 0 || reps > 100) continue;
      final rir = _num(s['rir'])?.round();
      sets.add(
        LoggedSet(
          kg: kg,
          reps: reps,
          rir: (rir == null || rir < 0 || s['rirUnsure'] == true)
              ? null
              : min(rir, 5),
          done: s['skipped'] != true,
          pain: s['pain'] == true,
          formBreak: s['formBreak'] == true,
          restSec: _num(s['restSec'])?.round(),
        ),
      );
    }
    if (sets.isEmpty) return null;
    return ExerciseAppearance(
      at: at,
      sets: sets,
      repsTarget: '${raw['targetReps'] ?? ''}',
      targetSets: _num(raw['targetSets'])?.round() ?? 0,
      targetRir: _num(raw['targetRir'])?.round(),
      targetWeight: _num(raw['targetWeight']) ?? 0,
      machineId: raw['machineId'] is String ? raw['machineId'] as String : null,
      plannedRestSec: _num(raw['plannedRestSec'])?.round(),
      painCheck: switch (raw['painCheck']) {
        'none' || 'mild' || 'worse' => raw['painCheck'] as String,
        _ => null,
      },
    );
  }

  static double? _num(Object? v) {
    if (v is num) return v.isFinite ? v.toDouble() : null;
    if (v is String) return double.tryParse(v.trim());
    return null;
  }
}

/// Every appearance of [name] in [sessions] (each a session time and its
/// `exercisesLog`), newest first. Sessions without a time are left out —
/// nothing can be said about when they happened.
List<ExerciseAppearance> appearancesOf(
  String name,
  Iterable<({DateTime? at, List<dynamic>? log})> sessions,
) {
  final out = <ExerciseAppearance>[];
  for (final s in sessions) {
    final at = s.at;
    if (at == null) continue;
    for (final e in s.log ?? const []) {
      if (e is! Map || e['name'] != name) continue;
      final a = ExerciseAppearance.fromLog(e, at);
      // An exercise stopped for pain before any set counts too: the pain
      // must not vanish from the record because nothing was lifted.
      if (a != null && (a.working.isNotEmpty || a.anyPain)) out.add(a);
    }
  }
  out.sort((a, b) => b.at.compareTo(a.at));
  return out;
}

int? repsTop(String reps) {
  final m = RegExp(r'^\s*(\d+)\s*(?:[-–]\s*(\d+))?\s*$').firstMatch(reps);
  if (m == null) return null;
  return int.tryParse(m.group(2) ?? m.group(1)!);
}

int? repsBottom(String reps) {
  final m = RegExp(r'^\s*(\d+)\s*(?:[-–]\s*(\d+))?\s*$').firstMatch(reps);
  if (m == null) return null;
  return int.tryParse(m.group(1)!);
}

// ── The decision ────────────────────────────────────────────────────────────

/// What happens next to an exercise.
enum ProgressionAction {
  increaseWeight,
  maintainWeight,
  decreaseWeight,
  increaseReps,
  decreaseReps,
  adjustSets,
  reduceLoad,
  requestAssessment,
  keepPlan,
}

enum DecisionConfidence { low, medium, high }

/// Why — the facts a decision stood on, as codes the screens and the tests
/// read.
abstract final class Why {
  static const noHistory = 'no_history';
  static const pain = 'pain';
  static const formBreak = 'form_break';
  static const conflicting = 'conflicting';
  static const missedTwice = 'missed_twice';
  static const missedBadly = 'missed_badly';
  static const missedOnce = 'missed_once';
  static const longRests = 'long_rests';
  static const effortTooHigh = 'effort_too_high';
  static const topWithEffort = 'top_with_effort';
  static const topTwice = 'top_twice';
  static const topOnceNoRir = 'top_once_no_rir';
  static const jumpTooBig = 'jump_too_big';
  static const repsFirst = 'reps_first';
  static const bodyweight = 'bodyweight';
  static const plateau = 'plateau';
  static const longGap = 'long_gap';
  static const machineChanged = 'machine_changed';
  static const hardestSet = 'hardest_set';
  static const noSmallStep = 'no_small_step';
  static const shortRests = 'short_rests';
}

class ProgressionDecision {
  const ProgressionDecision({
    required this.action,
    required this.weightKg,
    required this.reasons,
    required this.confidence,
    required this.reasonAr,
    required this.reasonEn,
    this.targetReps,
    this.setsDelta = 0,
    this.recheckAr = '',
    this.recheckEn = '',
    this.countsAsProgress = false,
    this.basis = const {},
  });

  final ProgressionAction action;

  /// The working weight to start the next session with (kg; 0 = unknown or
  /// bodyweight — the caller keeps its own estimate).
  final double weightKg;

  /// Reps to aim for on each set next time (null = the plan's range).
  final int? targetReps;
  final int setsDelta;

  /// [Why] codes.
  final List<String> reasons;
  final DecisionConfidence confidence;

  /// The reason, in words a player reads.
  final String reasonAr;
  final String reasonEn;

  /// What makes this decision be looked at again.
  final String recheckAr;
  final String recheckEn;

  /// The last session counts as real progress (no pain, no form loss, not
  /// carried by much longer rests).
  final bool countsAsProgress;

  /// The data it used — for the "why" sheet and the coach.
  final Map<String, Object> basis;

  bool get increases => action == ProgressionAction.increaseWeight;

  Map<String, dynamic> toJson() => {
    'action': action.name,
    'weightKg': weightKg,
    if (targetReps != null) 'targetReps': targetReps,
    if (setsDelta != 0) 'setsDelta': setsDelta,
    'reasons': reasons,
    'confidence': confidence.name,
  };
}

/// The smallest practical load step for [equipment] at [weightKg] (kg).
///
///   barbell / EZ / Smith / trap bar  2.5 (the smallest common plates);
///                                    5 for a beginner/intermediate
///                                    compound already at 100 kg+;
///   dumbbells / kettlebells          2 (the usual rack spacing);
///   machine / cable stack            5 (a stack plate) — 2.5 under 20 kg,
///                                    where many stacks have a half plate.
/// A gym's real increments may differ; [override] wins when it is known.
double smallestStep(
  String equipment,
  double weightKg, {
  String level = 'beginner',
  bool isolation = false,
  double? override,
}) {
  if (override != null && override > 0) return override;
  final eq = equipment.trim().toLowerCase();
  switch (eq) {
    case 'dumbbell':
    case 'kettle bells':
    case 'kettlebell':
      return 2;
    case 'machine':
    case 'cable':
      return weightKg > 0 && weightKg < 20 ? 2.5 : 5;
    case 'barbell':
    case 'ez bar':
    case 'smith machine':
    case 'trap bar':
      final l = level.trim().toLowerCase();
      if (!isolation && weightKg >= 100 && !l.startsWith('adv')) return 5;
      return 2.5;
    default:
      return 2.5;
  }
}

double _ceilTo(double kg, double step) =>
    step <= 0 ? kg : (kg / step - 1e-9).ceil() * step;

/// The largest jump (share of the current weight) one step may be before
/// the progression goes through more reps first. A light isolation lift
/// (5 → 7 kg lateral raise = +40 %) is the case this exists for.
const double kMaxJumpIsolation = 0.10;
const double kMaxJumpCompound = 0.125;

/// Plateau: at least this many comparable sessions over at least this many
/// days with no real gain in estimated strength.
const int kPlateauSessions = 4;
const int kPlateauDays = 21;

/// A gain smaller than this (share of the best estimated 1RM) is noise —
/// day-to-day variation in a set to near failure is a few percent.
const double kNoiseBand = 0.02;

abstract final class ProgressionEngine {
  /// The decision for an exercise from its [history] (newest first, see
  /// [appearancesOf]) against the plan's [reps] range and [targetRir].
  ///
  /// [step] is the load step in kg in the player's unit (2.5 kg or 5 lb);
  /// when null it comes from [smallestStep].
  static ProgressionDecision decide({
    required List<ExerciseAppearance> history,
    required String reps,
    required int targetRir,
    required String equipment,
    String level = 'beginner',
    bool isolation = false,
    double? step,
    List<double>? availableKg,
    DateTime? now,
    double Function(double kg)? toUnit,
    String unitAr = 'كغ',
    String unitEn = 'kg',
  }) {
    String u(double kg) => _kg(toUnit == null ? kg : toUnit(kg));
    if (history.isEmpty) {
      return const ProgressionDecision(
        action: ProgressionAction.keepPlan,
        weightKg: 0,
        reasons: [Why.noHistory],
        confidence: DecisionConfidence.low,
        reasonAr:
            'أول مرة بهالتمرين: الوزن تقدير مبدئي. ابدأ بجولة إحماء خفيفة وعدّل حسب إحساسك وأول جولة.',
        reasonEn:
            'First time on this exercise: the weight is an estimate. Warm up light and adjust from how the first set feels.',
        recheckAr: 'بعد أول جلسة بنحسب من أرقامك الحقيقية.',
        recheckEn: 'After the first session it comes from your real numbers.',
      );
    }
    final last = history.first;
    // Stopped for pain before any set: the weight is the last one lifted.
    final w = last.workWeight > 0
        ? last.workWeight
        : history
              .firstWhere((a) => a.workWeight > 0, orElse: () => last)
              .workWeight;
    final bottom = repsBottom(reps) ?? last.bottom;
    final top = repsTop(reps) ?? last.top;
    final s =
        step ?? smallestStep(equipment, w, level: level, isolation: isolation);
    final basis = <String, Object>{
      'lastWeight': w,
      'lastReps': [for (final x in last.working) x.reps],
      if (last.avgRir != null) 'avgRir': last.avgRir!,
      'targetRir': targetRir,
      'range': reps,
      'sessions': history.length,
    };

    // A previous session is only comparable on the same machine and at the
    // same weight.
    final prev = history.length > 1 && history[1].machineId == last.machineId
        ? history[1]
        : null;
    final machineChanged =
        history.length > 1 && history[1].machineId != last.machineId;
    final now0 = now ?? DateTime.now();
    final gapDays = now0.difference(last.at).inDays;

    ProgressionDecision d(
      ProgressionAction action,
      double kg,
      List<String> why,
      DecisionConfidence c,
      String ar,
      String en, {
      int? targetReps,
      int setsDelta = 0,
      String recheckAr = '',
      String recheckEn = '',
      bool progress = false,
    }) => ProgressionDecision(
      action: action,
      weightKg: kg,
      reasons: [...why, if (machineChanged) Why.machineChanged],
      confidence: c,
      reasonAr: ar,
      reasonEn: en,
      targetReps: targetReps,
      setsDelta: setsDelta,
      recheckAr: recheckAr,
      recheckEn: recheckEn,
      countsAsProgress: progress,
      basis: basis,
    );

    // 1. Safety first: pain on a set stops the progression. Not a diagnosis
    //    and not a weight cut by a fixed %: the same weight at most, and a
    //    look at it before going on.
    if (last.anyPain) {
      return d(
        ProgressionAction.requestAssessment,
        w,
        const [Why.pain],
        DecisionConfidence.high,
        'آخر مرة حسّيت بألم بهالتمرين، فما في زيادة. إذا الألم حاد أو مستمر أو معه تورّم أو خدر، وقّف التمرين وراجع مختص. إذا كان خفيف ومعروف، كمّل بنفس الوزن أو أخف وبدون ألم.',
        'You felt pain on this exercise last time, so no increase. If it is sharp, lasting, or comes with swelling or numbness, stop it and see a professional. If it is mild and familiar, stay at this weight or lighter, pain-free.',
        recheckAr: 'بنرجع للزيادة بعد جلسة كاملة بدون ألم.',
        recheckEn: 'Progression resumes after a full pain-free session.',
      );
    }

    // 2. Long break: the comeback rules (training_conditions.dart) set the
    //    weight; here only no increase.
    if (gapDays >= 28) {
      return d(
        ProgressionAction.maintainWeight,
        w,
        const [Why.longGap],
        DecisionConfidence.low,
        'آخر مرة كانت قبل $gapDays يوم. ما منفترض إنك خسرت قوتك ولا إنها رجعت كاملة: ابدأ أخف وخلّي الإحماء وأول جولة يحددوا.',
        'Last time was $gapDays days ago. We assume neither that you lost it all nor that it is all there: start lighter and let the warm-up and first set decide.',
        recheckAr: 'بعد جلستين بنرجع للتقدّم العادي.',
        recheckEn: 'Normal progression after two sessions back.',
      );
    }

    // 3. Form slipped: the reps don't count as progress.
    if (last.anyFormBreak) {
      return d(
        ProgressionAction.maintainWeight,
        w,
        const [Why.formBreak],
        DecisionConfidence.high,
        'الأداء تراجع بجولة أو أكثر، فالتكرارات ما بتنحسب تقدّم. نفس الوزن، والتركيز على المدى الكامل والتحكّم.',
        'Form slipped on a set or more, so those reps do not count as progress. Same weight, full range and control first.',
        targetReps: bottom,
        recheckAr: 'الزيادة بترجع لما تخلص كل الجولات بأداء ثابت.',
        recheckEn: 'Increases resume once every set is done with steady form.',
      );
    }

    final avg = last.avgRir;

    // 4. Answers that contradict each other: lots left in the tank, yet
    //    sets unfinished. No decision on numbers that don't add up.
    if (avg != null && avg >= 3 && (last.anyUnderBottom || !last.allDone)) {
      return d(
        ProgressionAction.keepPlan,
        w,
        const [Why.conflicting],
        DecisionConfidence.low,
        'الأرقام متضاربة: قلت ضل معك عدّات كثير، بس الجولات ما اكتملت. ما رح نغيّر شي على هيك. الجلسة الجاية سجّل التكرارات والعدّات المتبقية بدقة.',
        'The numbers disagree: lots of reps left, yet sets unfinished. No change on that. Next time log the reps and the reps left as they were.',
        recheckAr: 'الجلسة الجاية بتوضّح.',
        recheckEn: 'The next session settles it.',
      );
    }

    // 5. Fell short.
    if (last.anyUnderBottom || !last.allDone) {
      final b = bottom ?? 0;
      final best = last.working.isEmpty
          ? 0
          : last.working.map((x) => x.reps).reduce(max);
      final severe =
          (b > 0 && best < b - 2) ||
          last.working.length * 2 < max(1, last.sets.length);
      final prevShort =
          prev != null &&
          (prev.anyUnderBottom || !prev.allDone) &&
          (prev.workWeight - w).abs() < 0.01;
      // Rests much shorter than planned explain a miss better than the
      // weight does: same weight, full rest first.
      if (last.shortRests && !severe) {
        return d(
          ProgressionAction.maintainWeight,
          w,
          const [Why.shortRests],
          DecisionConfidence.medium,
          'التكرارات نقصت، بس الراحة بين الجولات كانت أقصر بكثير من المخطط. نفس الوزن، وخذ الراحة كاملة الجلسة الجاية قبل ما نحكم.',
          'Reps fell short, but the rests were much shorter than planned. Same weight; take the full rest next time before judging it.',
          targetReps: bottom,
          recheckAr: 'إذا نقصت كمان على الراحة الكاملة، بنخفف.',
          recheckEn: 'If short again on full rest, it comes down.',
        );
      }
      if ((prevShort || severe) && w > 0 && s / w > kMaxJumpCompound) {
        // Even one step down is a big cut (a 5 kg stack plate on 20 kg is
        // 25 %): same weight, a lower rep target for now.
        final reps = max(1, min(best, (bottom ?? best) - 1));
        return d(
          ProgressionAction.decreaseReps,
          w,
          [prevShort ? Why.missedTwice : Why.missedBadly, Why.noSmallStep],
          DecisionConfidence.medium,
          'التكرارات نقصت على ${u(w)} $unitAr، بس أصغر تخفيف (${u(s)} $unitAr) = ${(s / w * 100).round()}٪، كثير. نفس الوزن بهدف $reps تكرار مؤقتاً، أو خفف بخطوة أصغر إذا الجهاز فيه.',
          'Reps fell short at ${u(w)} $unitEn, but the smallest cut (${u(s)} $unitEn) is ${(s / w * 100).round()}%, too much. Same weight aiming for $reps reps for now, or a smaller step if the machine has one.',
          targetReps: reps,
          recheckAr: 'لما توصل لأسفل المدى بكل الجولات بنرجع للخطة.',
          recheckEn: 'Back to the plan once every set reaches the range.',
        );
      }
      if ((prevShort || severe) && w > 0) {
        // How much lighter: a repeated small miss about 5 %, a large miss
        // (well under the range, or half the sets lost) about 10 % — never
        // more than that, on the equipment's real steps, and always at
        // least one step. Pain and illness don't come here (they stop or
        // hold, they don't cut by a percentage).
        final pct = severe ? 0.10 : 0.05;
        final nw = min(w - s, _ceilTo(w * (1 - pct), s));
        final target = nw <= 0 ? w : nw;
        final drop = ((w - target) / w * 100).round();
        final rirKnown = last.avgRir != null;
        return d(
          ProgressionAction.decreaseWeight,
          target,
          [prevShort ? Why.missedTwice : Why.missedBadly],
          prevShort && rirKnown
              ? DecisionConfidence.high
              : DecisionConfidence.medium,
          prevShort && !severe
              ? 'جلستين ورا بعض نقصت التكرارات شوي على ${u(w)} $unitAr. تخفيف بسيط لـ ${u(target)} $unitAr (حوالي $drop٪) لتكمّل كل الجولات بأداء سليم، وبعدها منرجع نطلع.'
              : 'التكرارات كانت أقل بكثير من المطلوب على ${u(w)} $unitAr. منخففها لـ ${u(target)} $unitAr (حوالي $drop٪)، مش أكثر.',
          prevShort && !severe
              ? 'Two sessions in a row a little short at ${u(w)} $unitEn. A small cut to ${u(target)} $unitEn (about $drop%) so every set is done with good form, then back up.'
              : 'Reps fell well short at ${u(w)} $unitEn. Down to ${u(target)} $unitEn (about $drop%), no more.',
          targetReps: bottom,
          recheckAr: 'لما تخلص كل الجولات بالمدى المطلوب بنرجع نزيد.',
          recheckEn: 'Back up once every set lands in the range.',
        );
      }
      return d(
        ProgressionAction.maintainWeight,
        w,
        const [Why.missedOnce],
        DecisionConfidence.medium,
        'جلسة وحدة ناقصة ما بتعني إن الوزن ثقيل. نفس الوزن، وانتبه للراحة بين الجولات والنوم. إذا تكرر منخفف.',
        'One short session does not make the weight too heavy. Same weight; watch the rest between sets and sleep. If it repeats, it comes down.',
        targetReps: bottom,
        recheckAr: 'إذا الجلسة الجاية كمان ناقصة، بنخفف.',
        recheckEn: 'If next session is short again, it comes down.',
      );
    }

    // 6. Everything at the top of the range.
    if (last.allAtTop && top != null) {
      if (last.longRests) {
        return d(
          ProgressionAction.maintainWeight,
          w,
          const [Why.longRests],
          DecisionConfidence.medium,
          'وصلت لأعلى التكرارات، بس الراحة كانت أطول بكثير من المخطط. أكّدها مرة على الراحة المعتادة قبل ما نزيد.',
          'You hit the top of the range, but on much longer rests than planned. Confirm it once on the usual rest before going up.',
          targetReps: top,
          recheckAr: 'نفس الأداء على الراحة المعتادة = زيادة.',
          recheckEn: 'The same on the usual rest = an increase.',
        );
      }
      // The hardest set, not the average: 4 / 2 / 0 left averages 2, yet
      // the last set was ground out to failure.
      final hardest = last.minRir;
      if (hardest != null && targetRir >= 2 && hardest <= targetRir - 2) {
        return d(
          ProgressionAction.maintainWeight,
          w,
          const [Why.hardestSet],
          DecisionConfidence.high,
          'خلّصت التكرارات، بس في جولة ما ضل فيها غير $hardest عدّة (الهدف $targetRir). المعدّل ما بيكفي لوحده: نثبّت الوزن لحد ما كل الجولات تيجي على الجهد المطلوب.',
          'Every rep done, but one set had only $hardest left (target $targetRir). The average is not enough: same weight until every set lands at the target effort.',
          targetReps: top,
          recheckAr: 'لما ولا جولة تنزل تحت ${targetRir - 1} = زيادة.',
          recheckEn: 'When no set drops under ${targetRir - 1} left = an increase.',
          progress: true,
        );
      }
      if (avg != null && avg < targetRir - 1) {
        return d(
          ProgressionAction.maintainWeight,
          w,
          const [Why.effortTooHigh],
          DecisionConfidence.high,
          'خلّصت التكرارات كلها، بس على حافة الفشل (أصعب من الهدف: خلّي $targetRir). نثبّت الوزن لحد ما يصير نفس الأداء أسهل.',
          'Every rep done, but at the edge of failure (harder than the target of $targetRir in reserve). Same weight until it gets easier.',
          targetReps: top,
          recheckAr: 'لما يضل معك $targetRir تقريباً على نفس الأداء = زيادة.',
          recheckEn:
              'When about $targetRir are left at the same reps = an increase.',
          progress: true,
        );
      }
      final confirmed =
          avg != null ||
          (prev != null &&
              prev.allAtTop &&
              (prev.workWeight - w).abs() < 0.01 &&
              !prev.anyFormBreak &&
              !prev.anyPain);
      if (!confirmed) {
        return d(
          ProgressionAction.maintainWeight,
          w,
          const [Why.topOnceNoRir],
          DecisionConfidence.medium,
          'وصلت لأعلى التكرارات بكل الجولات. ما سجّلت كم عدّة ضل معك، فمنأكّدها جلسة كمان قبل الزيادة.',
          'Top of the range on every set. Without the reps-left answer, one more session confirms it before the increase.',
          targetReps: top,
          recheckAr: 'إذا تكررت، أو جاوبت "كم ضل معك" وكان مناسب = زيادة.',
          recheckEn:
              'If it repeats, or the reps left fit the target = an increase.',
          progress: true,
        );
      }
      final why = avg != null ? Why.topWithEffort : Why.topTwice;
      if (w <= 0) {
        return d(
          ProgressionAction.increaseReps,
          0,
          [why, Why.bodyweight],
          DecisionConfidence.medium,
          'وصلت لأعلى التكرارات بوزن الجسم. زيد عدّتين، ولما يصير سهل انتقل لنسخة أصعب أو زيد مقاومة خفيفة.',
          'Top of the range at bodyweight. Add two reps; when that is easy, a harder variation or light added load.',
          targetReps: top + 2,
          progress: true,
        );
      }
      // The next weight that really exists: the gym's own weights when
      // known, else the smallest step.
      double? nextKg;
      if (availableKg != null && availableKg.isNotEmpty) {
        final above = [
          for (final k in availableKg)
            if (k > w + 0.01) k,
        ]..sort();
        nextKg = above.isEmpty ? null : above.first;
      } else {
        nextKg = w + s;
      }
      final stepUp = nextKg == null ? double.infinity : nextKg - w;
      final jump = stepUp / w;
      final maxJump = isolation ? kMaxJumpIsolation : kMaxJumpCompound;
      if (jump > maxJump && last.minReps >= top + 2) {
        // The extra reps are done and the next weight is still too big a
        // jump: the reps don't make it safe. Hold, and say what would
        // make progress possible. The app never proposes the jump by
        // itself; the player or coach can still type it in.
        return d(
          ProgressionAction.maintainWeight,
          w,
          [why, Why.noSmallStep],
          DecisionConfidence.medium,
          nextKg == null
              ? 'وصلت ${top + 2} تكرار وما في وزن أثقل متاح. خيارات: نطاق تكرارات أعلى، نزول أبطأ، أو تمرين بديل بتقدر تزيد فيه شوي شوي (كيبل).'
              : 'وصلت ${top + 2} تكرار، بس الوزن الجاي المتاح (${u(nextKg)} $unitAr) زيادة ${(jump * 100).round()}٪، أكبر من الحد الآمن (${(maxJump * 100).round()}٪). منثبّت الوزن. خيارات: وزن أصغر إذا متوفر، نزول أبطأ، أو تمرين بديل بتقدر تزيد فيه شوي شوي (كيبل).',
          nextKg == null
              ? 'You reached ${top + 2} reps and there is no heavier weight. Options: a higher rep range, slower lowering, or an alternative that loads in small steps (cable).'
              : 'You reached ${top + 2} reps, but the next available weight (${u(nextKg)} $unitEn) is a ${(jump * 100).round()}% jump, above the safe limit (${(maxJump * 100).round()}%). Holding the weight. Options: a smaller weight if there is one, slower lowering, or an alternative that loads in small steps (cable).',
          targetReps: top + 2,
          recheckAr: 'إذا لقيت وزن أصغر أو بدّلت التمرين، بنرجع نحسب.',
          recheckEn: 'With a smaller weight or another exercise, it is worked out again.',
          progress: true,
        );
      }
      if (jump > maxJump && last.minReps < top + 2) {
        return d(
          ProgressionAction.increaseReps,
          w,
          [why, Why.jumpTooBig],
          DecisionConfidence.high,
          'أصغر زيادة متاحة هي ${(min(jump, 9.99) * 100).round()}٪ من وزنك، قفزة كبيرة. منزيد التكرارات أول (لـ ${top + 2}) وبعدها منشوف إذا في وزن مناسب.',
          'The smallest available step is ${(min(jump, 9.99) * 100).round()}% of the weight, a big jump. Reps first (to ${top + 2}), then we see if a suitable weight exists.',
          targetReps: min(top + 2, last.minReps + 1),
          recheckAr: 'لما توصل ${top + 2} بكل الجولات بنراجع الوزن.',
          recheckEn: 'At ${top + 2} on every set the weight is looked at again.',
          progress: true,
        );
      }
      final nw = nextKg!;
      final sUp = nw - w;
      return d(
        ProgressionAction.increaseWeight,
        nw,
        [why],
        avg != null ? DecisionConfidence.high : DecisionConfidence.medium,
        avg != null
            ? 'خلّصت كل الجولات بأعلى التكرار ($top) وضل معك تقريباً ${avg.round()} عدّة، يعني الجهد مناسب. جرّب ${u(nw)} $unitAr (+${u(sUp)})، والتكرارات بترجع تنزل لـ ${bottom ?? top} وتطلع من جديد.'
            : 'جلستين ورا بعض خلّصت كل الجولات بأعلى التكرار ($top). جرّب ${u(nw)} $unitAr (+${u(sUp)})، والتكرارات بترجع تنزل لـ ${bottom ?? top} وتطلع من جديد.',
        avg != null
            ? 'Every set at the top of the range ($top) with about ${avg.round()} left: the effort fits. Try ${u(nw)} $unitEn (+${u(sUp)}); reps drop to ${bottom ?? top} and climb again.'
            : 'Two sessions in a row at the top of the range ($top). Try ${u(nw)} $unitEn (+${u(sUp)}); reps drop to ${bottom ?? top} and climb again.',
        targetReps: bottom ?? top,
        recheckAr:
            'إذا الوزن الجديد نزّل التكرارات تحت ${bottom ?? top}، منرجع للوزن السابق.',
        recheckEn:
            'If the new weight drops reps under ${bottom ?? top}, back to the previous one.',
        progress: true,
      );
    }

    // 7. In the range, every set done: has it stopped moving?
    final plateau = detectPlateau(history, now: now0);
    if (plateau) {
      return d(
        ProgressionAction.requestAssessment,
        w,
        const [Why.plateau],
        DecisionConfidence.medium,
        'آخر $kPlateauSessions جلسات أو أكثر على هالتمرين بدون تحسّن حقيقي. قبل ما نزيد جولات: راجع الجهد (كم بيضل معك)، الراحة، النوم والتعب، والالتزام. التعديل بيكون متغيّر واحد بالمرة.',
        'Four or more sessions on this exercise without real gain. Before adding sets: check the effort (reps left), rest, sleep and fatigue, and consistency. Then change one thing at a time.',
        targetReps: min(top ?? 99, last.minReps + 1),
        recheckAr: 'بعد التعديل بنقيس أسبوعين أو ثلاثة.',
        recheckEn: 'After the change, measure for two or three weeks.',
      );
    }

    // 8. Double progression: same weight, one more rep on the sets below
    //    the top.
    final next = top == null ? null : min(top, last.minReps + 1);
    return d(
      ProgressionAction.increaseReps,
      w,
      const [Why.repsFirst],
      DecisionConfidence.high,
      top == null
          ? 'نفس الوزن، وحاول تحسّن الأداء.'
          : 'نفس الوزن (${u(w)} $unitAr)، وحاول تزيد عدّة على الجولات اللي تحت $top. لما كل الجولات توصل $top بالجهد المطلوب، منزيد الوزن.',
      top == null
          ? 'Same weight; aim to do a little better.'
          : 'Same weight (${u(w)} $unitEn); one more rep on the sets under $top. When every set reaches $top at the target effort, the weight goes up.',
      targetReps: next,
      progress: true,
    );
  }

  /// No real gain over at least [kPlateauSessions] comparable sessions
  /// (same machine) spanning at least [kPlateauDays] days, without a break
  /// of two weeks or more inside: the best estimated 1RM of the latest
  /// half is not above the earlier half's by more than [kNoiseBand].
  /// Bodyweight: the best reps.
  static bool detectPlateau(List<ExerciseAppearance> history, {DateTime? now}) {
    if (history.length < kPlateauSessions) return false;
    final machine = history.first.machineId;
    final same = <ExerciseAppearance>[];
    for (final a in history) {
      if (a.machineId != machine) break;
      if (same.isNotEmpty && same.last.at.difference(a.at).inDays >= 14) {
        break; // a break resets the comparison
      }
      same.add(a);
      if (same.length >= 8) break;
    }
    if (same.length < kPlateauSessions) return false;
    if (same.first.at.difference(same.last.at).inDays < kPlateauDays) {
      return false;
    }
    double score(ExerciseAppearance a) => a.workWeight > 0
        ? a.bestE1rm
        : a.working.fold(0, (m, s) => max(m, s.reps)).toDouble();
    final half = same.length ~/ 2;
    final recent = same.take(half).map(score).reduce(max);
    final earlier = same.skip(half).map(score).reduce(max);
    if (earlier <= 0) return false;
    return recent <= earlier * (1 + kNoiseBand);
  }
}

// ── Inside the session ─────────────────────────────────────────────────────

enum SetAdviceKind { none, increase, decrease, moreRest, stop }

/// What the next set of the same exercise should do after this one —
/// the coach watching the first work set and adjusting the rest.
class SetAdvice {
  const SetAdvice(
    this.kind, {
    this.weightKg,
    this.extraRestSec = 0,
    this.ar = '',
    this.en = '',
  });
  final SetAdviceKind kind;
  final double? weightKg;
  final int extraRestSec;
  final String ar;
  final String en;

  static const none = SetAdvice(SetAdviceKind.none);
}

/// Advice for the remaining sets after a set of [kg] × [reps] with [rir]
/// left (null = not answered), against the plan's [repsTarget] and
/// [targetRir]. [firstSet]: only the first work set may move the weight up
/// — later sets carry the session's fatigue and are expected to drop.
SetAdvice adviseNextSet({
  required double kg,
  required int reps,
  required int? rir,
  required String repsTarget,
  required int targetRir,
  required double step,
  required bool firstSet,
  bool pain = false,
  bool formBreak = false,
  bool lastSet = false,
  bool calibrating = false,
  double? capKg,
  double Function(double kg)? toUnit,
  String unitAr = 'كغ',
  String unitEn = 'kg',
}) {
  String u(double kg) => _kg(toUnit == null ? kg : toUnit(kg));
  if (pain) {
    return const SetAdvice(
      SetAdviceKind.stop,
      ar: 'وقّف هالتمرين اليوم وما تجرّب أوزان أثقل. إذا الألم حاد أو مفاجئ، أو معه فرقعة أو تورّم أو خدر أو ضعف، راجع مختص.',
      en: 'Stop this exercise today and do not try heavier weights. If the pain is sharp or sudden, or comes with a pop, swelling, numbness or weakness, see a professional.',
    );
  }
  if (lastSet || kg <= 0 || reps <= 0) return SetAdvice.none;
  final bottom = repsBottom(repsTarget);
  final s = step <= 0 ? 2.5 : step;
  // About 5–10 % lighter, on the equipment's steps, at least one step.
  double down() => max(s, min(kg - s, ((kg * 0.925) / s).round() * s));
  if (formBreak) {
    final nw = down();
    if (nw >= kg) return SetAdvice.none;
    return SetAdvice(
      SetAdviceKind.decrease,
      weightKg: nw,
      ar: 'الأداء تراجع: خفف لـ ${u(nw)} $unitAr للجولات الجاية وركّز على المدى والتحكّم.',
      en: 'Form slipped: ${u(nw)} $unitEn for the next sets, full range and control.',
    );
  }
  // No history on this exercise (or the first session back): the first
  // work set is the calibration — what the player really did sets the
  // weight, not the estimate from body weight and level.
  if (calibrating && firstSet && rir != null) {
    final want = firstSetWorkWeight(
      kg: kg,
      reps: reps,
      rir: rir,
      repsTarget: repsTarget,
      targetRir: targetRir,
      step: s,
    );
    // Coming back: never above what was lifted before the break, from one
    // set — the rest of the way back is the following sessions'.
    final capped = want != null && capKg != null && capKg > 0 && want > capKg
        ? max(kg, capKg)
        : want;
    if (capped != null && capped > kg) {
      final want = capped;
      return SetAdvice(
        SetAdviceKind.increase,
        weightKg: want,
        ar: 'جولة معايرة: من ${u(kg)} $unitAr × $reps وضل معك $rir، وزن العمل الأنسب تقريباً ${u(want)} $unitAr. تقدير من جولة وحدة (ثقة منخفضة)، فإذا حسّيته ثقيل ارجع.',
        en: 'Calibration set: from ${u(kg)} $unitEn × $reps with $rir left, the working weight is about ${u(want)} $unitEn. An estimate from one set (low confidence); if it feels heavy, go back.',
      );
    }
    if (want != null && want < kg) {
      return SetAdvice(
        SetAdviceKind.decrease,
        weightKg: want,
        ar: 'جولة معايرة: ${u(kg)} $unitAr × $reps وضل معك $rir أصعب من الهدف. وزن العمل الأنسب تقريباً ${u(want)} $unitAr.',
        en: 'Calibration set: ${u(kg)} $unitEn × $reps with $rir left is harder than the target. The working weight is about ${u(want)} $unitEn.',
      );
    }
    return SetAdvice.none;
  }
  if (bottom != null && reps < bottom) {
    if (rir == null || rir <= 0) {
      final nw = down();
      if (nw >= kg) return SetAdvice.none;
      return SetAdvice(
        SetAdviceKind.decrease,
        weightKg: nw,
        ar: 'التكرارات أقل من المطلوب ($bottom). جرّب ${u(nw)} $unitAr للجولة الجاية.',
        en: 'Reps under the range ($bottom). Try ${u(nw)} $unitEn next set.',
      );
    }
    return const SetAdvice(
      SetAdviceKind.moreRest,
      extraRestSec: 30,
      ar: 'التكرارات أقل من المطلوب وضل معك عدّات: خذ ٣٠ ثانية راحة زيادة.',
      en: 'Reps under the range with reps left: take 30 seconds more rest.',
    );
  }
  if (rir == null) return SetAdvice.none;
  if (rir == 0 && targetRir >= 2) {
    return const SetAdvice(
      SetAdviceKind.moreRest,
      extraRestSec: 30,
      ar: 'الجولة كانت أصعب من الهدف. خذ ٣٠ ثانية زيادة، وإذا ضلّت هيك خفف شوي.',
      en: 'Harder than the target. Take 30 seconds more; if it stays like this, go a little lighter.',
    );
  }
  if (firstSet && rir >= targetRir + 3 && (bottom == null || reps >= bottom)) {
    final nw = kg + s;
    return SetAdvice(
      SetAdviceKind.increase,
      weightKg: nw,
      ar: 'الوزن أخف من المطلوب (ضل معك $rir+ والهدف $targetRir). إذا الأداء كان سليم جرّب ${u(nw)} $unitAr للجولة الجاية.',
      en: 'Lighter than intended ($rir+ left, target $targetRir). If the form was clean, try ${u(nw)} $unitEn next set.',
    );
  }
  return SetAdvice.none;
}

/// The working weight a first set of [kg] × [reps] with [rir] left points
/// to, for the bottom of [repsTarget] at [targetRir] left — or null when it
/// is within a step of [kg]. The same estimate the intro week uses between
/// sessions (intro_week.dart calibratedWeight: RIR-adjusted Epley, bounded,
/// rounded down to the step), so the two never disagree.
double? firstSetWorkWeight({
  required double kg,
  required int reps,
  required int rir,
  required String repsTarget,
  required int targetRir,
  required double step,
}) {
  if (kg <= 0 || reps <= 0 || step <= 0) return null;
  final target = repsBottom(repsTarget) ?? repsTop(repsTarget);
  if (target == null) return null;
  final want = calibratedWeight(
    weight: kg,
    reps: reps,
    rir: rir,
    targetReps: target,
    targetRir: targetRir,
    step: step,
  );
  if ((want - kg).abs() < step - 1e-9 || want <= 0) return null;
  return want;
}

String _kg(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// Every exercise's appearances in [sessions], newest first — for the plan,
/// which weighs every exercise at once ([appearancesOf] for one).
Map<String, List<ExerciseAppearance>> appearancesByName(
  Iterable<({DateTime? at, List<dynamic>? log})> sessions,
) {
  final out = <String, List<ExerciseAppearance>>{};
  for (final s in sessions) {
    final at = s.at;
    if (at == null) continue;
    for (final e in s.log ?? const []) {
      if (e is! Map) continue;
      final name = e['name'];
      if (name is! String || name.isEmpty) continue;
      final a = ExerciseAppearance.fromLog(e, at);
      if (a != null && (a.working.isNotEmpty || a.anyPain)) {
        (out[name] ??= []).add(a);
      }
    }
  }
  for (final l in out.values) {
    l.sort((a, b) => b.at.compareTo(a.at));
  }
  return out;
}

// ── The block's lighter week ───────────────────────────────────────────────

/// Why a block's lighter week (the deload) is needed.
enum LighterWeekReason {
  /// Not enough in this block to say it is going well (intermediate and
  /// advanced: fewer than [kBlockEvidenceSessions] sessions, or no lift
  /// moved up) — the planned lighter week stays.
  notEnoughData,
  sick,
  tired,
  pain,
  formBreak,
  plateau,
}

/// Intermediate / advanced: sessions in the block needed before "it is
/// going well" can be said.
const int kBlockEvidenceSessions = 4;

/// Why this block ends with the full lighter week, or null when a normal
/// week with one more rep in reserve does instead.
///
/// The coach guide: a lighter week is "a few days or a week, depending on
/// the case" — a response to fatigue, not a date. The 5th week is the
/// review point for everyone; the sets are cut only when something in the
/// block calls for it:
///   * a sick day ([sick]), a tired weekly check-in ([tired]), a set
///     flagged for pain or for form slipping, or a plateau on an exercise
///     trained in the block → the lighter week;
///   * otherwise a beginner (still gaining every session) → a normal week;
///   * otherwise intermediate / advanced → a normal week only with positive
///     evidence: at least [kBlockEvidenceSessions] sessions in the block and
///     a lift whose estimated strength went up; without it, the planned
///     lighter week ([LighterWeekReason.notEnoughData]).
/// The player can still choose either way (SplitSetupData.keepGoingBlock).
LighterWeekReason? lighterWeekReason({
  required bool beginner,
  required Iterable<({DateTime? at, List<dynamic>? log})> sessions,
  required DateTime blockStart,
  required DateTime now,
  bool sick = false,
  bool tired = false,
}) {
  if (sick) return LighterWeekReason.sick;
  if (tired) return LighterWeekReason.tired;
  final past = [
    for (final s in sessions)
      if (s.at != null && !s.at!.isAfter(now)) s,
  ];
  final byName = appearancesByName(past);
  var formBreak = false;
  for (final list in byName.values) {
    for (final a in list) {
      if (a.at.isBefore(blockStart)) break;
      if (a.anyPain) return LighterWeekReason.pain;
      if (a.anyFormBreak) formBreak = true;
    }
  }
  if (formBreak) return LighterWeekReason.formBreak;
  for (final list in byName.values) {
    if (list.first.at.isBefore(blockStart)) continue;
    if (ProgressionEngine.detectPlateau(list, now: now)) {
      return LighterWeekReason.plateau;
    }
  }
  if (beginner) return null;
  final inBlock = {
    for (final s in past)
      if (!s.at!.isBefore(blockStart))
        DateTime(s.at!.year, s.at!.month, s.at!.day),
  };
  if (inBlock.length < kBlockEvidenceSessions) {
    return LighterWeekReason.notEnoughData;
  }
  // A lift that moved up inside the block, beyond day-to-day noise.
  for (final list in byName.values) {
    final block = [
      for (final a in list)
        if (!a.at.isBefore(blockStart) && a.bestE1rm > 0) a,
    ];
    if (block.length < 2) continue;
    final newest = block.first;
    final oldest = block.last;
    if (newest.machineId == oldest.machineId &&
        newest.bestE1rm > oldest.bestE1rm * (1 + kNoiseBand)) {
      return null;
    }
  }
  return LighterWeekReason.notEnoughData;
}
