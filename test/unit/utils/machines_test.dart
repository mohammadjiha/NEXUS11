import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/machines/models/default_machine_types.dart';
import 'package:nexus/src/features/machines/models/machine_models.dart';
import 'package:nexus/src/features/machines/services/machine_matching.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';

void main() {
  group('NEXUS Scan QR', () {
    test('a code carries only the token, and reads back', () {
      final t = newMachineToken(Random(1));
      expect(t.length, 24);
      final payload = machineQrPayload(t);
      expect(payload, startsWith(kMachineQrPrefix));
      expect(machineTokenOf(payload), t);
      expect(machineTokenOf('  $payload\n'), t);
    });

    test('anything else is not a machine code', () {
      expect(machineTokenOf('https://example.com'), isNull);
      expect(machineTokenOf('5901234123457'), isNull); // a food barcode
      expect(machineTokenOf('${kMachineQrPrefix}short'), isNull);
      expect(machineTokenOf("$kMachineQrPrefix${'a' * 22}'; drop"), isNull);
    });

    test('tokens differ', () {
      final seen = {for (var i = 0; i < 200; i++) newMachineToken()};
      expect(seen.length, 200);
    });
  });

  group('machine codes and types', () {
    final legPress =
        kDefaultMachineTypes.firstWhere((t) => t.id == 'leg_press');

    test('the next free short code for the type', () {
      expect(nextMachineCode(legPress, const []), 'LP-01');
      expect(nextMachineCode(legPress, const ['LP-01', 'lp-02']), 'LP-03');
    });

    test('a type finds its library exercises by their words', () {
      expect(legPress.suits('Sled 45° Leg Press'), isTrue);
      expect(legPress.suits('Barbell Squat'), isFalse);
    });

    test('every shipped type has both names and a unique id', () {
      final ids = <String>{};
      for (final t in kDefaultMachineTypes) {
        expect(t.ar, isNotEmpty, reason: t.id);
        expect(t.en, isNotEmpty, reason: t.id);
        expect(ids.add(t.id), isTrue, reason: t.id);
      }
    });

    test('a machine is done on what it lists, whatever the case', () {
      const m = GymMachine(
        id: 'm',
        typeId: 'leg_press',
        name: 'LP',
        code: 'LP-01',
        qrToken: 'x',
        exercises: ['Leg Press'],
        status: MachineStatus.maintenance,
      );
      expect(m.has('leg press'), isTrue);
      expect(m.usable, isFalse);
      expect(MachineStatus.parse(m.status.wire), MachineStatus.maintenance);
    });
  });

  group('a scanned machine and the exercise of the moment', () {
    GymMachine mc(String id, String type, List<String> ex,
            {MachineStatus status = MachineStatus.available, String code = ''}) =>
        GymMachine(
          id: id,
          typeId: type,
          name: id,
          code: code.isEmpty ? id.toUpperCase() : code,
          qrToken: 't$id',
          exercises: ex,
          status: status,
        );
    final chest = mc('cp1', 'chest_press', ['Machine Chest Press']);
    final chest2 = mc('cp2', 'chest_press', ['Machine Chest Press']);
    final cable = mc('cb', 'cable_station', ['Cable Fly', 'Machine Chest Press']);
    final broken = mc('cp3', 'chest_press', ['Machine Chest Press'],
        status: MachineStatus.maintenance);

    test("today's exercise on it → use it", () {
      expect(machineFit(chest, 'Machine Chest Press').fit, MachineFit.fits);
    });

    test("not today's, but an approved alternative is → offer that", () {
      final f = machineFit(cable, 'Barbell Bench Press',
          approved: ['Dumbbell Bench Press', 'Cable Fly']);
      expect(f.fit, MachineFit.alternative);
      expect(f.exercise, 'Cable Fly');
    });

    test('neither → the plan is not changed', () {
      expect(machineFit(chest, 'Squat', approved: ['Leg Press']).fit,
          MachineFit.no);
    });

    test('a machine under maintenance fits nothing', () {
      expect(machineFit(broken, 'Machine Chest Press').fit, MachineFit.no);
    });

    test('busy or down: same type first, then one sharing an exercise', () {
      final o = otherMachinesFor(chest, [chest, chest2, cable, broken]);
      expect(o.map((m) => m.id), ['cp2', 'cb']);
    });

    test('search by name, short code or place', () {
      final all = [chest, cable];
      expect(searchMachines(all, 'CB').map((m) => m.id), ['cb']);
      expect(searchMachines(all, ''), hasLength(2));
    });

    test('the last time on THIS machine wins over a newer one elsewhere', () {
      final log = [
        {'name': 'Leg Press', 'machineId': 'lp2', 'sets': <dynamic>[]},
        {'name': 'Leg Press', 'machineId': 'lp1', 'sets': <dynamic>[]},
      ];
      final same = lastOnMachine(log, 'Leg Press', 'lp1');
      expect(same.sameMachine, isTrue);
      expect(same.entry!['machineId'], 'lp1');
      final other = lastOnMachine(log, 'Leg Press', 'lp9');
      expect(other.sameMachine, isFalse);
      expect(other.entry!['machineId'], 'lp2');
    });
  });

  group("the coach's plan against the gym's machines", () {
    const lp = GymMachine(
        id: 'lp', typeId: 'leg_press', name: 'LP', code: 'LP-01', qrToken: 't');
    const lpDown = GymMachine(
        id: 'lp', typeId: 'leg_press', name: 'LP', code: 'LP-01', qrToken: 't',
        status: MachineStatus.maintenance);
    const cp = GymMachine(
        id: 'cp', typeId: 'chest_press', name: 'CP', code: 'CP-01', qrToken: 't',
        exercises: ['Machine Chest Press']);
    ({String name, String? machineType, List<String> alternatives}) x(String n,
            {String? type, List<String> alts = const []}) =>
        (name: n, machineType: type, alternatives: alts);

    test('a gym with no machines on NEXUS Scan is never second-guessed', () {
      expect(planMachineGaps([x('Leg Press')], const [], kDefaultMachineTypes),
          isEmpty);
    });

    test('free weights are fine; a missing machine is named, with a fix', () {
      final g = planMachineGaps(
        [
          x('Barbell Squat'),
          x('Pec Deck Fly', alts: ['Machine Chest Press']),
          x('Leg Press'),
        ],
        const [cp, lp],
        kDefaultMachineTypes,
      );
      expect(g, hasLength(1));
      expect(g.first.exercise, 'Pec Deck Fly');
      expect(g.first.down, isFalse);
      expect(g.first.suggestion, 'Machine Chest Press');
    });

    test('under maintenance counts as not there, and says so', () {
      final g = planMachineGaps(
          [x('Leg Press')], const [lpDown, cp], kDefaultMachineTypes);
      expect(g.single.down, isTrue);
      expect(g.single.suggestion, isNull);
    });

    test('the coach can name the machine type an exercise needs', () {
      final g = planMachineGaps([x('Hack Squat', type: 'hack_squat')],
          const [lp], kDefaultMachineTypes,
          gymAlternatives: {'hack squat': ['Leg Press']});
      expect(g.single.types, ['hack_squat']);
      expect(g.single.suggestion, 'Leg Press');
    });

    test('a plan keeps its machine type and allowed alternatives', () {
      final e = RoutineExercise(
          name: 'Leg Press', sets: 3, reps: '10',
          machineType: 'leg_press', alternatives: ['Hack Squat']);
      final back = RoutineExercise.fromJson(e.toJson());
      expect(back.machineType, 'leg_press');
      expect(back.alternatives, ['Hack Squat']);
      final plain = RoutineExercise.fromJson(
          RoutineExercise(name: 'a', sets: 1, reps: '1').toJson());
      expect(plain.alternatives, isEmpty);
      expect(plain.toJson().containsKey('machineType'), isFalse);
    });
  });

  group("the coach's details per exercise", () {
    const base = GymMachine(
      id: 'm1',
      typeId: 'leg_press',
      name: 'Leg press — machine 1',
      code: 'LP-01',
      qrToken: 'abcdefghijklmnopqrstuvwx',
      exercises: ['Leg Press', 'Calf Press'],
    );

    test('a machine without them is written as before', () {
      expect(base.toJson().containsKey('exerciseDetails'), isFalse);
    });

    test('filled ones are kept, found by name, and read back', () {
      final m = base.copyWith(details: const [
        MachineExerciseDetail(
          exercise: 'Leg Press',
          videoUrl: 'https://example.com/v.mp4',
          sets: 4,
          reps: '10',
          restSec: 120,
          tips: 'Feet shoulder-width',
        ),
        // Empty: dropped.
        MachineExerciseDetail(exercise: 'Calf Press'),
        // No longer on the machine: dropped.
        MachineExerciseDetail(exercise: 'Hack Squat', tips: 'x'),
      ]);
      final json = m.toJson();
      final list = json['exerciseDetails'] as List;
      expect(list, hasLength(1));
      final back = MachineExerciseDetail.fromJson(
          (list.first as Map).cast<String, dynamic>());
      expect(back.exercise, 'Leg Press');
      expect(back.sets, 4);
      expect(back.reps, '10');
      expect(back.restSec, 120);
      expect(back.videoUrl, 'https://example.com/v.mp4');
      expect(m.detailOf('leg press')?.tips, 'Feet shoulder-width');
      expect(m.detailOf('Chest Press'), isNull);
    });
  });
}
