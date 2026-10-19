import '../models/machine_models.dart';

/// NEXUS Scan — how a scanned machine meets the exercise of the moment.
/// Pure Dart; see test/unit/utils/machines_test.dart.

enum MachineFit {
  /// Today's exercise is done on it: use it as it is.
  fits,

  /// Not today's exercise, but one of its coach-approved alternatives is.
  alternative,

  /// Neither: the plan is not changed — the approved alternatives are shown.
  no,
}

/// Whether [m] fits [exercise], and with which exercise. [approved] — the
/// alternatives the coach allowed for it, in order (the plan's own first,
/// then the gym's, then the reviewed library's). An unusable machine fits
/// nothing.
({MachineFit fit, String? exercise}) machineFit(
  GymMachine m,
  String exercise, {
  List<String> approved = const [],
}) {
  if (!m.usable) return (fit: MachineFit.no, exercise: null);
  if (m.has(exercise)) return (fit: MachineFit.fits, exercise: exercise);
  for (final a in approved) {
    if (m.has(a)) return (fit: MachineFit.alternative, exercise: a);
  }
  return (fit: MachineFit.no, exercise: null);
}

/// Other machines to go to when [m] is busy or down: usable ones of the
/// same type first, then any usable one sharing an exercise with it.
List<GymMachine> otherMachinesFor(GymMachine m, List<GymMachine> all) {
  final same = [
    for (final x in all)
      if (x.id != m.id && x.usable && x.typeId == m.typeId) x,
  ];
  final sharing = [
    for (final x in all)
      if (x.id != m.id &&
          x.usable &&
          x.typeId != m.typeId &&
          m.exercises.any(x.has))
        x,
  ];
  return [...same, ...sharing];
}

/// Usable machines of the gym an exercise can be done on.
List<GymMachine> machinesFor(String exercise, List<GymMachine> all) => [
      for (final x in all)
        if (x.usable && x.has(exercise)) x,
    ];

/// The machines of [all] matching [query] — name, short code, place or
/// type name ([typeName]), case-insensitive.
List<GymMachine> searchMachines(
  List<GymMachine> all,
  String query, {
  String Function(String typeId)? typeName,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return all;
  return [
    for (final m in all)
      if (m.name.toLowerCase().contains(q) ||
          m.code.toLowerCase().contains(q) ||
          m.location.toLowerCase().contains(q) ||
          (typeName?.call(m.typeId).toLowerCase().contains(q) ?? false))
        m,
  ];
}

/// For comparing with the last time: the machine the same exercise was
/// done on before. [log] — earlier sessions' exercise entries, newest
/// first, each {name, machineId?, sets}. Returns the newest entry for
/// [exercise] and whether it was on [machineId].
({Map<String, dynamic>? entry, bool sameMachine}) lastOnMachine(
  Iterable<Map<String, dynamic>> log,
  String exercise,
  String machineId,
) {
  Map<String, dynamic>? newest;
  for (final e in log) {
    if (e['name'] != exercise) continue;
    if (e['machineId'] == machineId) return (entry: e, sameMachine: true);
    newest ??= e;
  }
  return (entry: newest, sameMachine: false);
}

/// Equipment a machine stands for — the exercises that need a machine on
/// the floor (free weights and bodyweight don't).
const _machineEquipment = {'machine', 'cable', 'smith machine'};

/// One exercise of a plan the gym can't do right now.
class MachineGap {
  const MachineGap({
    required this.index,
    required this.exercise,
    required this.types,
    required this.down,
    this.suggestion,
  });

  /// Its place in the plan.
  final int index;
  final String exercise;

  /// The machine types it needs.
  final List<String> types;

  /// The gym has such a machine, but none is usable (maintenance / out).
  final bool down;

  /// An alternative the gym CAN do: the plan's own allowed ones first, then
  /// the gym coach's.
  final String? suggestion;
}

/// The machine types [exercise] needs: the coach's choice ([required]),
/// else the library types whose exercises it is, when it is done on a
/// machine at all.
List<String> machineTypesNeeded(
  String exercise,
  List<MachineType> types, {
  String? required,
}) {
  if (required != null && required.isNotEmpty) return [required];
  return [
    for (final t in types)
      if (_machineEquipment.contains(t.equipment) && t.suits(exercise)) t.id,
  ];
}

/// Before a plan is saved: which of its exercises ([plan], as
/// (name, required machine type, allowed alternatives)) the gym can't do
/// with the machines it registered. A gym with no machines on NEXUS Scan is
/// never second-guessed — it returns nothing.
List<MachineGap> planMachineGaps(
  List<({String name, String? machineType, List<String> alternatives})> plan,
  List<GymMachine> machines,
  List<MachineType> types, {
  Map<String, List<String>> gymAlternatives = const {},
}) {
  if (machines.isEmpty) return const [];
  bool doable(String name, String? required) {
    if (machinesFor(name, machines).isNotEmpty) return true;
    final need = machineTypesNeeded(name, types, required: required);
    if (need.isEmpty) return true; // free weights, bodyweight
    return machines.any((m) => m.usable && need.contains(m.typeId));
  }

  final out = <MachineGap>[];
  for (final (i, e) in plan.indexed) {
    if (doable(e.name, e.machineType)) continue;
    final need = machineTypesNeeded(e.name, types, required: e.machineType);
    String? suggestion;
    for (final a in [
      ...e.alternatives,
      ...?gymAlternatives[e.name.toLowerCase()],
    ]) {
      if (doable(a, null)) {
        suggestion = a;
        break;
      }
    }
    out.add(MachineGap(
      index: i,
      exercise: e.name,
      types: need,
      down: machines.any((m) => need.contains(m.typeId)),
      suggestion: suggestion,
    ));
  }
  return out;
}
