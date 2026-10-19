import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/machines/models/default_machine_types.dart';
import 'package:nexus/src/features/machines/models/machine_models.dart';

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
}
