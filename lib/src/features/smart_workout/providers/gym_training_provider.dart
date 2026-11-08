import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/report_error.dart';
import '../../auth/data/auth_repository.dart';
import '../../machines/models/default_machine_types.dart';
import '../../machines/models/machine_models.dart';
import '../data/training_repository.dart';
import 'exercise_prefs_provider.dart' show exerciseSlug;

// ─────────────────────────────────────────────────────────────────────────────
// The gym's own training facts, set by its owner or a coach.
//
// gyms/{gymId}/training/equipment: { absent: [ids…], custom: [{id, name,
//   exercises: [names]}], updatedAt, updatedBy }
//   «أجهزة النادي» — what the gym does NOT have. Nothing listed = everything
//   is there, so a gym that never opens the screen loses nothing. The plan
//   leaves out what needs a missing piece (TrainingProfile.gymAbsent).
//   An id is a library equipment word ('barbell'), a machine of the NEXUS
//   Scan library ('m:leg_press'), or a piece a coach added ('c:…', done for
//   the exercises they picked).
//
// gyms/{gymId}/exercise_alternatives/{slug}: { name, alternatives: [names],
//   updatedAt, updatedBy }
//   «بدائل النادي» — for an exercise, what a coach of this gym says to do
//   instead (the same movement on what the floor has). Offered first when a
//   player swaps it (ExerciseSwapSheet).
//
// Members read both; staff of the gym write them (firestore.rules).
// ─────────────────────────────────────────────────────────────────────────────

/// Pieces of equipment a gym can say it lacks, as the library writes them
/// (lower case), with their names. Bodyweight is never missing.
const List<(String, String, String)> kGymEquipment = [
  ('barbell', 'Barbell', 'بار حديد'),
  ('dumbbell', 'Dumbbells', 'دمبلز'),
  ('machine', 'Machines', 'أجهزة'),
  ('cable', 'Cable station', 'كيبل'),
  ('smith machine', 'Smith machine', 'سميث'),
  ('bench', 'Benches', 'بنشات'),
  ('ez bar', 'EZ bar', 'بار EZ'),
  ('trap bar', 'Trap bar', 'تراب بار'),
  ('kettle bells', 'Kettlebells', 'كيتل بل'),
  ('bands', 'Resistance bands', 'حبال مطاطية'),
  ('landmine', 'Landmine', 'لاندماين'),
  ('sled', 'Sled', 'زلاجة'),
  ('rings', 'Rings', 'حلقات'),
  ('medicine ball', 'Medicine ball', 'كرة طبية'),
  ('exercise ball', 'Exercise ball', 'كرة تمارين'),
  ('box', 'Plyo box', 'صندوق قفز'),
];

/// The machines a gym can say it lacks one by one: the NEXUS Scan library's,
/// leaving out the ones the list above already covers (cable, Smith, racks,
/// benches, bars). Ids are 'm:' + the machine type's id.
List<MachineType> get kGymMachineEquipment => [
  for (final t in kDefaultMachineTypes)
    if ((t.equipment == 'machine' ||
            t.equipment == 'cardio' ||
            t.id == 'cable_crossover') &&
        t.id != 'smith_machine')
      t,
];

const kMachineEquipmentPrefix = 'm:';
const kCustomEquipmentPrefix = 'c:';

/// What [absent] says about the exercise [name] done with [equipment] (the
/// library's word): false when a specific machine it needs is missing.
/// The general words ('barbell', 'smith machine', 'bench') are the engine's.
bool gymHasMachineFor(String name, String equipment, Set<String> absent) {
  if (!absent.any((a) => a.startsWith(kMachineEquipmentPrefix))) return true;
  final n = name.toLowerCase();
  final eq = equipment.trim().toLowerCase();
  for (final t in kGymMachineEquipment) {
    if (!absent.contains('$kMachineEquipmentPrefix${t.id}')) continue;
    // Cardio machines: any exercise named for them. The rest: only the
    // machine (or cable) version — a barbell hip thrust needs no machine.
    final kind = t.equipment == 'cardio' ? null : t.equipment;
    if (kind != null && eq != kind) continue;
    // The bare equipment word ('cable') would take every cable exercise.
    final hints = t.hints.where((h) => h.toLowerCase() != kind);
    if (hints.any((h) => n.contains(h.toLowerCase()))) return false;
  }
  return true;
}

/// A piece of equipment a coach added: its name, and the library exercises
/// done on it.
class GymCustomEquipment {
  const GymCustomEquipment({
    required this.id,
    required this.name,
    this.exercises = const [],
  });

  /// 'c:' + a slug.
  final String id;
  final String name;
  final List<String> exercises;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'exercises': exercises,
  };

  static GymCustomEquipment? fromJson(Object? m) {
    if (m is! Map) return null;
    final id = m['id'];
    final name = m['name'];
    if (id is! String || name is! String || id.isEmpty || name.isEmpty) {
      return null;
    }
    final ex = m['exercises'];
    return GymCustomEquipment(
      id: id,
      name: name,
      exercises: ex is List
          ? [
              for (final x in ex)
                if (x is String && x.isNotEmpty) x,
            ]
          : const [],
    );
  }
}

/// Most pieces a gym adds itself.
const int kMaxCustomEquipment = 40;

/// Most alternatives one exercise keeps.
const int kMaxGymAlternatives = 8;


final _myGymIdProvider = Provider<String?>((ref) {
  final id = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
  return id == null || id.isEmpty ? null : id;
});

/// The gym's equipment doc: what it lacks (ids) and what it added.
final gymEquipmentProvider =
    StreamProvider<({Set<String> absent, List<GymCustomEquipment> custom})>((
      ref,
    ) {
      final gymId = ref.watch(_myGymIdProvider);
      if (gymId == null) {
        return Stream.value((absent: const <String>{}, custom: const []));
      }
      return ref
          .watch(trainingRepositoryProvider)
          .watchGymRecord(gymId, 'training', 'equipment')
          .map((d) {
            final list = d?['absent'];
            final custom = d?['custom'];
            return (
              absent: list is List
                  ? {
                      for (final x in list)
                        if (x is String) x.toLowerCase(),
                    }
                  : const <String>{},
              custom: custom is List
                  ? [for (final c in custom) ?GymCustomEquipment.fromJson(c)]
                  : const <GymCustomEquipment>[],
            );
          })
          .handleError((Object e) => logIgnoredError(e, 'workout.gymTraining.watch'));
    });

/// What the signed-in user's gym said it doesn't have (lower case), as the
/// plan reads it: the ids, plus 'x:' + each exercise of a piece the gym
/// added and turned off.
final gymAbsentEquipmentProvider = Provider<AsyncValue<Set<String>>>((ref) {
  return ref
      .watch(gymEquipmentProvider)
      .whenData(
        (e) => {
          ...e.absent,
          for (final c in e.custom)
            if (e.absent.contains(c.id))
              for (final x in c.exercises) 'x:${x.toLowerCase()}',
        },
      );
});

/// The gym's alternatives, by lower-case exercise name.
final gymAlternativesProvider = StreamProvider<Map<String, List<String>>>((
  ref,
) {
  final gymId = ref.watch(_myGymIdProvider);
  if (gymId == null) return Stream.value(const <String, List<String>>{});
  return ref
      .watch(trainingRepositoryProvider)
      .watchGymRecords(gymId, 'exercise_alternatives')
      .map((snap) {
        final out = <String, List<String>>{};
        for (final d in snap) {
          final name = d.data['name'];
          final alts = d.data['alternatives'];
          if (name is! String || alts is! List) continue;
          final list = [
            for (final a in alts)
              if (a is String && a.isNotEmpty) a,
          ];
          if (list.isNotEmpty) out[name.toLowerCase()] = list;
        }
        return out;
      })
      .handleError((Object e) => logIgnoredError(e, 'workout.gymTraining.watch'));
});

class GymTrainingRepository {
  GymTrainingRepository(this._training);

  final TrainingRepository _training;

  Future<void> setAbsent(String gymId, String uid, Set<String> absent) =>
      _training.setGymRecord(gymId, 'training', 'equipment', merge: true, {
        'absent': absent.toList()..sort(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
      });

  /// The pieces the gym added (all of them, replacing the list).
  Future<void> setCustom(
    String gymId,
    String uid,
    List<GymCustomEquipment> custom,
  ) => _training.setGymRecord(gymId, 'training', 'equipment', merge: true, {
    'custom': [for (final c in custom.take(kMaxCustomEquipment)) c.toJson()],
    'updatedAt': FieldValue.serverTimestamp(),
    'updatedBy': uid,
  });

  /// [alternatives] empty removes the link.
  Future<void> setAlternatives(
    String gymId,
    String uid,
    String name,
    List<String> alternatives,
  ) {
    final slug = exerciseSlug(name);
    if (alternatives.isEmpty) {
      return _training.deleteGymRecord(gymId, 'exercise_alternatives', slug);
    }
    return _training.setGymRecord(gymId, 'exercise_alternatives', slug, {
      'name': name,
      'alternatives': alternatives.take(kMaxGymAlternatives).toList(),
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': uid,
    });
  }
}

final gymTrainingRepositoryProvider = Provider<GymTrainingRepository>(
  (ref) => GymTrainingRepository(ref.watch(trainingRepositoryProvider)),
);
