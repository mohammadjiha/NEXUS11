import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../auth/data/auth_repository.dart';
import '../models/routine_model.dart';
import 'routines_provider.dart';

/// A coach-authored weekly plan: per-weekday routines the coach assigned to a
/// player. It recurs weekly and stays until the coach updates it.
class CoachPlan {
  final Map<String, RoutineModel> days; // 'MON'.. -> routine
  final String? coachId;

  const CoachPlan({this.days = const {}, this.coachId});

  bool get isEmpty => days.isEmpty;
  bool get isNotEmpty => days.isNotEmpty;
  RoutineModel? routineFor(String dayName) => days[dayName];

  static CoachPlan fromDoc(Map<String, dynamic>? data) {
    if (data == null) return const CoachPlan();
    final out = <String, RoutineModel>{};
    final rawDays = data['days'];
    if (rawDays is Map<String, dynamic>) {
      rawDays.forEach((day, value) {
        if (value is Map<String, dynamic>) {
          out[day] = RoutineModel.fromJson(value);
        }
      });
    }
    return CoachPlan(days: out, coachId: data['coachId'] as String?);
  }
}

class CoachWorkoutTemplate {
  final String id;
  final String name;
  final String coachId;
  final String gymId;
  final Map<String, RoutineModel> days;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Which gyms may see this template. `['*']` means every gym.
  ///
  /// A coach's own template has an EMPTY list — it is found by coachId, the
  /// way it always was, and nothing about that query changed. The list exists
  /// for templates written by staff above the gym, who need to hand the same
  /// program to one gym or to all of them without becoming a coach in each.
  ///
  /// Empty on every template written before this field existed, which is why
  /// the own-templates query still stands on its own rather than being folded
  /// into a single query over this list: no migration, and a coach's view of
  /// their own work cannot be changed by a field they never set.
  final List<String> visibleToGyms;

  /// The role that created this template — 'super_admin' for one written from
  /// the admin panel, empty for a coach's own.
  ///
  /// Read-only is a UI decision, not a storage one: the rules below are what
  /// actually stop a coach writing to a template that is not theirs. This
  /// field is how the app knows to offer "copy to my templates" instead of an
  /// edit button that would fail.
  final String createdByRole;

  const CoachWorkoutTemplate({
    required this.id,
    required this.name,
    required this.coachId,
    required this.gymId,
    required this.days,
    this.createdAt,
    this.updatedAt,
    this.visibleToGyms = const [],
    this.createdByRole = '',
  });

  bool get isEmpty => days.isEmpty;

  /// Whether this template came from above the gym rather than from a coach.
  bool get isFromStaff => createdByRole.isNotEmpty;

  /// Whether [uid] may edit this template directly.
  ///
  /// Mirrors the Firestore rule. Asking here first means the app never offers
  /// a control whose write the server is going to refuse.
  bool canEdit(String? uid) => !isFromStaff && uid != null && coachId == uid;

  /// The slot keys holding a workout, in pool order.
  ///
  /// Still called trainingDays because that is the field name it is written
  /// to in split_setup, but it no longer names days the player trains on —
  /// see [slotOrder].
  List<String> get trainingDays => days.keys.toList()..sort(_sortDays);

  /// Weekday keys are STORAGE SLOTS, not a schedule.
  ///
  /// The week is a pool now: the player picks any untrained workout on any
  /// day, and weekPoolProvider ignores these keys entirely. They survive as
  /// map keys because every stored template and every assigned player's
  /// coach_plan is already keyed this way, and rewriting that shape would
  /// mean migrating documents to gain nothing the pool can use.
  ///
  /// Saturday first, to match weekPoolProvider. This list used to start on
  /// Monday, so the coach saw their workouts in one order and the player saw
  /// them in another — the same template, ordered two different ways.
  ///
  /// Seven slots is also the real cap: one workout a day, seven days.
  static const slotOrder = ['SAT', 'SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI'];

  /// The first slot with no workout in it, or null when all seven are full.
  String? get nextFreeSlot {
    for (final s in slotOrder) {
      if (!days.containsKey(s)) return s;
    }
    return null;
  }

  static int _sortDays(String a, String b) {
    // An unrecognised key sorts last rather than first: indexOf returns -1,
    // which would otherwise put a corrupt key ahead of every real workout.
    final ia = slotOrder.indexOf(a);
    final ib = slotOrder.indexOf(b);
    return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
  }

  static CoachWorkoutTemplate fromDoc(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    final out = <String, RoutineModel>{};
    final rawDays = data['days'];
    if (rawDays is Map<String, dynamic>) {
      rawDays.forEach((day, value) {
        if (value is Map<String, dynamic>) {
          out[day] = RoutineModel.fromJson(value);
        }
      });
    }
    DateTime? parseDate(dynamic value) {
      if (value is Timestamp) return value.toDate();
      if (value is String) return DateTime.tryParse(value);
      return null;
    }

    return CoachWorkoutTemplate(
      id: doc.id,
      name: data['name'] as String? ?? 'Workout template',
      coachId: data['coachId'] as String? ?? '',
      gymId: data['gymId'] as String? ?? '',
      days: out,
      createdAt: parseDate(data['createdAt']),
      updatedAt: parseDate(data['updatedAt']),
      visibleToGyms:
          (data['visibleToGyms'] as List?)?.cast<String>() ?? const [],
      createdByRole: data['createdByRole'] as String? ?? '',
    );
  }
}

/// The player's own coach plan (real-time).
final coachPlanProvider = StreamProvider<CoachPlan>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(const CoachPlan());
  return FirebaseFirestore.instance
      .collection('users')
      .doc(user.uid)
      .collection('appData')
      .doc('coach_plan')
      .snapshots()
      .map((d) => CoachPlan.fromDoc(d.data()));
});

/// The coach plan the player actually SEES: the coach's own days with the
/// player's saved edits laid over the top.
///
/// WHY THIS EXISTS
/// ───────────────
/// Every edit in the app — trim the sets, drop the intensity, swap an exercise
/// — is written to `users/{uid}/appData/modified_routines`, keyed by routine
/// id. That overlay was applied in exactly one place, generatedRoutinesProvider,
/// which builds the player's OWN plan.
///
/// The coach plan never passed through it. So a player following their coach
/// could open the editor, change something, watch it save successfully, and
/// find the card unchanged — the write landed in Firestore and nothing on any
/// screen ever read it back.
///
/// THE COACH'S DOCUMENT IS NOT TOUCHED. `appData/coach_plan` stays exactly as
/// the coach wrote it; this composes a view on top of it. And the ids cannot
/// collide with the self plan's `gen_*` ids, so an edit made on one plan can
/// never leak onto the other.
///
/// A coach who does not want their plan edited already has the switch:
/// `lockedByCoach` hides the pencil entirely.
final effectiveCoachPlanProvider = Provider<CoachPlan>((ref) {
  final plan = ref.watch(coachPlanProvider).asData?.value ?? const CoachPlan();
  final mods = ref.watch(routineModificationsProvider).value ?? const {};
  if (plan.days.isEmpty || mods.isEmpty) return plan;

  final merged = <String, RoutineModel>{};
  plan.days.forEach((day, routine) {
    merged[day] = mods[routine.id] ?? routine;
  });

  // coachId carried through: the banner uses it to notify the right coach.
  return CoachPlan(days: merged, coachId: plan.coachId);
});

/// A specific player's coach plan — used by the coach while authoring it.
final playerCoachPlanProvider = StreamProvider.family<CoachPlan, String>((
  ref,
  playerId,
) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(playerId)
      .collection('appData')
      .doc('coach_plan')
      .snapshots()
      .map((d) => CoachPlan.fromDoc(d.data()));
});

/// Which plan the player follows: 'coach' or 'self'. [chosen] is false until the
/// player makes their first selection (drives the first-time selector).
class PlanPrefs {
  final String source; // 'coach' | 'self'
  final bool chosen;
  final bool lockedByCoach;
  final String? templateId;
  final String? templateName;

  const PlanPrefs({
    this.source = 'self',
    this.chosen = false,
    this.lockedByCoach = false,
    this.templateId,
    this.templateName,
  });

  bool get isCoach => source == 'coach';
}

final planSourceProvider = StreamProvider<PlanPrefs>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(const PlanPrefs());
  return FirebaseFirestore.instance
      .collection('users')
      .doc(user.uid)
      .collection('appData')
      .doc('plan_prefs')
      .snapshots()
      .map((d) {
        final data = d.data();
        if (data == null) return const PlanPrefs();
        return PlanPrefs(
          source: (data['source'] as String?) ?? 'self',
          chosen: (data['chosen'] as bool?) ?? false,
          lockedByCoach: (data['lockedByCoach'] as bool?) ?? false,
          templateId: data['templateId'] as String?,
          templateName: data['templateName'] as String?,
        );
      });
});

/// A specific player's plan-source preference — used by the coach (e.g. on
/// the Monitor screen) so it reflects whichever plan the player actually
/// follows (coach vs self), instead of assuming the coach plan is active.
final playerPlanSourceProvider = StreamProvider.family<PlanPrefs, String>((
  ref,
  playerId,
) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(playerId)
      .collection('appData')
      .doc('plan_prefs')
      .snapshots()
      .map((d) {
        final data = d.data();
        if (data == null) return const PlanPrefs();
        return PlanPrefs(
          source: (data['source'] as String?) ?? 'self',
          chosen: (data['chosen'] as bool?) ?? false,
          lockedByCoach: (data['lockedByCoach'] as bool?) ?? false,
          templateId: data['templateId'] as String?,
          templateName: data['templateName'] as String?,
        );
      });
});

/// The signed-in coach's own templates. Unchanged from before sharing
/// existed, deliberately — see the note in [coachWorkoutTemplatesProvider].
final _ownTemplatesProvider =
    StreamProvider.autoDispose<List<CoachWorkoutTemplate>>((ref) {
  final authUser = ref.watch(authStateProvider).asData?.value;
  final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
  if (authUser == null || gymId == null || gymId.isEmpty) {
    return Stream.value(const <CoachWorkoutTemplate>[]);
  }
  return FirebaseFirestore.instance
      .collection('coachWorkoutTemplates')
      .where('gymId', isEqualTo: gymId)
      .where('coachId', isEqualTo: authUser.uid)
      .snapshots()
      .map((s) => s.docs.map(CoachWorkoutTemplate.fromDoc).toList());
});

/// Templates shared with this coach's gym, or with every gym.
///
/// Separate so that a failure here — a missing composite index, or rules that
/// have not been deployed yet — surfaces as an error on THIS provider and
/// leaves the coach's own templates showing.
final _sharedTemplatesProvider =
    StreamProvider.autoDispose<List<CoachWorkoutTemplate>>((ref) {
  final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
  if (gymId == null || gymId.isEmpty) {
    return Stream.value(const <CoachWorkoutTemplate>[]);
  }
  return FirebaseFirestore.instance
      .collection('coachWorkoutTemplates')
      .where('visibleToGyms', arrayContainsAny: [gymId, '*'])
      .snapshots()
      .map((s) => s.docs.map(CoachWorkoutTemplate.fromDoc).toList());
});

final coachWorkoutTemplatesProvider =
    StreamProvider.autoDispose<List<CoachWorkoutTemplate>>((ref) {
      final authUser = ref.watch(authStateProvider).asData?.value;
      final userModel = ref.watch(currentUserModelProvider).asData?.value;
      final gymId = userModel?.gymId;
      if (authUser == null || gymId == null || gymId.isEmpty) {
        return Stream.value(const <CoachWorkoutTemplate>[]);
      }
      // TWO QUERIES, NOT ONE
      // ────────────────────
      // A coach's own templates are found by coachId, exactly as before.
      // Templates handed down from the admin panel are found by the gyms they
      // were shared with. Firestore cannot express "mine OR shared with my
      // gym" as one indexed query across different fields — and more to the
      // point it should not: leaving the own-templates query untouched means
      // a coach's view of their own work cannot be broken by a field that
      // only the second query reads. Templates written before sharing existed
      // carry no visibleToGyms and simply never match the second.
      //
      // '*' is the every-gym marker, so arrayContainsAny covers a gym-specific
      // share and a global one in the same pass.
      //
      // Combined by watching the two as separate providers rather than
      // merging streams by hand: Riverpod already caches, re-emits and
      // disposes them, and an error in one arrives as an AsyncError on that
      // one alone — which is what keeps a failing shared query (a missing
      // index, or rules not yet deployed) from blanking the coach's own list.
      final mine = ref.watch(_ownTemplatesProvider).asData?.value ?? const [];
      final shared = ref.watch(_sharedTemplatesProvider).asData?.value ?? const [];

      // By id, so a template that matches both queries appears once.
      final byId = <String, CoachWorkoutTemplate>{};
      for (final t in [...mine, ...shared]) {
        byId.putIfAbsent(t.id, () => t);
      }
      final templates = byId.values.toList();
      templates.sort((x, y) {
        // Staff templates first — they are the program the gym is meant to be
        // running, and burying them under a coach's drafts is how a
        // handed-down plan goes unused.
        if (x.isFromStaff != y.isFromStaff) return x.isFromStaff ? -1 : 1;
        final xd =
            x.updatedAt ?? x.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final yd =
            y.updatedAt ?? y.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return yd.compareTo(xd);
      });
      return Stream.value(templates);
    });

/// Reads/writes the coach plan + the player's plan-source preference.
class CoachPlanRepository {
  final FirebaseFirestore _fs;
  CoachPlanRepository([FirebaseFirestore? fs])
    : _fs = fs ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _coachPlanDoc(String playerId) => _fs
      .collection('users')
      .doc(playerId)
      .collection('appData')
      .doc('coach_plan');

  CollectionReference<Map<String, dynamic>> get _templates =>
      _fs.collection('coachWorkoutTemplates');

  /// Coach permanently deletes one of their saved workout templates. Players
  /// who already received it are unaffected — the push copied a snapshot into
  /// their own plan, it doesn't reference the template.
  Future<void> deleteTemplate(String templateId) async {
    await _templates.doc(templateId).delete();
  }

  /// Coach starts a template from scratch, from "قوالبي".
  ///
  /// Created together with its first workout, never empty: the create rule
  /// refuses a template with no days, and a nameless shell in the list would
  /// only be something to send to players by mistake. More workouts are added
  /// afterwards from the template editor. Returns the new template's id.
  Future<String> createTemplate({
    required String name,
    required String gymId,
    required String coachId,
    required String dayName,
    required RoutineModel firstRoutine,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Template name is required');
    }
    final ref = await _templates.add({
      'name': cleanName,
      'gymId': gymId,
      'coachId': coachId,
      'days': {dayName: firstRoutine.toJson()},
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  /// Saves a copy of another template as the coach's own. [days] are the
  /// copied days, already as JSON.
  Future<String> copyTemplate({
    required String name,
    required String coachId,
    required String gymId,
    required Map<String, Map<String, dynamic>> days,
  }) async {
    final ref = await _templates.add({
      'name': name,
      'coachId': coachId,
      'gymId': gymId,
      'days': days,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  /// Coach renames a saved workout template.
  Future<void> renameTemplate({
    required String templateId,
    required String newName,
  }) async {
    final cleanName = newName.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Template name is required');
    }
    await _templates.doc(templateId).update({
      'name': cleanName,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Coach edits one weekday of a saved template AND propagates the change to
  /// every player currently assigned that template. A player who has since been
  /// moved to a different template is skipped (checked via their plan_prefs),
  /// so we never clobber someone else's active plan.
  Future<void> updateTemplateDay({
    required String templateId,
    required String dayName,
    required RoutineModel routine,
  }) async {
    final tRef = _templates.doc(templateId);

    // 1. Update the template's own day.
    await tRef.set({
      'days': {dayName: routine.toJson()},
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // 2. Propagate to each assigned player still following THIS template.
    await _propagateDaysToAssignedPlayers(
        templateId, {dayName: routine.toJson()});
  }

  /// Coach removes a whole workout from a saved template.
  ///
  /// WHY THIS CANNOT REUSE updateTemplateDay
  /// ───────────────────────────────────────
  /// That one writes with set(merge: true), which can add and overwrite but
  /// never remove: passing it a days map without the deleted key leaves the
  /// key exactly where it was. Deleting needs FieldValue.delete() on the
  /// dotted path, which is a different write, so it needs a different method.
  /// Without one, a delete button would look like it worked, the coach would
  /// see the workout gone from their template, and every assigned player
  /// would keep training it forever.
  ///
  /// Refuses to remove the last workout. An empty template cannot be pushed
  /// (pushTemplateToPlayers throws on isEmpty), and emptying one that players
  /// are already assigned to would leave them locked onto a plan with nothing
  /// in it. Deleting the template itself is the way to do that, and it
  /// already exists.
  Future<void> removeTemplateDay({
    required String templateId,
    required String dayName,
  }) async {
    final tRef = _templates.doc(templateId);
    final before = await tRef.get();
    final days = (before.data()?['days'] as Map<String, dynamic>?) ?? const {};
    if (!days.containsKey(dayName)) return; // already gone — nothing to do
    if (days.length <= 1) {
      throw StateError('last-day');
    }

    await tRef.update({
      'days.$dayName': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    final remaining = days.keys.where((k) => k != dayName).toList()
      ..sort(CoachWorkoutTemplate._sortDays);

    for (final playerId in await _assignedPlayersStillOn(templateId)) {
      try {
        await _fs
            .collection('users')
            .doc(playerId)
            .collection('appData')
            .doc('coach_plan')
            .update({
          'days.$dayName': FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        await _syncPoolSize(playerId, remaining);
      } catch (_) {
        // Best-effort per player — one failure must not abort the rest.
      }
    }
  }

  /// How many players a change to [templateId] would actually reach.
  ///
  /// Shown in the delete confirmation. assignedPlayerIds on its own would
  /// overstate it — it never forgets anyone — so this counts the same way the
  /// write does, and the number the coach is warned about is the number of
  /// plans that change.
  Future<int> assignedPlayerCount(String templateId) async =>
      (await _assignedPlayersStillOn(templateId)).length;

  /// The players assigned [templateId] who are still actually on it.
  ///
  /// assignedPlayerIds is a record of who it was ever pushed to; a player
  /// later moved to another template is still listed there. plan_prefs is
  /// what says which template they follow NOW, so it is what decides whether
  /// a write is theirs to receive — otherwise editing an old template would
  /// reach into somebody else's active plan.
  Future<List<String>> _assignedPlayersStillOn(String templateId) async {
    final tSnap = await _templates.doc(templateId).get();
    final ids = (tSnap.data()?['assignedPlayerIds'] as List?)?.cast<String>() ??
        const <String>[];
    final out = <String>[];
    for (final playerId in ids) {
      try {
        final prefs = await _fs
            .collection('users')
            .doc(playerId)
            .collection('appData')
            .doc('plan_prefs')
            .get();
        if ((prefs.data()?['templateId'] as String?) == templateId) {
          out.add(playerId);
        }
      } catch (e, st) {
        reportSilentError(e, st, 'workout.coachPlan.playersOnTemplate');
      }
    }
    return out;
  }

  /// Keeps an assigned player's split_setup in step with how many workouts
  /// the template now holds.
  ///
  /// daysPerWeek used to be written once, when the template was pushed, and
  /// never again. So a coach adding a fifth workout left every assigned
  /// player on daysPerWeek: 4 — and the scheduled nudge reads that field to
  /// work out how many sessions are left in the week. The player would be
  /// told they had finished with one workout still in the pool.
  ///
  /// Deep-merges rather than replacing setupData, because planStartDate and
  /// the rest of it belong to the player, not to the template.
  Future<void> _syncPoolSize(String playerId, List<String> slots) async {
    await _fs
        .collection('users')
        .doc(playerId)
        .collection('appData')
        .doc('split_setup')
        .set({
      'setupData': {
        'daysPerWeek': slots.length,
        'splitType': splitTypeForDays(slots.length),
        'trainingDays': slots,
      },
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Shared by the push path and the pool-size sync so the two cannot drift
  /// into disagreeing about what a 4-workout week is called.
  static String splitTypeForDays(int days) {
    if (days <= 3) return 'full_body';
    if (days == 4) return 'upper_lower';
    return 'bro_split';
  }

  /// Pushes [daysJson] into the coach_plan of every player still assigned
  /// [templateId] (players moved to another template are skipped). Shared by
  /// updateTemplateDay() and saveTemplateFromPlan()'s in-place update.
  /// [replaceAllDays]: true when [daysJson] is the COMPLETE week (the player's
  /// days are replaced wholesale, clearing stale days); false when it's a
  /// single-day patch (deep-merge keeps the other days).
  Future<void> _propagateDaysToAssignedPlayers(
    String templateId,
    Map<String, dynamic> daysJson, {
    bool replaceAllDays = false,
  }) async {
    // Read the template AFTER the write that called us, so the slot list
    // below reflects the change being propagated — including a slot this
    // very call has just added.
    final tSnap = await _templates.doc(templateId).get();
    final slots =
        ((tSnap.data()?['days'] as Map<String, dynamic>?) ?? const {})
            .keys
            .toList()
          ..sort(CoachWorkoutTemplate._sortDays);

    for (final playerId in await _assignedPlayersStillOn(templateId)) {
      try {
        await _fs
            .collection('users')
            .doc(playerId)
            .collection('appData')
            .doc('coach_plan')
            .set(
          {
            'days': daysJson,
            'templateId': templateId,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          replaceAllDays
              ? SetOptions(
                  mergeFields: ['days', 'templateId', 'updatedAt'])
              : SetOptions(merge: true),
        );
        // Adding a workout changes the pool size, and the nudge counts down
        // against it. Editing an existing one leaves it unchanged, so this is
        // a no-op write in the common case rather than a wrong one.
        if (slots.isNotEmpty) await _syncPoolSize(playerId, slots);
      } catch (_) {
        // Best-effort per player — one failure must not abort the rest.
      }
    }
  }

  /// Coach saves/updates ONE weekday's routine in a player's coach plan.
  /// Deep-merges so other days are untouched.
  Future<void> setDayRoutine({
    required String playerId,
    required String dayName,
    required RoutineModel routine,
    String? coachId,
  }) async {
    final userRef = _fs.collection('users').doc(playerId);
    final batch = _fs.batch();

    batch.set(userRef.collection('appData').doc('coach_plan'), {
      'days': {dayName: routine.toJson()},
      'coachId': coachId,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // Assigning exercises means this player now HAS a coach plan → put them on
    // it and mark setup complete. Otherwise the player app keeps showing the
    // split-setup onboarding wizard every time they open the workout tab even
    // though the coach already built their plan. Lock state stays managed by
    // the coach's "allow player to edit" toggle, so we don't force it here.
    batch.set(userRef.collection('appData').doc('plan_prefs'), {
      'source': 'coach',
      'chosen': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    batch.set(userRef.collection('appData').doc('split_setup'), {
      'isComplete': true,
      'setByCoach': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await batch.commit();
  }

  Future<void> saveTemplateFromPlan({
    required String name,
    required String gymId,
    required String coachId,
    required CoachPlan plan,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Template name is required');
    }
    if (plan.isEmpty) {
      throw ArgumentError('Cannot save an empty workout template');
    }

    final daysJson = {
      for (final entry in plan.days.entries) entry.key: entry.value.toJson(),
    };

    // UPSERT by name: if this coach already has a template with the same name,
    // UPDATE it in place (and push the change to its assigned players) instead
    // of creating a duplicate. Re-saving the same template was previously
    // piling up copies in "My Templates" and sending the old one. Filtered
    // client-side over the coach's own templates so it reuses the existing
    // gymId+coachId index (no extra composite index needed).
    final owned = await _templates
        .where('gymId', isEqualTo: gymId)
        .where('coachId', isEqualTo: coachId)
        .get();
    QueryDocumentSnapshot<Map<String, dynamic>>? existing;
    for (final d in owned.docs) {
      if ((d.data()['name'] as String?)?.trim() == cleanName) {
        existing = d;
        break;
      }
    }

    if (existing != null) {
      // Full-week rewrite: replace 'days' wholesale (mergeFields) so days
      // removed from the plan disappear from the template too, then push the
      // complete week to every assigned player the same way.
      await existing.reference.set({
        'days': daysJson,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(mergeFields: ['days', 'updatedAt']));
      await _propagateDaysToAssignedPlayers(existing.id, daysJson,
          replaceAllDays: true);
    } else {
      await _templates.add({
        'name': cleanName,
        'gymId': gymId,
        'coachId': coachId,
        'days': daysJson,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<void> pushTemplateToPlayers({
    required CoachWorkoutTemplate template,
    required List<String> playerIds,
    required String coachId,
  }) async {
    if (template.isEmpty) {
      throw ArgumentError('Cannot push an empty workout template');
    }
    if (playerIds.isEmpty) {
      throw ArgumentError('Select at least one player');
    }

    final selectedPlayerIds = playerIds.toSet().toList();
    final trainingDays = template.trainingDays;
    final setupData = {
      'daysPerWeek': trainingDays.length,
      'splitType': splitTypeForDays(trainingDays.length),
      'trainingDays': trainingDays,
      'planStartDate': DateTime.now().toIso8601String(),
      'swappedDates': <String, String>{},
      'customDayMuscles': <String, List<String>>{},
    };

    final batch = _fs.batch();
    for (final playerId in selectedPlayerIds) {
      final userRef = _fs.collection('users').doc(playerId);
      // mergeFields (NOT merge:true): setupData is a MAP — deep-merging kept
      // stale keys of the player's previous schedule (old swappedDates /
      // customDayMuscles). Replace the field wholesale so the template's
      // schedule arrives clean.
      batch.set(userRef.collection('appData').doc('split_setup'), {
        'setupData': setupData,
        'isComplete': true,
        'setByCoach': true,
        'templateId': template.id,
        'templateName': template.name,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(mergeFields: [
        'setupData',
        'isComplete',
        'setByCoach',
        'templateId',
        'templateName',
        'updatedAt',
      ]));
      // mergeFields (NOT merge:true): 'days' must be REPLACED wholesale so the
      // player's plan becomes EXACTLY the template. merge:true deep-merged the
      // maps, so days from an older assignment that aren't in this template
      // (e.g. old MON/TUE/WED next to a THU/FRI/SAT template) stayed glued to
      // the plan — coach saw a mix of template + stale days instead of the
      // template he actually sent.
      batch.set(userRef.collection('appData').doc('coach_plan'), {
        'days': {
          for (final entry in template.days.entries)
            entry.key: entry.value.toJson(),
        },
        'coachId': coachId,
        'templateId': template.id,
        'templateName': template.name,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(mergeFields: [
        'days',
        'coachId',
        'templateId',
        'templateName',
        'updatedAt',
      ]));
      batch.set(userRef.collection('appData').doc('plan_prefs'), {
        'source': 'coach',
        'chosen': true,
        'lockedByCoach': true,
        'templateId': template.id,
        'templateName': template.name,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    // Record who received this template so later edits can propagate to them.
    batch.set(_templates.doc(template.id), {
      'assignedPlayerIds': FieldValue.arrayUnion(selectedPlayerIds),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await batch.commit();

    for (final playerId in selectedPlayerIds) {
      try {
        await _fs
            .collection('users')
            .doc(playerId)
            .collection('notifications')
            .add({
              'title': 'Coach workout plan',
              'body':
                  'Your coach assigned you a workout plan: ${template.name}',
              'type': 'workout_plan',
              'route': '/exercise_selection',
              'read': false,
              'senderId': coachId,
              'createdAt': FieldValue.serverTimestamp(),
            });
      } catch (_) {
        // The plan assignment is the important write; notification delivery is
        // best-effort so a rejected notification never rolls back the plan.
      }
    }
  }

  Future<void> setCoachPlanLock({
    required String playerId,
    required bool locked,
  }) async {
    await _fs
        .collection('users')
        .doc(playerId)
        .collection('appData')
        .doc('plan_prefs')
        .set({
          'source': 'coach',
          'chosen': true,
          'lockedByCoach': locked,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }

  /// Coach removes a single day from the player's coach plan.
  ///
  /// If that was the LAST day, the coach plan is now empty. Leaving the player
  /// locked (lockedByCoach=true) on an empty plan traps them — they can't train
  /// and can't build their own plan. So when the plan becomes empty we unlock
  /// the player and fall them back to their own plan. The coach can push a new
  /// plan later, which re-locks them.
  Future<void> removeDay({
    required String playerId,
    required String dayName,
  }) async {
    final doc = _coachPlanDoc(playerId);
    await doc.update({'days.$dayName': FieldValue.delete()});

    final snap = await doc.get();
    final days = (snap.data()?['days'] as Map<String, dynamic>?) ?? const {};
    if (days.isEmpty) {
      await _fs
          .collection('users')
          .doc(playerId)
          .collection('appData')
          .doc('plan_prefs')
          .set({
            'source': 'self',
            'lockedByCoach': false,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
    }
  }

  /// Player chooses which plan they follow ('coach' | 'self').
  Future<void> setPlanSource({
    required String uid,
    required String source,
  }) async {
    final prefsDoc = await _fs
        .collection('users')
        .doc(uid)
        .collection('appData')
        .doc('plan_prefs')
        .get();
    if (((prefsDoc.data()?['lockedByCoach'] as bool?) ?? false) &&
        source != 'coach') {
      throw StateError('Coach assigned plans are locked');
    }
    await _fs
        .collection('users')
        .doc(uid)
        .collection('appData')
        .doc('plan_prefs')
        .set({
          'source': source,
          'chosen': true,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }
}

final coachPlanRepositoryProvider = Provider<CoachPlanRepository>(
  (ref) => CoachPlanRepository(),
);
