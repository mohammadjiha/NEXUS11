import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  const CoachWorkoutTemplate({
    required this.id,
    required this.name,
    required this.coachId,
    required this.gymId,
    required this.days,
    this.createdAt,
    this.updatedAt,
  });

  bool get isEmpty => days.isEmpty;
  List<String> get trainingDays => days.keys.toList()..sort(_sortDays);

  static int _sortDays(String a, String b) {
    const order = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    return order.indexOf(a).compareTo(order.indexOf(b));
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

final coachWorkoutTemplatesProvider =
    StreamProvider.autoDispose<List<CoachWorkoutTemplate>>((ref) {
      final authUser = ref.watch(authStateProvider).asData?.value;
      final userModel = ref.watch(currentUserModelProvider).asData?.value;
      final gymId = userModel?.gymId;
      if (authUser == null || gymId == null || gymId.isEmpty) {
        return Stream.value(const <CoachWorkoutTemplate>[]);
      }
      return FirebaseFirestore.instance
          .collection('coachWorkoutTemplates')
          .where('gymId', isEqualTo: gymId)
          .where('coachId', isEqualTo: authUser.uid)
          .snapshots()
          .map((snap) {
            final templates = snap.docs
                .map(CoachWorkoutTemplate.fromDoc)
                .toList();
            templates.sort((a, b) {
              final ad =
                  a.updatedAt ??
                  a.createdAt ??
                  DateTime.fromMillisecondsSinceEpoch(0);
              final bd =
                  b.updatedAt ??
                  b.createdAt ??
                  DateTime.fromMillisecondsSinceEpoch(0);
              return bd.compareTo(ad);
            });
            return templates;
          });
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
    final tSnap = await _templates.doc(templateId).get();
    final ids = (tSnap.data()?['assignedPlayerIds'] as List?)?.cast<String>() ??
        const <String>[];
    for (final playerId in ids) {
      try {
        final prefs = await _fs
            .collection('users')
            .doc(playerId)
            .collection('appData')
            .doc('plan_prefs')
            .get();
        if ((prefs.data()?['templateId'] as String?) != templateId) continue;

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

    String splitForDays(int days) {
      if (days <= 3) return 'full_body';
      if (days == 4) return 'upper_lower';
      return 'bro_split';
    }

    final selectedPlayerIds = playerIds.toSet().toList();
    final trainingDays = template.trainingDays;
    final setupData = {
      'daysPerWeek': trainingDays.length,
      'splitType': splitForDays(trainingDays.length),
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
