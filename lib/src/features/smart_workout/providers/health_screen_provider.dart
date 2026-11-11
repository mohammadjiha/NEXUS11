import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/report_error.dart';
import '../../auth/data/auth_repository.dart';
import '../data/training_repository.dart';
import '../models/injury_catalog.dart';
import '../services/return_guide.dart';
import '../services/workout_plan_engine.dart';
import 'workout_history_provider.dart';

/// The short health check before an automatic plan (pre-participation
/// screening). The app does not diagnose anything: a "yes" to any question
/// stops the AUTOMATIC plan and hands the player to their coach, who looks
/// at it and either clears them or builds their plan by hand.
///
/// On users/{uid}:
///   healthScreen     { answers: {id: bool}, injuryAreas, flagged, at,
///                      healed: {injuries, at} } — the player's own answers
///                    (self-editable in firestore.rules); `healed` is the
///                    injuries they said have healed, and when;
///   healthClearance  { at, byUid, byName }                 — the coach's
///                    "reviewed, the automatic plan may go ahead"; only gym
///                    staff and the super admin can write it.
/// A clearance counts only if it is newer than the answers: answering again
/// with a "yes" asks for a fresh look.
/// An injury the list (kInjuryTypes) doesn't cover: the app can't steer the
/// plan around it, so it waits for the coach.
const kInjuryOtherArea = kInjuryOther;

/// How long a healed injury's movements come back lighter (return_guide.dart).
const kInjuryReturnDays = 14;

class HealthScreen {
  const HealthScreen({
    required this.answers,
    required this.at,
    required this.clearedAt,
    required this.clearedBy,
    this.injuryAreas = const [],
    this.healedInjuries = const [],
    this.healedAt,
    this.painMovements = const [],
    this.healedAssessed,
    this.healedNote = '',
    this.returnGuide,
  });

  /// Asked when the player says an injury healed: did a specialist (doctor
  /// or physiotherapist) assess it and let them go back — 'yes' | 'no' |
  /// 'unsure'; null on an answer given before the question existed.
  final String? healedAssessed;

  /// The specialist's instructions as the player reported them.
  final String healedNote;

  /// The specialist's instructions as the coach entered them
  /// (healthClearance.returnGuide) — what the return follows when present.
  final ReturnGuide? returnGuide;

  /// «أي حركة بتوجعك؟» — kPainMovements ids, asked with the injury.
  final List<String> painMovements;

  /// The sore movements, while the injury answer stays "yes".
  List<String> get painMovementsNow => injury
      ? [for (final m in painMovements) if (painMovementById(m) != null) m]
      : const [];

  /// Question ids, in the order they are asked.
  static const questions = ['heart', 'symptoms', 'injury', 'meds', 'other'];

  /// The questions a "yes" to which needs a PERSON — heart, chest pain or
  /// dizziness, regular medication, another condition. The app does not
  /// decide around these: the automatic plan waits for the coach.
  static const medicalQuestions = ['heart', 'symptoms', 'meds', 'other'];

  /// The "yes" answers serious enough that the plan stays a DRAFT until the
  /// coach reviews it: a heart or blood-pressure condition, chest pain or
  /// dizziness on effort, another condition (pregnancy, chronic illness —
  /// training changes a lot then). Regular medication is not one of them:
  /// the plan runs and the coach reviews it at the same time ([lookWanted]),
  /// so the coach is not asked to unlock every player on daily pills.
  static const draftQuestions = ['heart', 'symptoms', 'other'];

  final Map<String, bool> answers;
  final DateTime? at;
  final DateTime? clearedAt;
  final String clearedBy;

  /// Which injury (kInjuryTypes ids — or the pain-area ids the first
  /// version saved, see injuryById — or [kInjuryOtherArea]); asked when the
  /// injury question is a "yes".
  final List<String> injuryAreas;

  /// The injuries the player last said have healed, and when.
  final List<String> healedInjuries;
  final DateTime? healedAt;

  bool get answered => answers.isNotEmpty;

  /// Any "yes" at all (what the coach's panel shows).
  bool get flagged => answers.values.any((v) => v);

  /// A current injury or recent surgery.
  bool get injury => (answers['injury'] ?? false);

  /// The injuries the app can train around (see injury_catalog.dart), while
  /// the injury answer stays "yes".
  List<String> get knownInjuryAreas => injury
      ? [for (final a in injuryAreas) if (injuryById(a) != null) a]
      : const [];

  /// Healed in the last [kInjuryReturnDays] days (and not back since): their
  /// movements come back as [injuryReturnOf] allows — only once assessed,
  /// at the start the specialist or the coach set, or an estimate.
  List<String> returningInjuries([DateTime? now]) {
    final h = healedAt;
    if (h == null || healedInjuries.isEmpty) return const [];
    final t = now ?? DateTime.now();
    if (t.difference(h).inDays >= kInjuryReturnDays) return const [];
    final current = knownInjuryAreas.map(_key).toSet();
    return [
      for (final a in healedInjuries)
        if (injuryById(a) != null && !current.contains(_key(a))) a,
    ];
  }

  static String _key(String id) => injuryById(id)?.id ?? id;

  /// The automatic plan stops for the coach: a medical "yes", or an injury
  /// the app can't place (no area given — as every answer before areas were
  /// asked — or «مكان ثاني»). An injury in a known area does NOT stop it:
  /// the app leaves that area's movements out and tells the coach.
  ///
  /// «إصابة ثانية» with the movement that hurts named does not stop it
  /// either: the plan carries on without that movement, and the coach
  /// reviews it at the same time ([lookWanted]). Without a movement, the app
  /// has nothing to steer by, so it still waits.
  bool get holds =>
      draftQuestions.any((q) => (answers[q] ?? false)) ||
      (injury &&
          (injuryAreas.isEmpty ||
              (injuryAreas.contains(kInjuryOtherArea) &&
                  painMovementsNow.isEmpty)));

  /// An injury the app is training around on the player's word alone —
  /// «إصابة ثانية» plus the movement that hurts: the coach should look, but
  /// the plan does not wait for it.
  /// Regular medication («دوا دائم») is the same: worth a look, not a stop.
  bool get lookWanted =>
      !holds &&
      ((answers['meds'] ?? false) ||
          (injury &&
              injuryAreas.contains(kInjuryOtherArea) &&
              painMovementsNow.isNotEmpty));

  /// [lookWanted] and nobody has looked since the answers were given.
  bool get needsLook {
    if (!lookWanted) return false;
    final c = clearedAt;
    if (c == null) return true;
    final a = at;
    return a != null && c.isBefore(a);
  }

  /// The medical questions answered "yes".
  List<String> get medicalYes => [
        for (final q in medicalQuestions)
          if (answers[q] ?? false) q,
      ];

  /// Held ONLY because the injury has no area yet — every injury answer
  /// given before the area was asked. Picking the area lifts it; no coach
  /// needed.
  bool get holdsForAreaOnly =>
      injury &&
      injuryAreas.isEmpty &&
      !draftQuestions.any((q) => answers[q] ?? false);

  /// A hold nobody has looked at since it was given.
  bool get needsReview {
    if (!holds) return false;
    final c = clearedAt;
    if (c == null) return true;
    final a = at;
    return a != null && c.isBefore(a);
  }

  static const empty = HealthScreen(
    answers: {},
    at: null,
    clearedAt: null,
    clearedBy: '',
  );

  /// What a set of answers stops: written as `flagged` on the document, the
  /// field the coach's lists and the server read.
  static bool holdsFor(
    Map<String, bool> answers,
    List<String> areas, {
    List<String> movements = const [],
  }) =>
      HealthScreen(
        answers: answers,
        at: null,
        clearedAt: null,
        clearedBy: '',
        injuryAreas: areas,
        painMovements: movements,
      ).holds;

  factory HealthScreen.fromUserDoc(Map<String, dynamic>? d) {
    if (d == null) return empty;
    final hs = d['healthScreen'];
    final hc = d['healthClearance'];
    final answers = <String, bool>{};
    final areas = <String>[];
    final healed = <String>[];
    final moves = <String>[];
    DateTime? at;
    DateTime? healedAt;
    String? assessed;
    var healedNote = '';
    ReturnGuide? guide;
    if (hs is Map) {
      final rawAreas = hs['injuryAreas'];
      if (rawAreas is List) areas.addAll(rawAreas.whereType<String>());
      final rawMoves = hs['painMovements'];
      if (rawMoves is List) moves.addAll(rawMoves.whereType<String>());
      final h = hs['healed'];
      if (h is Map) {
        final ids = h['injuries'];
        if (ids is List) healed.addAll(ids.whereType<String>());
        final t = h['at'];
        if (t is Timestamp) healedAt = t.toDate();
        final a = h['assessed'];
        if (a is String && const ['yes', 'no', 'unsure'].contains(a)) {
          assessed = a;
        }
        if (h['note'] is String) healedNote = h['note'] as String;
      }
      final raw = hs['answers'];
      if (raw is Map) {
        raw.forEach((k, v) {
          if (v is bool) answers['$k'] = v;
        });
      }
      final t = hs['at'];
      if (t is Timestamp) at = t.toDate();
    }
    DateTime? clearedAt;
    var clearedBy = '';
    if (hc is Map) {
      final t = hc['at'];
      if (t is Timestamp) clearedAt = t.toDate();
      if (hc['byName'] is String) clearedBy = hc['byName'] as String;
      final gt = hc['returnGuideAt'];
      guide = ReturnGuide.fromJson(
        hc['returnGuide'],
        at: gt is Timestamp ? gt.toDate() : null,
        byName: hc['returnGuideBy'] is String ? hc['returnGuideBy'] as String : '',
      );
    }
    return HealthScreen(
      answers: answers,
      at: at,
      clearedAt: clearedAt,
      clearedBy: clearedBy,
      injuryAreas: areas,
      healedInjuries: healed,
      healedAt: healedAt,
      painMovements: moves,
      healedAssessed: assessed,
      healedNote: healedNote,
      returnGuide: guide,
    );
  }
}

/// What a current injury asks of the automatic plan (injury_catalog.dart):
/// the movements kept out, the muscles around it that train lighter, the
/// rehab exercise that opens their sessions — for as long as the injury
/// answer stays "yes". Used by the player's plan and the coach's view of it.
InjuryPlan injuryPlanOf(HealthScreen? h) {
  final known = InjuryPlan.of(h?.knownInjuryAreas ?? const <String>[]);
  final moves = painMovementsPlan(h?.painMovementsNow ?? const <String>[]);
  if (moves.isEmpty) return known;
  // The movements that hurt join what the known injuries keep out.
  return InjuryPlan(
    patterns: {...known.patterns, ...moves.patterns},
    tokens: {...known.tokens, ...moves.tokens},
    cautionMuscles: known.cautionMuscles,
    rehabNames: known.rehabNames,
  );
}

/// The injuries healed in the last two weeks: their movements.
InjuryPlan returningPlanOf(HealthScreen? h) =>
    InjuryPlan.of(h?.returningInjuries() ?? const <String>[]);

/// How the return goes for [h] (return_guide.dart), with [history] read for
/// pain on a returning movement since it healed — a set marked «وجع», or
/// the pain question before a set answered other than «ما في ألم».
InjuryReturn injuryReturnFor(
  HealthScreen? h,
  List<CompletedSession> history, {
  DateTime? now,
}) {
  final returning = h?.returningInjuries(now) ?? const <String>[];
  if (h == null || returning.isEmpty) return InjuryReturn.nothing;
  final plan = InjuryPlan.of(returning);
  final since = h.healedAt;
  var pain = false;
  for (final s in history) {
    final at = s.timestamp;
    if (since != null && (at == null || at.isBefore(since))) continue;
    for (final e in s.exercisesLog ?? const []) {
      if (e is! Map || e['name'] is! String) continue;
      if (!_matches(e['name'] as String, plan)) continue;
      final check = e['painCheck'];
      final sets = e['sets'];
      if ((check is String && check != 'none') ||
          (sets is List && sets.any((x) => x is Map && x['pain'] == true))) {
        pain = true;
      }
    }
  }
  return injuryReturnOf(
    returning: returning,
    assessed: h.healedAssessed,
    playerNote: h.healedNote,
    guide: h.returnGuide,
    painSince: pain,
  );
}

bool _matches(String name, InjuryPlan plan) {
  if (plan.patterns.contains(WorkoutPlanEngine.movementPatternOf(name))) {
    return true;
  }
  final n = name.toLowerCase();
  return plan.tokens.any((t) => TrainingProfile.nameHasToken(n, t));
}

/// [name] is a movement of an injury coming back ([returningPlanOf]).
bool isReturningMovement(String name, HealthScreen? h) =>
    _matches(name, returningPlanOf(h));

Stream<HealthScreen> _watch(Ref ref, String uid) => ref
    .watch(trainingRepositoryProvider)
    .watchUserDoc(uid)
    .map(HealthScreen.fromUserDoc)
    .handleError((Object e) => logIgnoredError(e, 'workout.healthScreen.watch'));

/// The signed-in player's return after an injury (return_guide.dart).
final injuryReturnProvider = Provider<InjuryReturn>((ref) => injuryReturnFor(
      ref.watch(healthScreenProvider).asData?.value,
      ref.watch(workoutHistoryProvider),
    ));

/// The signed-in player's screening.
final healthScreenProvider = StreamProvider<HealthScreen>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(HealthScreen.empty);
  return _watch(ref, uid);
});

/// A player's screening, for their coach.
final playerHealthScreenProvider =
    StreamProvider.family<HealthScreen, String>((ref, uid) => _watch(ref, uid));

/// The automatic plan is on hold for the signed-in player.
final autoPlanOnHoldProvider = Provider<bool>((ref) =>
    ref.watch(healthScreenProvider).asData?.value.needsReview ?? false);

class HealthScreenRepository {
  HealthScreenRepository(this._training);

  final TrainingRepository _training;

  /// [injuryAreas] only count while the injury answer is "yes".
  /// `flagged` means "the automatic plan waits for the coach" ([HealthScreen.holds])
  /// — what the coach's lists (UserModel.healthNeedsReview) and the server
  /// (onHealthScreenChanged) read; an injury the app knows is not one.
  ///
  /// [previous] — the answers before this save: an injury in them and not in
  /// these has healed, and is written to `healed` (its movements come back
  /// at 70 % for two weeks). One healed earlier is kept until then.
  Future<void> saveAnswers(
    String uid,
    Map<String, bool> answers, {
    List<String> injuryAreas = const [],
    List<String> painMovements = const [],
    HealthScreen? previous,
    String? assessed,
    String note = '',
  }) {
    final areas = (answers['injury'] ?? false) ? injuryAreas : const <String>[];
    final moves =
        (answers['injury'] ?? false) ? painMovements : const <String>[];
    final after = HealthScreen(
      answers: answers,
      at: null,
      clearedAt: null,
      clearedBy: '',
      injuryAreas: areas,
      painMovements: moves,
    );
    final healed = _healed(previous, after, assessed: assessed, note: note);
    // A healed injury nobody assessed: the coach is asked to look.
    final unassessed = healed != null &&
        (healed['healed'] as Map)['assessed'] != 'yes';
    return _training.updateUserDoc(uid, {
      'healthScreen': {
        'answers': answers,
        'injuryAreas': areas,
        'painMovements': moves,
        'flagged': after.holds,
        // The plan goes on, the coach looks in parallel (lookWanted) — what
        // the coach's lists (UserModel.healthLookWanted) and the server read.
        'reviewWanted': after.lookWanted || unassessed,
        'at': FieldValue.serverTimestamp(),
        ...?healed,
      },
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Map<String, dynamic>? _healed(
    HealthScreen? before,
    HealthScreen after, {
    String? assessed,
    String note = '',
  }) {
    if (before == null) return null;
    String key(String id) => injuryById(id)?.id ?? id;
    final now = {for (final a in after.knownInjuryAreas) key(a)};
    final healedNow = [
      for (final a in before.knownInjuryAreas)
        if (!now.contains(key(a))) key(a),
    ];
    if (healedNow.isNotEmpty) {
      return {
        'healed': {
          'injuries': healedNow,
          'at': FieldValue.serverTimestamp(),
          // Not asked = not assessed: the return waits for a look.
          'assessed': assessed ?? 'unsure',
          if (note.trim().isNotEmpty) 'note': note.trim(),
        },
      };
    }
    // Healed earlier and still coming back: keep it, with its own date.
    final still = [
      for (final a in before.returningInjuries())
        if (!now.contains(key(a))) key(a),
    ];
    final at = before.healedAt;
    if (still.isEmpty || at == null) return null;
    return {
      'healed': {
        'injuries': still,
        'at': Timestamp.fromDate(at),
        'assessed': ?before.healedAssessed,
        if (before.healedNote.isNotEmpty) 'note': before.healedNote,
      },
    };
  }

  /// «طابت»: every injury the plan was training around has healed — the
  /// injury answer goes to "no", the other answers stay as they are.
  /// [assessed]: did a specialist assess it ('yes' | 'no' | 'unsure');
  /// [note]: their instructions as the player tells them.
  Future<void> markHealed(
    String uid,
    HealthScreen current, {
    required String assessed,
    String note = '',
  }) =>
      saveAnswers(
        uid,
        {...current.answers, 'injury': false},
        previous: current,
        assessed: assessed,
        note: note,
      );

  /// The coach enters the specialist's instructions for the return
  /// (return_guide.dart). Staff only (firestore.rules: healthClearance is
  /// not self-editable). Does not touch the clearance itself.
  Future<void> setReturnGuide(
    String playerUid,
    ReturnGuide guide, {
    required String byName,
  }) =>
      _training.updateUserDoc(playerUid, {
        'healthClearance.returnGuide': guide.toJson(),
        'healthClearance.returnGuideAt': FieldValue.serverTimestamp(),
        'healthClearance.returnGuideBy': byName,
      });

  /// The coach has looked at the answers and the automatic plan may run.
  Future<void> clear(
    String playerUid, {
    required String byUid,
    required String byName,
  }) =>
      _training.updateUserDoc(playerUid, {
        'healthClearance': {
          'at': FieldValue.serverTimestamp(),
          'byUid': byUid,
          'byName': byName,
        },
      });
}

final healthScreenRepositoryProvider =
    Provider<HealthScreenRepository>(
        (ref) => HealthScreenRepository(ref.watch(trainingRepositoryProvider)));
