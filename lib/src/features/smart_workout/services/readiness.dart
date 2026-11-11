import 'dart:math';

import '../models/routine_model.dart';
import '../providers/exercise_prefs_provider.dart' show PainRegion;
import 'workout_plan_engine.dart';

/// «جاهز اليوم؟» — three taps before a session: sleep, energy, how the
/// muscles feel. A tired day turns into a lighter session instead of a bad
/// one; pain stops the movements that load the sore area and tells the
/// coach.
///
/// Pure Dart; see test/unit/utils/plan_building_test.dart.

/// Each answer is 0 (good) … 2 (bad).
class Readiness {
  const Readiness({
    required this.sleep,
    required this.energy,
    required this.soreness,
    this.pain = false,
    this.painRegion = '',
    this.illness = 0,
  });

  /// 0 slept well, 1 a bit short, 2 badly.
  final int sleep;

  /// 0 full of energy, 1 normal, 2 drained.
  final int energy;

  /// 0 fresh, 1 a little stiff, 2 very sore.
  final int soreness;

  /// It HURTS (not soreness): [painRegion] is a PainRegion id, '' when it
  /// is somewhere else.
  final bool pain;
  final String painRegion;

  /// Feeling ill (the "neck check" sports medicine uses — a rule of thumb,
  /// not a diagnosis):
  ///   0 not ill;
  ///   1 above the neck only (runny nose, mild sore throat): training can
  ///     go on, lighter, if the warm-up feels fine;
  ///   2 below the neck or whole body (fever, body aches, chest congestion,
  ///     vomiting / diarrhoea): no training today;
  ///   3 a warning sign (chest pain, shortness of breath, fainting or
  ///     dizziness, a racing or irregular heartbeat): stop and get medical
  ///     care — never "train through it".
  final int illness;

  /// Normal energy is a normal day — it adds nothing; drained counts double;
  /// a head cold adds one.
  int get score =>
      sleep + (energy == 2 ? 2 : 0) + soreness + (illness == 1 ? 1 : 0);

  /// Illness below the neck or a warning sign decides on its own; the rest
  /// is the score. A tired score never cancels the session by itself: it
  /// offers a lighter one, and the first work set has the last word (the
  /// session's set advice, progression_engine.dart).
  ReadinessVerdict get verdict => illness >= 3
      ? ReadinessVerdict.medical
      : illness == 2
          ? ReadinessVerdict.sick
          : score >= 5
              ? ReadinessVerdict.rest
              : score >= 3
                  ? ReadinessVerdict.lighter
                  : ReadinessVerdict.go;

  /// Which answers moved today away from «as planned», in words — shown
  /// with the offer, so the player sees why. Normal energy, a little
  /// stiffness or a short night alone are not reasons.
  List<({String en, String ar})> get reasons => [
        if (illness >= 3)
          (en: 'a warning sign', ar: 'علامة خطر')
        else if (illness == 2)
          (en: 'ill below the neck', ar: 'مرض تحت الرقبة')
        else if (illness == 1)
          (en: 'a head cold', ar: 'رشح خفيف'),
        if (verdict != ReadinessVerdict.go || illness > 0) ...[
          if (sleep == 2)
            (en: 'slept badly', ar: 'نوم سيء')
          else if (sleep == 1)
            (en: 'a short night', ar: 'نوم أقل'),
          if (energy == 2) (en: 'drained', ar: 'طاقة خلصانة'),
          if (soreness == 2)
            (en: 'very sore', ar: 'عضلات موجوعة كتير')
          else if (soreness == 1)
            (en: 'a little stiff', ar: 'شد خفيف'),
        ],
        if (pain) (en: 'pain', ar: 'ألم'),
      ];

  /// What the check offers instead of «as planned»: 'none', 'lighter',
  /// 'lighterOrRest', or 'rest' (ill, or a warning sign — the only cases
  /// where training is not offered). Ordinary tiredness never takes the
  /// session away: it is an offer the player can turn down.
  String get offered => switch (verdict) {
        ReadinessVerdict.go => 'none',
        ReadinessVerdict.lighter => 'lighter',
        ReadinessVerdict.rest => 'lighterOrRest',
        ReadinessVerdict.sick || ReadinessVerdict.medical => 'rest',
      };

  Map<String, dynamic> toJson() => {
        'sleep': sleep,
        'energy': energy,
        'soreness': soreness,
        'pain': pain,
        if (pain) 'painRegion': painRegion,
        if (illness > 0) 'illness': illness,
        'score': score,
      };
}

enum ReadinessVerdict {
  /// Train as planned.
  go,

  /// Offer the lighter session.
  lighter,

  /// Offer the lighter session — or a rest day instead.
  rest,

  /// Ill below the neck: no training today, the way back eases in.
  sick,

  /// A warning sign: stop, get medical care. No session is offered.
  medical,
}

/// The readiness check as kept with the session: the answers, what was
/// offered and why, what the player chose, whether that was the offer
/// ([accepted]: null when nothing was offered), and what changed in the
/// session because of it ([removed]: exercises taken out for pain;
/// [lighter]: one set fewer, one more rep in reserve).
Map<String, dynamic> readinessTrace(
  Readiness r,
  String choice, {
  List<String> removed = const [],
  bool lighter = false,
}) {
  final offered = r.offered;
  final bool? accepted = switch (offered) {
    'none' => null,
    'lighter' => choice == 'lighter',
    'lighterOrRest' => choice == 'lighter' || choice == 'rest',
    _ => choice == 'rest',
  };
  return {
    'verdict': r.verdict.name,
    'choice': choice,
    'answers': r.toJson(),
    'offered': offered,
    'reasons': [for (final x in r.reasons) x.en],
    'accepted': ?accepted,
    'changes': [
      if (lighter) 'lighter',
      for (final n in removed) 'removed:$n',
    ],
  };
}

/// Today's session, lighter: one set fewer (never under 2), one more rep in
/// reserve (never over 4). The weights hold — no step up today (the session
/// screen keeps last time's weight).
List<RoutineExercise> lighterSession(List<RoutineExercise> exercises) => [
      for (final e in exercises)
        e.copyWith(
          sets: max(min(2, e.sets), e.sets - 1),
          targetRir: min(4, (e.targetRir ?? 2) + 1),
        ),
    ];

/// Whether [name] loads [region] — the same test the plan uses to rest a
/// sore area (TrainingProfile.avoidPatterns / avoidTokens).
bool loadsRegion(String name, PainRegion region) {
  if (region.patterns.contains(WorkoutPlanEngine.movementPatternOf(name))) {
    return true;
  }
  final lower = name.toLowerCase();
  return region.tokens.any((t) => TrainingProfile.nameHasToken(lower, t));
}
