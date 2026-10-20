import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';

/// «معلومات الجهاز»: optional per exercise, and only ever one club's.
void main() {
  const info = ExerciseMachineInfo(
    gymId: 'gymA',
    machineId: 'm1',
    number: '12',
    location: 'قسم الأرجل',
    note: 'استخدم المقبض العلوي',
  );

  RoutineExercise ex({ExerciseMachineInfo? machineInfo}) => RoutineExercise(
    name: 'Lat Pulldown',
    sets: 3,
    reps: '8-12',
    machineInfo: machineInfo,
  );

  test('an exercise without it is written exactly as before', () {
    expect(ex().toJson().containsKey('machineInfo'), isFalse);
    expect(RoutineExercise.fromJson(ex().toJson()).machineInfo, isNull);
  });

  test('round-trips through json', () {
    final back = RoutineExercise.fromJson(ex(machineInfo: info).toJson());
    expect(back.machineInfo?.gymId, 'gymA');
    expect(back.machineInfo?.machineId, 'm1');
    expect(back.machineInfo?.number, '12');
    expect(back.machineInfo?.location, 'قسم الأرجل');
    expect(back.machineInfo?.note, 'استخدم المقبض العلوي');
    expect(back.machineInfo?.photoUrl, '');
  });

  test('empty info is not kept', () {
    expect(
      ex(
        machineInfo: const ExerciseMachineInfo(gymId: 'gymA', number: ' '),
      ).toJson().containsKey('machineInfo'),
      isFalse,
    );
    expect(ExerciseMachineInfo.fromJson({'gymId': 'gymA'}), isNull);
    expect(ExerciseMachineInfo.fromJson('junk'), isNull);
  });

  test('shown only in the club it was written in', () {
    expect(info.shownIn('gymA'), isTrue);
    expect(info.shownIn('gymB'), isFalse);
    expect(info.shownIn(null), isFalse);
    expect(
      const ExerciseMachineInfo(gymId: '', number: '3').shownIn(''),
      isFalse,
    );
  });

  test('copyWith keeps it, withoutMachineInfo drops only it', () {
    final e = ex(machineInfo: info);
    expect(e.copyWith(sets: 4).machineInfo?.number, '12');
    final bare = e.withoutMachineInfo();
    expect(bare.machineInfo, isNull);
    expect(bare.name, e.name);
    expect(bare.sets, e.sets);
  });

  test('forGym strips another club\'s info and keeps the exercises', () {
    final r = RoutineModel(
      id: 'r',
      category: 'Back',
      routineName: 'ظهر',
      description: '',
      exercises: [
        ex(machineInfo: info),
        ex(),
      ],
    );
    expect(identical(r.forGym('gymA'), r), isTrue);
    final other = r.forGym('gymB');
    expect(other.exercises.length, 2);
    expect(other.exercises.every((e) => e.machineInfo == null), isTrue);
  });
}
