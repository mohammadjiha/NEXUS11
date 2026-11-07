import 'package:cloud_firestore/cloud_firestore.dart';

import 'routine_model.dart';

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
  List<String> get trainingDays => days.keys.toList()..sort(sortDays);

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

  /// Orders weekday keys SAT..FRI; an unknown key sorts last.
  static int sortDays(String a, String b) {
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

  /// Reads appData/plan_prefs; missing means the defaults.
  factory PlanPrefs.fromMap(Map<String, dynamic>? data) {
    if (data == null) return const PlanPrefs();
    return PlanPrefs(
      source: (data['source'] as String?) ?? 'self',
      chosen: (data['chosen'] as bool?) ?? false,
      lockedByCoach: (data['lockedByCoach'] as bool?) ?? false,
      templateId: data['templateId'] as String?,
      templateName: data['templateName'] as String?,
    );
  }
}
