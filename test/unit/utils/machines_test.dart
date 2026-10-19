import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/machines/models/default_machine_types.dart';
import 'package:nexus/src/features/machines/models/machine_models.dart';
import 'package:nexus/src/features/machines/services/machine_matching.dart';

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
        {'name': 'Leg Press', 'machineId': 'lp2', 'sets': []},
        {'name': 'Leg Press', 'machineId': 'lp1', 'sets': []},
      ];
      final same = lastOnMachine(log, 'Leg Press', 'lp1');
      expect(same.sameMachine, isTrue);
      expect(same.entry!['machineId'], 'lp1');
      final other = lastOnMachine(log, 'Leg Press', 'lp9');
      expect(other.sameMachine, isFalse);
      expect(other.entry!['machineId'], 'lp2');
    });
  });
}
