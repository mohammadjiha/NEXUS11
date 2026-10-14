import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../models/injury_catalog.dart';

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

/// How long a healed injury's movements come back lighter (70 %).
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
  });

  /// Question ids, in the order they are asked.
  static const questions = ['heart', 'symptoms', 'injury', 'meds', 'other'];

  /// The questions a "yes" to which needs a PERSON — heart, chest pain or
  /// dizziness, regular medication, another condition. The app does not
  /// decide around these: the automatic plan waits for the coach.
  static const medicalQuestions = ['heart', 'symptoms', 'meds', 'other'];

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
  /// movements are in the plan again, at 70 % of the last weight.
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
  bool get holds =>
      medicalQuestions.any((q) => (answers[q] ?? false)) ||
      (injury &&
          (injuryAreas.isEmpty || injuryAreas.contains(kInjuryOtherArea)));

  /// The medical questions answered "yes".
  List<String> get medicalYes => [
        for (final q in medicalQuestions)
          if (answers[q] ?? false) q,
      ];

  /// Held ONLY because the injury has no area yet — every injury answer
  /// given before the area was asked. Picking the area lifts it; no coach
  /// needed.
  bool get holdsForAreaOnly =>
      injury && injuryAreas.isEmpty && medicalYes.isEmpty;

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
  static bool holdsFor(Map<String, bool> answers, List<String> areas) =>
      HealthScreen(
        answers: answers,
        at: null,
        clearedAt: null,
        clearedBy: '',
        injuryAreas: areas,
      ).holds;

  factory HealthScreen.fromUserDoc(Map<String, dynamic>? d) {
    if (d == null) return empty;
    final hs = d['healthScreen'];
    final hc = d['healthClearance'];
    final answers = <String, bool>{};
    final areas = <String>[];
    final healed = <String>[];
    DateTime? at;
    DateTime? healedAt;
    if (hs is Map) {
      final rawAreas = hs['injuryAreas'];
      if (rawAreas is List) areas.addAll(rawAreas.whereType<String>());
      final h = hs['healed'];
      if (h is Map) {
        final ids = h['injuries'];
        if (ids is List) healed.addAll(ids.whereType<String>());
        final t = h['at'];
        if (t is Timestamp) healedAt = t.toDate();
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
    }
    return HealthScreen(
      answers: answers,
      at: at,
      clearedAt: clearedAt,
      clearedBy: clearedBy,
      injuryAreas: areas,
      healedInjuries: healed,
      healedAt: healedAt,
    );
  }
}

/// What a current injury asks of the automatic plan (injury_catalog.dart):
/// the movements kept out, the muscles around it that train lighter, the
/// rehab exercise that opens their sessions — for as long as the injury
/// answer stays "yes". Used by the player's plan and the coach's view of it.
InjuryPlan injuryPlanOf(HealthScreen? h) =>
    InjuryPlan.of(h?.knownInjuryAreas ?? const <String>[]);

/// The injuries healed in the last two weeks: their movements, back at 70 %.
InjuryPlan returningPlanOf(HealthScreen? h) =>
    InjuryPlan.of(h?.returningInjuries() ?? const <String>[]);

Stream<HealthScreen> _watch(String uid) => FirebaseFirestore.instance
    .collection('users')
    .doc(uid)
    .snapshots()
    .map((s) => HealthScreen.fromUserDoc(s.data()))
    .handleError((Object _) {});

/// The signed-in player's screening.
final healthScreenProvider = StreamProvider<HealthScreen>((ref) {
  final uid = ref.watch(authStateProvider).asData?.value?.uid;
  if (uid == null) return Stream.value(HealthScreen.empty);
  return _watch(uid);
});

/// A player's screening, for their coach.
final playerHealthScreenProvider =
    StreamProvider.family<HealthScreen, String>((ref, uid) => _watch(uid));

/// The automatic plan is on hold for the signed-in player.
final autoPlanOnHoldProvider = Provider<bool>((ref) =>
    ref.watch(healthScreenProvider).asData?.value.needsReview ?? false);

class HealthScreenRepository {
  const HealthScreenRepository();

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
    HealthScreen? previous,
  }) {
    final areas = (answers['injury'] ?? false) ? injuryAreas : const <String>[];
    final after = HealthScreen(
      answers: answers,
      at: null,
      clearedAt: null,
      clearedBy: '',
      injuryAreas: areas,
    );
    return FirebaseFirestore.instance.collection('users').doc(uid).update({
      'healthScreen': {
        'answers': answers,
        'injuryAreas': areas,
        'flagged': after.holds,
        'at': FieldValue.serverTimestamp(),
        ...?_healed(previous, after),
      },
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Map<String, dynamic>? _healed(HealthScreen? before, HealthScreen after) {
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
      'healed': {'injuries': still, 'at': Timestamp.fromDate(at)},
    };
  }

  /// «طابت»: every injury the plan was training around has healed — the
  /// injury answer goes to "no", the other answers stay as they are.
  Future<void> markHealed(String uid, HealthScreen current) => saveAnswers(
        uid,
        {...current.answers, 'injury': false},
        previous: current,
      );

  /// The coach has looked at the answers and the automatic plan may run.
  Future<void> clear(
    String playerUid, {
    required String byUid,
    required String byName,
  }) =>
      FirebaseFirestore.instance.collection('users').doc(playerUid).update({
        'healthClearance': {
          'at': FieldValue.serverTimestamp(),
          'byUid': byUid,
          'byName': byName,
        },
      });
}

final healthScreenRepositoryProvider =
    Provider<HealthScreenRepository>((_) => const HealthScreenRepository());
