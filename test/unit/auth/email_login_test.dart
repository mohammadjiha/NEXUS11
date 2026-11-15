import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/services/email_login_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ignore: must_be_immutable
class _User extends MockUser {
  _User() : super(uid: 'u1', email: 'player@example.com');
  bool verified = true;
  int emails = 0;
  @override
  bool get emailVerified => verified;
  @override
  Future<void> sendEmailVerification([ActionCodeSettings? settings]) async {
    expect(settings, isNull, reason: 'the default Firebase page, no Hosting');
    emails++;
  }
}

class _Result implements HttpsCallableResult<dynamic> {
  _Result(this.data);
  @override
  final dynamic data;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Callable implements HttpsCallable {
  _Callable(this.run);
  final Future<dynamic> Function() run;
  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async =>
      _Result(await run()) as HttpsCallableResult<T>;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Stands in for functions/email_login.js.
class _Functions implements FirebaseFunctions {
  _Functions(this.user);
  final _User user;
  final calls = <String>[];
  bool open = false;
  bool wasVerified = false;

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) =>
      _Callable(() async {
        calls.add(name);
        switch (name) {
          case 'beginEmailLoginCheck':
            wasVerified = wasVerified || user.verified;
            user.verified = false;
            open = true;
            return {'started': true};
          case 'completeEmailLoginCheck':
            if (!open) {
              throw FirebaseFunctionsException(
                message: 'none',
                code: 'not-found',
              );
            }
            final done = user.verified;
            if (done) open = false;
            return {'verified': done};
          case 'cancelEmailLoginCheck':
            final had = open;
            if (open && wasVerified) user.verified = true;
            open = false;
            return {'released': had};
        }
        throw StateError(name);
      });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _User user;
  late _Functions functions;
  late EmailLoginService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    user = _User();
    functions = _Functions(user);
    service = EmailLoginService(
      MockFirebaseAuth(signedIn: true, mockUser: user),
      await SharedPreferences.getInstance(),
      functions: functions,
    );
  });

  test('an email verified before does not pass a new sign-in', () async {
    await service.send();
    expect(user.emails, 1);
    expect(functions.calls.first, 'beginEmailLoginCheck');
    expect(await service.check(), isFalse);

    user.verified = true; // the link was opened, on any device
    expect(await service.check(), isTrue);
    expect(await service.sentAt(), isNull);
  });

  test('the screen finds a sent email again after a restart', () async {
    await service.send();
    expect(await service.sentAt(), isNotNull);
  });

  test('a second email inside the cooldown is refused', () async {
    await service.send();
    await expectLater(
      service.send(),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'too-many-requests',
        ),
      ),
    );
    expect(user.emails, 1);
  });

  test('choosing the phone gives the earlier verification back', () async {
    await service.send();
    expect(user.verified, isFalse);
    await service.cancel();
    expect(user.verified, isTrue);
    expect(await service.sentAt(), isNull);
  });

  test('a check the server no longer has must be started again', () async {
    user.verified = true;
    await expectLater(
      service.check(),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'invalid-action-code',
        ),
      ),
    );
  });
}
