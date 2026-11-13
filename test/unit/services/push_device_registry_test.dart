import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/services/push_device_registry.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('late logout response never deletes a new account token', () async {
    SharedPreferences.setMockInitialValues({});
    PushDeviceRegistry.startSession('old');
    final response = Completer<Object?>();
    final entered = Completer<void>();
    var deleted = false;
    final removing = PushDeviceRegistry.removeCurrent(
      'old',
      call: (p) {
        entered.complete();
        return response.future;
      },
      deleteToken: () async {
        deleted = true;
      },
    );
    await entered.future;
    PushDeviceRegistry.startSession('new');
    response.complete({'saved': true});
    await removing;
    expect(deleted, false);
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PushDeviceRegistry.startSession(null);
  });
  test('late callback from previous account is never registered', () async {
    PushDeviceRegistry.startSession('player');
    PushDeviceRegistry.startSession('coach');
    var called = false;
    expect(
      await PushDeviceRegistry.save(
        'player',
        'token',
        call: (p) async {
          called = true;
          return {'saved': true};
        },
      ),
      false,
    );
    expect(called, false);
  });
  test(
    'account change while registration is in flight ignores old success',
    () async {
      PushDeviceRegistry.startSession('player');
      final pending = Completer<Object?>();
      final entered = Completer<void>();
      final result = PushDeviceRegistry.save(
        'player',
        'token',
        deviceIdentity: () async => 'device',
        call: (p) {
          expect(p['subjectUid'], 'player');
          entered.complete();
          return pending.future;
        },
      );
      await entered.future;
      PushDeviceRegistry.startSession('coach');
      pending.complete({'saved': true});
      expect(await result, false);
    },
  );
  test('logout invalidates transport even when server cleanup fails', () async {
    PushDeviceRegistry.startSession('player');
    var deleted = false;
    await expectLater(
      PushDeviceRegistry.removeCurrent(
        'player',
        call: (p) async {
          throw StateError('offline');
        },
        deleteToken: () async {
          deleted = true;
        },
      ),
      throwsStateError,
    );
    expect(deleted, true);
    expect(await PushDeviceRegistry.save('player', 'late'), false);
  });
  test('server rejection does not mark token as registered', () async {
    PushDeviceRegistry.startSession('player');
    expect(
      await PushDeviceRegistry.save(
        'player',
        'token',
        deviceIdentity: () async => 'device',
        call: (p) async => {'saved': false, 'reason': 'superseded_session'},
      ),
      false,
    );
  });
}
